// Adds the stored and the new residual on one common scale and saturates to 16 bits.
// Three lanes serve the nine codes in three steps. A step multiplies the stored codes
// first and the new codes one cycle later.
module tinyllm_residual #(
    parameter int B_LAT = 3
) (
    input logic clk, rst_n, clear,
    // Items are at least six cycles apart, and sat holds between them.
    input logic sat_valid, sat_last,
    input tinyllm_pkg::pp_item_t sat,
    input logic scale_wr_valid,
    input logic [tinyllm_pkg::COPY_W-1:0] scale_wr_index,
    input logic [31:0] scale_wr_data,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output logic result_valid,
    output logic [tinyllm_pkg::ARR_ROWS-1:0][15:0] result,
    output tinyllm_pkg::square_t square
);
    import tinyllm_pkg::*;
    localparam int LANES = ARR_GROUP_ROWS, STEPS = ARR_GROUPS;
    localparam int STEP_LAT = 7;                 // operand select to the saturated code
    localparam int LAST = 2*(STEPS-1) + STEP_LAT;
    localparam int RES_LAT = B_LAT + LAST;
    localparam int LEAD = 3;                     // multiplier stages before the operand select
    // The multiplier carries 2^(18-s) for a shift of s, so every product shifts by 18.
    localparam int ALIGN = 18;
    typedef struct packed {
        logic [4:0] left_shift;
        logic [15:0] mul;
    } scale_t;
    typedef struct packed {
        logic split, first, last;
        logic [SUM_ROW_W-1:0] row;
    } tag_t;

    function automatic scale_t encode(input logic [31:0] word, input logic signed [7:0] low, high);
        return '{5'(8'(ALIGN) - bounded_shift(8'($signed(word[31:25])),low,high)),word[15:0]};
    endfunction

    (* ram_style = "distributed" *) logic [$bits(scale_t)-1:0] scales [4];
    scale_t scale;
    logic is_down, right;
    logic [15:0] mul_0;
    logic [4:0] shift_0;
    logic [18:0] mul_1;
    logic [2:0] shift_1;
    logic [32:0] multiplier;
    logic lead_start;
    logic [LEAD+LAST:1] lead_q;
    logic [LEAD+LAST:0] lead;
    logic [LAST:0] at;                           // at[n]: n cycles after the stored codes return
    logic [2*STEPS-1:0] select;
    logic [$clog2(STEPS+1)-1:0] pick, next_pick;
    logic [LANES-1:0][15:0] new_codes, new_late, operand;
    logic [LANES-1:0][15:0] codes, codes_1, codes_2;
    tag_t tag, tag_late;
    logic step_valid;
    logic [$clog2(STEPS)-1:0] step;

    always_comb begin
        req = '0;
        req.act_b_valid = sat_valid;
        req.act_b_mask = sat.mask;
        for (int m = 0; m < ARR_ROWS; ++m) begin
            req.act_b_t[m] = linear_token(sat.tag,m);
            req.act_b_k[m] = linear_channel(sat.tag,sat.col,m);
        end
    end

    // Control pulses follow each item. The multiplier path starts LEAD cycles early.
    tinyllm_pipe #(.LAT(B_LAT-LEAD)) start_delay (
        .clk, .rst_n, .kill(clear), .in_valid(sat_valid), .in_data(1'b0),
        .out_valid(lead_start), .out_data()
    );
    assign lead = {lead_q,lead_start};
    assign at = lead[LEAD+LAST:LEAD];
    always_ff @(posedge clk) begin
        lead_q <= rst_n && !clear ? lead[LEAD+LAST-1:0] : '0;
        select <= rst_n && !clear ? {select[2*STEPS-2:0],sat_valid} : '0;
        if (sat_valid) is_down <= sat.tag.op == OP_DOWN;
    end

    // Left and right multipliers alternate, shifted in two stages.
    always_comb begin
        right = 0;
        for (int g = 0; g < STEPS; ++g) right |= lead[2*g+1];
    end
    // The four residual scales are the last ones copied, so their low index bits
    // address the table and later writes replace the head scales. Odd indices are left scales.
    assign scale = scales[2'({is_down,right}) + 2'(HEAD_SCALES)];
    always_ff @(posedge clk) begin
        if (scale_wr_valid)
            scales[scale_wr_index[1:0]] <= scale_wr_index[0] == 1'(HEAD_SCALES) ?
                encode(scale_wr_data,1,15) : encode(scale_wr_data,6,18);
        {shift_0,mul_0} <= scale;
        mul_1 <= 19'(mul_0) << shift_0[1:0];
        shift_1 <= shift_0[4:2];
        multiplier <= 33'(mul_1) << {shift_1,2'b0};
    end

    // New codes are picked while sat holds them and then wait for the stored codes.
    always_comb begin
        new_codes = sat.data[0 +: LANES];
        for (int g = 1; g < STEPS; ++g)
            if (select[2*g]) new_codes = sat.data[g*LANES +: LANES];
        next_pick = '0;
        for (int g = 0; g < STEPS; ++g) begin
            if (at[2*g]) next_pick = $bits(pick)'(STEPS);
            if (g != 0 && at[2*g-1]) next_pick = $bits(pick)'(g);
        end
        operand = new_late;
        for (int g = 0; g < STEPS; ++g)
            if (pick == $bits(pick)'(g)) operand = mem.old_data[g*LANES +: LANES];
    end
    tinyllm_delay #(.WIDTH(16*LANES), .LAT(B_LAT)) new_delay (
        .clk, .in_data(new_codes), .out_data(new_late)
    );
    always_ff @(posedge clk) pick <= rst_n && !clear ? next_pick : '0;

    for (genvar r = 0; r < LANES; ++r) begin : g_lane
        logic signed [15:0] code_1, code_2;
        logic [16:0] low_1;
        logic [15:0] high_1, high_2;
        logic signed [33:0] low_mul;
        (* use_dsp = "yes" *) logic signed [35:0] low_product;
        logic signed [32:0] high_mul;
        (* use_dsp = "yes" *) logic signed [33:0] high_product;
        logic low_zero;
        logic signed [32:0] aligned, left, total;
        logic signed [24:0] rounded;

        // Half of the shift, plus half of the final 128 of the sum in each addend.
        always_ff @(posedge clk) begin
            code_1 <= operand[r];
            low_1 <= multiplier[16:0];
            high_1 <= multiplier[32:17];
            low_mul <= code_1 * $signed({1'b0,low_1});
            code_2 <= code_1;
            high_2 <= high_1;
            low_product <= 36'(low_mul) + 36'sd131072 + 36'sd16777216;
            high_mul <= code_2 * $signed({1'b0,high_2});
            high_product <= 34'(high_mul) + 34'(low_product >>> 17);
            low_zero <= low_product[16:0] == 0;
        end
        always_comb begin
            aligned = 33'(high_product >>> 1);
            if (low_zero && !high_product[0]) aligned[0] = 0;
            rounded = 25'(total >>> 8);
            if (total[7:0] == 0) rounded[0] = 0;
        end
        always_ff @(posedge clk) begin
            left <= aligned;
            total <= left + aligned;
            if (rounded[24:15] == {10{rounded[24]}}) codes[r] <= rounded[15:0];
            else codes[r] <= {rounded[24],{15{!rounded[24]}}};
        end
    end

    // The last step leaves together with the two held ones.
    always_ff @(posedge clk)
        if (step_valid) {codes_1,codes_2} <= {codes,codes_1};
    assign result = {codes,codes_1,codes_2};
    assign result_valid = at[LAST] && rst_n && !clear;

    assign tag = '{sat.tag.split,sat.tag.index == 0 && sat.col == 0,sat_last,
                   SUM_ROW_W'(sat.tag.token / TOKEN_W'(SUM_BANKS))};
    tinyllm_delay #(.WIDTH($bits(tag_t)), .LAT(B_LAT+STEP_LAT)) square_tag (
        .clk, .in_data(tag), .out_data(tag_late)
    );
    always_comb begin
        step_valid = 0;
        step = '0;
        for (int g = 0; g < STEPS; ++g)
            if (at[STEP_LAT+2*g]) begin
                step_valid = 1;
                step = $bits(step)'(g);
            end
        square.valid = step_valid;
        square.replace = tag_late.first && (!tag_late.split || step == 0);
        square.keep = tag_late.split;
        square.write = !tag_late.split || at[LAST];
        square.last = tag_late.last && at[LAST];
        square.row = tag_late.split ? '0 : tag_late.row + SUM_ROW_W'(step);
        square.codes = codes;
    end
endmodule
