// SiLU lookup of the gate codes, and the product of stored SiLU codes with up codes.
// Two slots serve the nine lanes in five beats; slot i takes lanes i, i+2, ...
module tinyllm_ffn #(
    parameter int B_LAT = 1
) (
    input logic clk, rst_n, clear,
    // Items are at least six cycles apart, and sat holds between them.
    input logic sat_valid,
    input tinyllm_pkg::pp_item_t sat,
    // Product multipliers arrive in item order, before the matching sat item.
    input logic prod_valid,
    input logic [tinyllm_pkg::ARR_GROUPS-1:0][18:0] prod,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output logic result_valid,
    output logic [tinyllm_pkg::ARR_ROWS-1:0][15:0] result
);
    import tinyllm_pkg::*;
    localparam int SLOTS = 2, BEATS = (ARR_ROWS + SLOTS - 1) / SLOTS;
    localparam int SILU_LAT = 1;
    localparam int MUL_LAT = 8;                  // stored code select to the clipped product
    localparam int LAST = BEATS - 1 + MUL_LAT;
    localparam int FFN_LAT = B_LAT + LAST + 1;
    localparam int PROD_DEPTH = 16;

    logic [BEATS-1:0] first, first_q;            // beats while sat holds the item
    logic [LAST+1:0] at;                         // at[n]: n cycles after the stored codes return
    logic [LAST+1:1] at_q;
    logic start, is_gate, gate_late;
    logic [SLOTS-1:0][11:0] code, code_late, silu_late, product, landed;
    logic [SLOTS-1:0] code_mask;
    logic lookup;
    logic [LAYER_W-1:0] layer;
    logic [ARR_ROWS-1:0][11:0] assembled;

    // Multiplier queue: a shift register read at the oldest entry.
    (* srl_style = "srl" *) logic [PROD_DEPTH-1:0][ARR_GROUPS-1:0][18:0] queue;
    logic [$clog2(PROD_DEPTH)-1:0] oldest;
    logic [ARR_GROUPS-1:0][18:0] factors;
    logic pop;
    assign factors = queue[oldest];
    assign pop = at[MUL_LAT] && !gate_late;
    always_ff @(posedge clk) begin
        if (prod_valid) queue <= {queue[PROD_DEPTH-2:0],prod};
        if (!rst_n || clear) oldest <= '1;
        else oldest <= oldest + $bits(oldest)'(prod_valid) - $bits(oldest)'(pop);
    end

    tinyllm_pipe #(.LAT(B_LAT)) start_delay (
        .clk, .rst_n, .kill(clear), .in_valid(sat_valid), .in_data(1'b0),
        .out_valid(start), .out_data()
    );
    // sat holds the operation, so the delayed flag covers all landing beats.
    tinyllm_delay #(.LAT(B_LAT+MUL_LAT)) kind_delay (
        .clk, .in_data(is_gate), .out_data(gate_late)
    );
    assign first = {first_q[BEATS-1:1],sat_valid};
    assign at = {at_q,start};
    always_ff @(posedge clk) begin
        first_q <= rst_n && !clear ? {first[BEATS-2:0],1'b0} : '0;
        at_q <= rst_n && !clear ? at[LAST:0] : '0;
        lookup <= rst_n && !clear && (|first) && is_gate;
        for (int i = 0; i < SLOTS; ++i)
            for (int b = 0; b < BEATS; ++b)
                if (first[b] && SLOTS*b+i < ARR_ROWS) begin
                    code[i] <= sat.data[(SLOTS*b+i) % ARR_ROWS][11:0];
                    code_mask[i] <= sat.mask[(SLOTS*b+i) % ARR_ROWS];
                end else if (first[b]) code_mask[i] <= 0;
        layer <= sat.tag.layer;
    end
    assign is_gate = sat.tag.op == OP_GATE;

    always_comb begin
        req = '0;
        req.silu_rd_layer = layer;
        req.silu_rd_half = layer[0];
        req.act_b_valid = sat_valid && !is_gate;
        req.act_b_region = 4;
        req.act_b_mask = sat.mask;
        for (int m = 0; m < ARR_ROWS; ++m) begin
            req.act_b_t[m] = linear_token(sat.tag,m);
            req.act_b_k[m] = linear_channel(sat.tag,sat.col,m);
        end
        for (int i = 0; i < SLOTS; ++i) begin
            req.silu_rd_en[i] = lookup && code_mask[i];
            req.silu_rd_addr[i] = code[i] ^ 12'h800;
        end
    end

    // Up codes wait for the stored codes, SiLU codes for the landing beats of an up item.
    tinyllm_delay #(.WIDTH(12*SLOTS), .LAT(B_LAT-1)) up_delay (
        .clk, .in_data(code), .out_data(code_late)
    );
    tinyllm_delay #(.WIDTH(12*SLOTS), .LAT(B_LAT+MUL_LAT-1-SILU_LAT)) silu_delay (
        .clk, .in_data(mem.silu_q_data), .out_data(silu_late)
    );

    for (genvar i = 0; i < SLOTS; ++i) begin : g_product
        logic signed [11:0] sigma, sigma_1, code_1, clipped;
        logic [18:0] factor;
        (* use_dsp = "yes" *) logic signed [23:0] code_mul, code_product;
        logic signed [23:0] product_4;
        logic [16:0] mul_4;
        logic [1:0] shift_4, shift_5, shift_6;
        logic [3:0] half_5;
        logic signed [41:0] scale_mul;
        (* use_dsp = "yes" *) logic signed [41:0] scaled;
        logic signed [14:0] window;
        logic negative, high, low_zero;
        logic signed [14:0] rounded;

        always_comb begin
            sigma = '0;
            factor = factors[ARR_GROUPS-1];
            for (int b = 0; b < BEATS; ++b)
                if (SLOTS*b+i < ARR_ROWS) begin
                    if (at[b]) sigma = $signed(mem.old_data[(SLOTS*b+i) % ARR_ROWS][11:0]);
                    if (at[b+3]) factor = factors[((SLOTS*b+i) / ARR_GROUP_ROWS) % ARR_GROUPS];
                end
        end
        // A shift of 20 to 27 becomes a doubled multiplier and a shift of 21, 23, 25 or 27.
        always_ff @(posedge clk) begin
            sigma_1 <= sigma;
            code_1 <= $signed(code_late[i]);
            code_mul <= sigma_1 * code_1;
            code_product <= code_mul;
            product_4 <= code_product;
            mul_4 <= factor[16] ? {1'b0,factor[15:0]} : {factor[15:0],1'b0};
            shift_4 <= factor[18:17];
            scale_mul <= product_4 * $signed({1'b0,mul_4});
            for (int s = 0; s < 4; ++s) half_5[s] <= shift_4 == 2'(s);
            shift_5 <= shift_4;
            scaled <= scale_mul + $signed({15'b0,half_5[3],1'b0,half_5[2],1'b0,half_5[1],1'b0,half_5[0],20'b0});
            shift_6 <= shift_5;
        end
        // Keep 15 bits, enough to see every overflow of 12 bits below the common guard.
        always_ff @(posedge clk) begin
            case (shift_6)
                2'd0: window <= scaled[35:21];
                2'd1: window <= scaled[37:23];
                2'd2: window <= scaled[39:25];
                default: window <= scaled[41:27];
            endcase
            negative <= scaled[41];
            high <= (shift_6 == 0 && scaled[36:35] != {2{scaled[41]}}) ||
                    (!shift_6[1] && scaled[38:37] != {2{scaled[41]}}) ||
                    (shift_6 != 3 && scaled[40:39] != {2{scaled[41]}});
            low_zero <= scaled[20:0] == 0 && (shift_6 == 0 || scaled[22:21] == 0) &&
                        (!shift_6[1] || scaled[24:23] == 0) && (shift_6 != 3 || scaled[26:25] == 0);
        end
        always_comb begin
            rounded = window;
            if (low_zero) rounded[0] = 0;
            clipped = high || rounded[14:11] != {4{negative}} ? {negative,{11{!negative}}} : rounded[11:0];
        end
        always_ff @(posedge clk) product[i] <= clipped;
        assign landed[i] = gate_late ? silu_late[i] : product[i];
    end

    // Beats land lane pair by lane pair.
    always_ff @(posedge clk)
        for (int m = 0; m < ARR_ROWS; ++m)
            if (at[MUL_LAT+m/SLOTS]) assembled[m] <= landed[m%SLOTS];
    assign result_valid = at[LAST+1] && rst_n && !clear;
    for (genvar m = 0; m < ARR_ROWS; ++m) assign result[m] = 16'($signed(assembled[m]));
endmodule
