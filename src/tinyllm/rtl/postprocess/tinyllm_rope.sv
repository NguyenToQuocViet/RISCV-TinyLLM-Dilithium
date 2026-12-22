// Rotates pairs of Q and K codes. One lane starts every second cycle, cosine first, and
// every multiplier serves both halves of a lane on consecutive cycles.
// Stage signals carry the number of cycles since the lane started.
module tinyllm_rope (
    input logic clk, rst_n, clear,
    // An even column comes at least 2 * ARR_ROWS - 1 cycles after the previous odd one,
    // and sat holds the odd column until then.
    input logic sat_valid,
    input tinyllm_pkg::pp_item_t sat,
    input logic scale_wr_valid,
    input logic [tinyllm_pkg::COPY_W-1:0] scale_wr_index,
    input logic [31:0] scale_wr_data,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output logic result_valid,
    output logic [tinyllm_pkg::ARR_ROWS-1:0][15:0] result
);
    import tinyllm_pkg::*;
    localparam int LANES = ARR_ROWS;
    localparam int LANE_LAT = 22;                // lane start to its second code
    localparam int ROPE_LAT = 2*(LANES-1) + LANE_LAT + 1;
    localparam int SCALE_W = $clog2(HEAD_SCALES);
    typedef struct packed {
        logic doubled;
        logic [15:0] mul;
    } scale_t;

    // Lane sequencer.
    logic odd_valid, odd_1, launch;
    logic [ROW_W-1:0] lane;
    logic running, second_half;
    logic [LANE_LAT:0] start;                    // start[n]: a lane started n cycles ago
    logic [LANE_LAT:1] start_q;
    logic [LANES-1:0][7:0] even;
    assign odd_valid = sat_valid && sat.col[0];
    assign launch = odd_valid || (running && !second_half);
    assign start = {start_q,launch};
    always_ff @(posedge clk) begin
        start_q <= rst_n && !clear ? start[LANE_LAT-1:0] : '0;
        odd_1 <= rst_n && !clear && odd_valid;
        if (!rst_n || clear) begin
            running <= 0;
            second_half <= 0;
            lane <= '0;
        end else begin
            second_half <= launch;
            if (odd_valid) running <= 1;
            if (second_half) begin
                lane <= lane == ROW_W'(LANES-1) ? '0 : lane + 1'b1;
                if (lane == ROW_W'(LANES-1)) running <= 0;
            end
        end
        if (sat_valid && !sat.col[0])
            for (int m = 0; m < LANES; ++m) even[m] <= sat.data[m][7:0];
    end

    // Operand codes, position and scale index of the lane.
    logic signed [7:0] a_1, b_1, a_11, b_11;
    logic [TOKEN_W-1:0] first_token, position_2;
    logic [ROW_W-1:0] token_offset_1;
    logic [SCALE_W-1:0] first_scale, scale_2, scale_17;
    logic [$clog2(ARR_GROUPS)-1:0] group_1;
    logic [COL_W-2:0] pair_index;
    always_ff @(posedge clk) begin
        if (start[0]) begin
            a_1 <= $signed(even[lane]);
            b_1 <= $signed(sat.data[lane][7:0]);
            token_offset_1 <= sat.tag.split ? lane % ROW_W'(ARR_GROUP_ROWS) : lane;
            group_1 <= sat.tag.split ? $bits(group_1)'(lane / ROW_W'(ARR_GROUP_ROWS)) : '0;
        end
        first_token <= TOKEN_W'(mem.start_prev) + sat.tag.token;
        first_scale <= (sat.tag.op == OP_Q ? SCALE_W'(MAX_HEADS) : SCALE_W'(2*MAX_HEADS)) +
            (sat.tag.split ? SCALE_W'(sat.tag.index[ROW_W-1:0]) * SCALE_W'(ARR_GROUPS) :
                             SCALE_W'(sat.tag.index[ROW_W-1:0]));
        if (start[1]) begin
            position_2 <= first_token + TOKEN_W'(token_offset_1);
            scale_2 <= first_scale + SCALE_W'(group_1);
        end
        if (odd_valid) pair_index <= sat.col[COL_W-1:1];
    end
    tinyllm_delay #(.WIDTH(16), .LAT(10)) code_delay (
        .clk, .in_data({a_1,b_1}), .out_data({a_11,b_11})
    );
    tinyllm_delay #(.WIDTH(SCALE_W), .LAT(15)) scale_delay (
        .clk, .in_data(scale_2), .out_data(scale_17)
    );

    // Phase = omega * position. A quarter turn added to the two top bits gives the cosine.
    logic [25:0] omega_3;
    logic [TOKEN_W-1:0] position_3;
    (* use_dsp = "yes" *) logic [27:0] phase_mul, phase_5;
    logic [27:0] turned;
    logic [7:0] tau_code;
    logic [1:0][TAU_ADDR_W-1:0] tau_addr;
    logic [17:0] fraction_6, fraction_8;
    logic negative_6, negative_10;
    logic [1:0] correction_9;
    assign turned = start[5] ? {phase_5[27] ^ phase_5[26],!phase_5[26],phase_5[25:0]} : phase_5;
    assign tau_code = turned[26] ? ~turned[25:18] : turned[25:18];
    always_ff @(posedge clk) begin
        omega_3 <= mem.omega_q_data;
        position_3 <= position_2;
        phase_mul <= 28'(omega_3 * position_3);
        phase_5 <= phase_mul;
        // The table runs backwards in odd quadrants.
        tau_addr[0] <= TAU_ADDR_W'(tau_code) + TAU_ADDR_W'(turned[26]);
        tau_addr[1] <= TAU_ADDR_W'(tau_code) + TAU_ADDR_W'(!turned[26]);
        fraction_6 <= turned[17:0];
        negative_6 <= turned[27];
    end
    tinyllm_delay #(.WIDTH(18), .LAT(2)) fraction_delay (
        .clk, .in_data(fraction_6), .out_data(fraction_8)
    );
    tinyllm_delay #(.WIDTH(1), .LAT(4)) sign_delay (
        .clk, .in_data(negative_6), .out_data(negative_10)
    );
    // Correction bits return at cycle 3 and hold for the two halves.
    tinyllm_delay #(.WIDTH(2), .LAT(6)) correction_delay (
        .clk, .in_data(mem.correction_q_data), .out_data(correction_9)
    );
    always_comb begin
        req = '0;
        // The word of the current pair stays valid until its last lane has used it.
        req.omega_rd_valid = odd_1;
        req.omega_rd_addr = 5'(pair_index);
        req.correction_rd_valid = start[2];
        req.correction_rd_addr = {position_2,pair_index};
        req.tau_rd_en = {2{start[6] || start[7]}};
        req.tau_rd_addr = tau_addr;
    end

    // Interpolation, floor, and the low bit set by the correction table.
    logic signed [10:0] difference_8;
    logic [16:0] tau_8;
    logic signed [29:0] interpolation;
    logic [16:0] tau_9;
    (* use_dsp = "yes" *) logic signed [36:0] z_10;
    logic beta_10, low_zero, floor_low, carry;
    logic [14:0] high_part;
    logic signed [15:0] cs, cosine, cosine_13, sine_13;
    always_ff @(posedge clk) begin
        difference_8 <= 11'(mem.tau_q_data[1] - mem.tau_q_data[0]);
        tau_8 <= mem.tau_q_data[0];
        interpolation <= $signed({1'b0,fraction_8}) * difference_8;
        tau_9 <= tau_8;
        z_10 <= 37'(interpolation) + $signed({2'b0,tau_9,18'b0});
        beta_10 <= start[9] ? correction_9[0] : correction_9[1];
        cs <= {high_part + 15'(carry),beta_10};
        if (start[11]) cosine <= cs;
        if (start[12]) {cosine_13,sine_13} <= {cosine,cs};
    end
    // floor(-z) is ~floor(z) unless z is an integer. Adding 1 where the low bit differs
    // from beta then reduces to one carry into bit 1.
    assign low_zero = negative_10 && z_10[19:0] == 0;
    assign {high_part,floor_low} = z_10[35:20] ^ {16{negative_10}};
    assign carry = low_zero ? floor_low || !beta_10 : floor_low && !beta_10;

    // Rotation with three products: P0 = c (a + b), x = P0 - b (c + s), y = P0 + a (s - c).
    // P0 carries the rounding term of the division by 32767.
    logic signed [8:0] ab_12;
    logic signed [15:0] cos_12;
    logic signed [24:0] p0_mul;
    (* use_dsp = "yes" *) logic signed [24:0] p0_14;
    logic signed [24:0] p0_15;
    logic signed [7:0] a_12, b_12, a_13, b_13, factor_14;
    logic signed [16:0] cs_14;
    logic signed [24:0] rotate_mul;
    (* use_dsp = "yes" *) logic signed [24:0] numerator;
    always_ff @(posedge clk) begin
        cos_12 <= cs;
        ab_12 <= 9'(a_11) + 9'(b_11);
        p0_mul <= cos_12 * ab_12;
        p0_14 <= p0_mul + 25'sd16383;
        if (start[14]) p0_15 <= p0_14;
        {a_12,b_12} <= {a_11,b_11};
        if (start[12]) {a_13,b_13} <= {a_12,b_12};
        factor_14 <= start[13] ? b_13 : a_13;
        cs_14 <= start[13] ? 17'(sine_13) + 17'(cosine_13) : 17'(sine_13) - 17'(cosine_13);
        rotate_mul <= factor_14 * cs_14;
        numerator <= start[15] ? p0_15 - rotate_mul : p0_15 + rotate_mul;
    end

    // n = 32768 h + l = 32767 h + (h + l), so the quotient is h with one correction.
    (* use_dsp = "no" *) logic signed [16:0] folded;
    logic signed [9:0] high_17, rotated, rotated_19;
    logic [16:0] mul_18, mul_19;
    scale_t scale_18;
    (* ram_style = "distributed" *) logic [$bits(scale_t)-1:0] scales [2**SCALE_W];
    logic signed [26:0] code_mul;
    (* use_dsp = "yes" *) logic signed [26:0] scaled;
    logic signed [10:0] rounded;
    logic [7:0] code;
    always_ff @(posedge clk) begin
        if (scale_wr_valid)
            scales[scale_wr_index[SCALE_W-1:0]] <=
                {$signed(scale_wr_data[31:25]) < 7'sd16,scale_wr_data[15:0]};
        folded <= 17'(numerator >>> 15) + $signed({2'b0,numerator[14:0]});
        high_17 <= 10'(numerator >>> 15);
        rotated <= high_17 + 10'(folded >= 17'sd32767) - 10'(folded < 0);
        scale_18 <= scales[scale_17];
        rotated_19 <= rotated;
        mul_19 <= scale_18.doubled ? {scale_18.mul,1'b0} : {1'b0,scale_18.mul};
        code_mul <= rotated_19 * $signed({1'b0,mul_19});
        scaled <= code_mul + 27'sd32768;
    end
    always_comb begin
        rounded = 11'(scaled >>> 16);
        if (scaled[15:0] == 0) rounded[0] = 0;
        code = rounded[10:7] == {4{rounded[10]}} ? rounded[7:0] : {rounded[10],{7{!rounded[10]}}};
    end
    logic [ROW_W-1:0] out_lane;
    always_ff @(posedge clk) begin
        if (!rst_n || clear) out_lane <= '0;
        else if (start[LANE_LAT]) out_lane <= out_lane == ROW_W'(LANES-1) ? '0 : out_lane + 1'b1;
        for (int m = 0; m < LANES; ++m)
            if (out_lane == ROW_W'(m)) begin
                if (start[LANE_LAT-1]) result[m][7:0] <= code;
                if (start[LANE_LAT]) result[m][15:8] <= code;
            end
        result_valid <= rst_n && !clear && start[LANE_LAT] && out_lane == ROW_W'(LANES-1);
    end
endmodule
