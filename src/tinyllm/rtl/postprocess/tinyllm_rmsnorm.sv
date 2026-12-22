// Two passes per run: one normalization factor per token, then nine tokens per channel.
// Tokens count from norm.first. A run starts at token 0 or holds a single token, and it
// reads the totals left by the last operation that wrote the same tokens.
module tinyllm_rmsnorm #(
    parameter int A_LAT = tinyllm_pkg::A_LAT,
    parameter int WORD_LAT = tinyllm_pkg::COEF_LAT - 1
) (
    input logic clk, rst_n, clear, ports_available,
    input logic norm_valid,
    output logic norm_ready, norm_done, busy,
    input tinyllm_pkg::norm_desc_t norm,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    // Layer coefficient words, returned WORD_LAT cycles after the request.
    output logic word_valid,
    output logic [tinyllm_pkg::SEG_W-1:0] word_segment,
    output logic [tinyllm_pkg::COL_W-1:0] word_col,
    output logic [tinyllm_pkg::LAYER_W-1:0] word_layer,
    input logic [31:0] word_q,
    output logic sum_read,
    output logic [tinyllm_pkg::SUM_ROW_W-1:0] sum_row,
    output logic [$clog2(tinyllm_pkg::SUM_BANKS)-1:0] sum_bank,
    input logic [39:0] sum_data
);
    import tinyllm_pkg::*;
    localparam int LANES = ARR_ROWS;
    localparam int BLOCKS = (L_MAX + LANES - 1) / LANES, BLOCK_W = $clog2(BLOCKS);
    localparam int LANE_W = $clog2(LANES);
    localparam int N1_LAT = 18;                  // sum read to the factor
    localparam int N2_LAT = A_LAT + 12;          // activation read to the clipped code
    localparam int FIFO_DEPTH = N2_LAT + 2;
    typedef struct packed {
        logic [13:0] u;
        logic signed [4:0] exponent;
    } factor_t;

    norm_desc_t work;
    logic start, final_norm, scale_request, scale_arrives, issuing, room, issue;

    assign norm_ready = rst_n && !clear && mem.model_ok && ports_available && !busy &&
        (norm.kind == NORM_FINAL ||
         (mem.half_ok[norm.layer[0]] && mem.half_layer[norm.layer[0]] == norm.layer));
    assign start = norm_valid && norm_ready;
    assign final_norm = work.kind == NORM_FINAL;
    always_ff @(posedge clk) begin
        if (!rst_n || clear) busy <= 0;
        else if (start) busy <= 1;
        else if (norm_done) busy <= 0;
        if (start) work <= norm;
        scale_request <= rst_n && !clear && start;
    end

    // Block count and size of the last block, by repeated subtraction. It ends long
    // before the first block does, since that takes MAX_HIDDEN cycles.
    logic [COUNT_W-1:0] remaining;
    logic [BLOCK_W-1:0] last_block;
    logic [LANES-1:0] last_mask;
    always_ff @(posedge clk) begin
        if (start) begin
            remaining <= norm.count;
            last_block <= '0;
        end else if (remaining > COUNT_W'(LANES)) begin
            remaining <= remaining - COUNT_W'(LANES);
            last_block <= last_block + 1'b1;
        end
        for (int m = 0; m < LANES; ++m) last_mask[m] <= COUNT_W'(m) < remaining;
    end

    // Pass 1, static scale. mean = (sum * mul * 2^6) >> t with t = shift + 6. An odd t
    // doubles the multiplier, so the shift is a multiple of two: 8 * coarse + 2 * fine.
    logic [31:0] scale;
    logic [4:0] shift_t, shift_even;
    logic [24:0] mean_mul;
    logic [1:0] mean_coarse, mean_fine;
    logic mean_rounds;
    logic [19:0] mean_bias;
    assign scale = final_norm ? mem.final_scale : word_q;
    assign shift_t = 5'(bounded_shift(8'($signed(scale[31:25])), -6, 19) + 8'sd6);
    assign shift_even = shift_t + 5'(shift_t[0]);
    tinyllm_pipe #(.LAT(WORD_LAT)) scale_delay (
        .clk, .rst_n, .kill(clear), .in_valid(scale_request), .in_data(1'b0),
        .out_valid(scale_arrives), .out_data()
    );
    always_ff @(posedge clk) begin
        if (scale_arrives) begin
            mean_mul <= shift_t[0] ? {scale[23:0],1'b0} : {1'b0,scale[23:0]};
            {mean_coarse,mean_fine} <= shift_even[4:1];
            mean_rounds <= shift_t > 6;
        end
        mean_bias <= mean_rounds ? 20'(27'd1 << {mean_coarse,mean_fine,1'b0} >> 7) : '0;
    end

    // One token per cycle.
    logic reading;
    logic [COUNT_W-1:0] tokens_left;
    logic [LANE_W-1:0] read_lane;
    logic [N1_LAT:0] stage;
    logic [N1_LAT:1] stage_q;
    logic first_block_end, issue_start;
    assign sum_read = reading;
    assign stage = {stage_q,sum_read};
    assign first_block_end = sum_read && (read_lane == LANE_W'(LANES-1) || tokens_left == 1);
    always_ff @(posedge clk) begin
        stage_q <= rst_n && !clear ? stage[N1_LAT-1:0] : '0;
        if (!rst_n || clear) reading <= 0;
        else if (scale_arrives) reading <= 1;
        else if (tokens_left == 1) reading <= 0;
        if (scale_arrives) begin
            tokens_left <= work.count;
            read_lane <= '0;
            sum_row <= '0;
            sum_bank <= '0;
        end else if (reading) begin
            tokens_left <= tokens_left - 1'b1;
            read_lane <= read_lane == LANE_W'(LANES-1) ? '0 : read_lane + 1'b1;
            sum_bank <= sum_bank == $bits(sum_bank)'(SUM_BANKS-1) ? '0 : sum_bank + 1'b1;
            if (sum_bank == $bits(sum_bank)'(SUM_BANKS-1)) sum_row <= sum_row + 1'b1;
        end
    end

    // 40 x 25 bit product in three cascaded slices.
    logic [16:0] part_0, part_1, low_0, low_1;
    logic [16:0] part_1_q;
    logic [5:0] part_2, part_2_q, part_2_r;
    logic [41:0] mul_0, mul_1;
    logic [30:0] mul_2;
    (* use_dsp = "yes" *) logic [42:0] sum_0, sum_1;
    (* use_dsp = "yes" *) logic [31:0] sum_2;
    logic [16:0] low_0_q;
    logic [65:0] product;
    logic [70:0] mean_1, mean, mean_2;
    logic mean_low_1, mean_tie;
    logic [69:0] mean_q, mu, mu_q;
    logic mu_zero;
    logic [4:0] top, top_1, top_2;
    logic [32:0] window_1;
    logic [20:0] window_2;
    logic [18:0] window_3;
    logic top_3, sticky_1, sticky_2, sticky_3, zero_1, zero_2, zero_3, zero_4;
    logic [18:0] w_round;
    logic [17:0] w;
    always_ff @(posedge clk) begin
        {part_2,part_1,part_0} <= sum_data;
        mul_0 <= part_0 * mean_mul;
        part_1_q <= part_1;
        part_2_q <= part_2;
        sum_0 <= 43'(mul_0) + 43'(mean_bias);
        mul_1 <= part_1_q * mean_mul;
        part_2_r <= part_2_q;
        sum_1 <= 43'(mul_1) + 43'(sum_0[42:17]);
        mul_2 <= part_2_r * mean_mul;
        low_0 <= sum_0[16:0];
        sum_2 <= 32'(mul_2) + 32'(sum_1[42:17]);
        low_1 <= sum_1[16:0];
        low_0_q <= low_0;
    end
    assign product = {sum_2,low_1,low_0_q};
    assign mean_2 = {product[64:0],6'b0};
    always_comb begin
        mean = mean_1 >> {mean_fine,1'b0};
        mean_tie = mean_rounds && mean_low_1 && (mean_fine == 0 || mean_1[1:0] == 0) &&
                   (!mean_fine[1] || mean_1[3:2] == 0) && (mean_fine != 3 || mean_1[5:4] == 0);
        if (mean_tie) mean[0] = 0;
    end
    always_ff @(posedge clk) begin
        mean_1 <= mean_2 >> {mean_coarse,3'b0};
        mean_low_1 <= (mean_coarse == 0 || mean_2[7:0] == 0) && (!mean_coarse[1] || mean_2[15:8] == 0) &&
                      (mean_coarse != 3 || mean_2[23:16] == 0);
        mean_q <= mean[69:0];
        mu <= mean_q + 70'(mem.epsilon);
    end

    // Leading bit pair above bit 23. It gives the exponent and the shift 6 + 2 * top.
    always_comb begin
        top = '0;
        for (int i = 0; i < 23; ++i)
            if (mu[24+2*i +: 2] != 0) top = 5'(i+1);
    end
    assign mu_zero = mu == 0;
    assign w_round = 19'(window_3[18:1]) + 19'(window_3[0] && (sticky_3 || window_3[1]));
    always_ff @(posedge clk) begin
        mu_q <= mu;
        top_1 <= top;
        zero_1 <= mu_zero;
        // The windows keep one bit below the rounding point; the rest is sticky.
        window_1 <= 33'(mu_q >> (5 + 7'({top_1[4:3],4'b0})));
        sticky_1 <= mu_q[4:0] != 0 || (top_1[4:3] != 0 && mu_q[20:5] != 0) || (top_1[4] && mu_q[36:21] != 0);
        top_2 <= top_1;
        zero_2 <= zero_1;
        window_2 <= 21'(window_1 >> {top_2[2:1],2'b0});
        sticky_2 <= sticky_1 || (top_2[2:1] != 0 && window_1[3:0] != 0) ||
                    (top_2[2] && window_1[7:4] != 0) || (top_2[2:1] == 3 && window_1[11:8] != 0);
        zero_3 <= zero_2;
        window_3 <= top_3 ? window_2[20:2] : window_2[18:0];
        sticky_3 <= sticky_2 || (top_3 && window_2[1:0] != 0);
        top_3 <= top_2[0];
        zero_4 <= zero_3;
        // A zero mean stands for 2^40 * 1e-5, whose mantissa is 171799.
        if (zero_4) w <= 18'd171799;
        else if (w_round < 65536) w <= 18'd65536;
        else if (w_round[18]) w <= 18'd262143;
        else w <= w_round[17:0];
    end

    // Interpolation between two neighbouring nodes.
    logic [9:0] fraction, fraction_1;
    logic [6:0] node_difference;
    logic [13:0] node_1;
    logic [16:0] node_mul;
    logic [23:0] node_2;
    (* use_dsp = "yes" *) logic [23:0] interpolated;
    factor_t new_factor;
    logic [4:0] top_late;
    tinyllm_delay #(.WIDTH(5), .LAT(N1_LAT-10)) exponent_delay (
        .clk, .in_data(top_1), .out_data(top_late)
    );
    always_ff @(posedge clk) begin
        fraction <= w[9:0];
        fraction_1 <= fraction;
        node_difference <= 7'(mem.r192_q_data[0] - mem.r192_q_data[1]);
        node_1 <= mem.r192_q_data[0];
        node_mul <= node_difference * fraction_1;
        node_2 <= {node_1,10'd512};
        interpolated <= node_2 - 24'(node_mul);
    end
    always_comb begin
        new_factor.u = interpolated[23:10];
        if (interpolated[9:0] == 0) new_factor.u[0] = 0;
        new_factor.exponent = $signed(top_late - 5'd9);
    end

    // Factor table: one bank per lane, one row per block of nine tokens.
    logic [LANE_W-1:0] write_lane;
    logic [BLOCK_W-1:0] write_row, read_row;
    always_ff @(posedge clk)
        if (start) begin
            write_lane <= '0;
            write_row <= '0;
        end else if (stage[N1_LAT]) begin
            write_lane <= write_lane == LANE_W'(LANES-1) ? '0 : write_lane + 1'b1;
            if (write_lane == LANE_W'(LANES-1)) write_row <= write_row + 1'b1;
        end

    // Pass 2 reads one channel of nine tokens per cycle. It may start before the first
    // factors are stored, because the codes return A_LAT cycles later.
    localparam int ISSUE_LEAD = N1_LAT - A_LAT;
    logic [HIDDEN_W-1:0] channel, gamma_channel, out_channel;
    logic [BLOCK_W-1:0] block, out_block;
    logic [TOKEN_W-1:0] block_first, out_first;
    logic channel_end, out_channel_end, column_end, codes_valid, result_valid, y_valid;
    logic word_issue, final_issue, first_seen;
    logic [SEG_W-1:0] gamma_base;
    tinyllm_pipe #(.LAT(ISSUE_LEAD)) issue_delay (
        .clk, .rst_n, .kill(clear), .in_valid(first_block_end && !first_seen), .in_data(1'b0),
        .out_valid(issue_start), .out_data()
    );
    assign channel_end = channel == HIDDEN_W'(MAX_HIDDEN-1);
    assign issue = issuing && room && mem.act_a_ready;
    always_ff @(posedge clk) begin
        if (start) first_seen <= 0;
        else if (first_block_end) first_seen <= 1;
        if (!rst_n || clear) issuing <= 0;
        else if (issue_start) issuing <= 1;
        else if (issue && channel_end && block == last_block) issuing <= 0;
        if (start) begin
            channel <= '0;
            block <= '0;
            block_first <= norm.first;
            gamma_channel <= '0;
        end else begin
            if (issue) channel <= channel_end ? '0 : channel + 1'b1;
            if (issue && channel_end) begin
                block <= block + 1'b1;
                block_first <= block_first + TOKEN_W'(LANES);
            end
            if (final_norm ? final_issue : word_issue)
                gamma_channel <= gamma_channel == HIDDEN_W'(MAX_HIDDEN-1) ? '0 : gamma_channel + 1'b1;
        end
        gamma_base <= work.kind == NORM_ATTN ? SEG_W'(SEG_GAMMA_ATTN) : SEG_W'(SEG_GAMMA_FFN);
    end
    // Gamma words return together with the codes.
    tinyllm_pipe #(.LAT(A_LAT-WORD_LAT)) word_delay (
        .clk, .rst_n, .kill(clear), .in_valid(issue && !final_norm), .in_data(1'b0),
        .out_valid(word_issue), .out_data()
    );
    tinyllm_pipe #(.LAT(A_LAT-1)) final_delay (
        .clk, .rst_n, .kill(clear), .in_valid(issue && final_norm), .in_data(1'b0),
        .out_valid(final_issue), .out_data()
    );
    assign word_valid = word_issue || (scale_request && !final_norm);
    assign word_layer = work.layer;
    assign word_segment = scale_request ? SEG_W'(SEG_SCALAR) : gamma_base + SEG_W'(gamma_channel >> COL_W);
    assign word_col = scale_request ? COL_W'(work.kind != NORM_ATTN) : gamma_channel[COL_W-1:0];

    tinyllm_pipe #(.WIDTH(1), .LAT(A_LAT)) read_tag (
        .clk, .rst_n, .kill(clear), .in_valid(issue), .in_data(channel_end),
        .out_valid(codes_valid), .out_data(column_end)
    );
    always_ff @(posedge clk)
        if (start) read_row <= '0;
        else if (codes_valid && column_end) read_row <= read_row + 1'b1;

    // code * u * gamma, shifted by 20 + offset and saturated to 12 bits.
    logic [31:0] gamma;
    logic [24:0] gamma_1, gamma_3;
    logic signed [7:0] gamma_shift;
    assign gamma = final_norm ? mem.gamma_q_data : word_q;
    always_ff @(posedge clk) begin
        gamma_1 <= gamma[24:0];
        gamma_shift <= 8'($signed(gamma[31:25])) + 8'sd14;
    end
    tinyllm_delay #(.WIDTH(25), .LAT(2)) gamma_delay (.clk, .in_data(gamma_1), .out_data(gamma_3));
    logic [LANES-1:0][11:0] result, y;
    for (genvar m = 0; m < LANES; ++m) begin : g_factor
        // A plain vector: a memory of structs would become registers.
        (* ram_style = "distributed" *) logic [$bits(factor_t)-1:0] factors [BLOCKS];
        factor_t factor;
        logic signed [15:0] code_1;
        logic [13:0] u_1;
        logic signed [4:0] exponent_1;
        (* use_dsp = "yes" *) logic signed [29:0] first_mul, first_product;
        logic [16:0] low_4;
        logic signed [12:0] high_4, high_5;
        logic signed [24:0] gamma_4, gamma_5;
        (* use_dsp = "yes" *) logic signed [41:0] low_mul, low_product;
        logic signed [37:0] high_mul;
        (* use_dsp = "yes" *) logic signed [37:0] high_product;
        logic [16:0] low_7;
        logic [5:0] offset_2, offset_7;
        logic [3:0] offset_8;
        logic [1:0] offset_9;
        logic [27:0] window_8;
        logic [15:0] window_9;
        logic signed [12:0] window_10;
        logic signed [12:0] rounded, rounded_11;
        logic sign_8, sign_9, sign_10, sign_11, high_8, high_9, high_10, high_11;
        logic sticky_8, sticky_9, sticky_10;
        logic signed [35:0] value;

        assign factor = factors[read_row];
        always_ff @(posedge clk)
            if (stage[N1_LAT] && write_lane == LANE_W'(m)) factors[write_row] <= new_factor;
        always_ff @(posedge clk) begin
            code_1 <= $signed(mem.act_q_data[m]);
            {u_1,exponent_1} <= factor;
            offset_2 <= 6'(bounded_shift(gamma_shift + 8'(exponent_1), 20, 60) - 8'sd20);
            first_mul <= code_1 * $signed({1'b0,u_1});
            first_product <= first_mul;
            {high_4,low_4} <= first_product;
            gamma_4 <= $signed(gamma_3);
            low_mul <= $signed({1'b0,low_4}) * gamma_4;
            high_5 <= high_4;
            gamma_5 <= gamma_4;
            low_product <= low_mul;
            high_mul <= high_5 * gamma_5;
            high_product <= high_mul + 38'(low_product >>> 17);
            low_7 <= low_product[16:0];
        end
        tinyllm_delay #(.WIDTH(6), .LAT(5)) offset_delay (.clk, .in_data(offset_2), .out_data(offset_7));
        assign value = 36'(high_product >>> 2);
        assign rounded = 13'(window_10 >>> 1) +
                         13'(window_10[0] && (sticky_10 || window_10[1]));
        // Windows end one bit below the rounding point.
        always_ff @(posedge clk) begin
            window_8 <= 28'(value >>> {offset_7[5:4],4'b0});
            high_8 <= offset_7[5:4] == 0 && value[34:27] != {8{value[35]}};
            sticky_8 <= high_product[1:0] != 0 || low_7 != 0 || (offset_7[5:4] != 0 && value[15:0] != 0) ||
                        (offset_7[5] && value[31:16] != 0);
            sign_8 <= value[35];
            offset_8 <= offset_7[3:0];
            window_9 <= 16'($signed(window_8) >>> {offset_8[3:2],2'b0});
            high_9 <= high_8 || (offset_8[3:2] == 0 && window_8[18:15] != {4{sign_8}}) ||
                      (!offset_8[3] && window_8[22:19] != {4{sign_8}}) ||
                      (offset_8[3:2] != 3 && window_8[26:23] != {4{sign_8}});
            sticky_9 <= sticky_8 || (offset_8[3:2] != 0 && window_8[3:0] != 0) ||
                        (offset_8[3] && window_8[7:4] != 0) || (offset_8[3:2] == 3 && window_8[11:8] != 0);
            sign_9 <= sign_8;
            offset_9 <= offset_8[1:0];
            window_10 <= 13'($signed(window_9) >>> offset_9);
            high_10 <= high_9 || (offset_9 == 0 && window_9[12] != sign_9) ||
                       (!offset_9[1] && window_9[13] != sign_9) || (offset_9 != 3 && window_9[14] != sign_9);
            sticky_10 <= sticky_9 || (offset_9 != 0 && window_9[0]) || (offset_9[1] && window_9[1]) ||
                         (offset_9 == 3 && window_9[2]);
            sign_10 <= sign_9;
            rounded_11 <= rounded;
            high_11 <= high_10;
            sign_11 <= sign_10;
            result[m] <= high_11 || rounded_11[12] != rounded_11[11] ?
                         {sign_11,{11{!sign_11}}} : rounded_11[11:0];
        end
    end
    tinyllm_pipe #(.LAT(N2_LAT-A_LAT)) result_delay (
        .clk, .rst_n, .kill(clear), .in_valid(codes_valid), .in_data(1'b0),
        .out_valid(result_valid), .out_data()
    );
    tinyllm_reserved_fifo #(.WIDTH(12*LANES), .DEPTH(FIFO_DEPTH)) output_fifo (
        .clk, .rst_n, .kill(clear), .reserve_valid(issue), .reserve_ready(room),
        .result_valid, .result_data(result), .discard_valid(1'b0), .discard_extra(1'b0),
        .pipeline_empty(), .out_valid(y_valid), .out_ready(mem.write_ready), .out_data(y)
    );

    // Writes leave in issue order, so counters give their coordinates.
    assign out_channel_end = out_channel == HIDDEN_W'(MAX_HIDDEN-1);
    assign norm_done = y_valid && mem.write_ready && out_channel_end && out_block == last_block;
    always_ff @(posedge clk)
        if (start) begin
            out_channel <= '0;
            out_block <= '0;
            out_first <= norm.first;
        end else if (y_valid && mem.write_ready) begin
            out_channel <= out_channel_end ? '0 : out_channel + 1'b1;
            if (out_channel_end) begin
                out_block <= out_block + 1'b1;
                out_first <= out_first + TOKEN_W'(LANES);
            end
        end

    always_comb begin
        req = '0;
        req.r192_rd_valid = stage[14];
        req.r192_rd_addr = w[17:10] - 8'd64;
        req.gamma_rd_valid = final_issue;
        req.gamma_rd_addr = gamma_channel;
        req.act_a_valid = issue;
        req.act_a_first = block_first;
        req.act_a_k = CHAN_W'(channel);
        req.act_a_mask = block == last_block ? last_mask : '1;
        req.write_valid = y_valid;
        req.write_region = 1;
        req.write_mask = out_block == last_block ? last_mask : '1;
        for (int m = 0; m < LANES; ++m) begin
            req.write_t[m] = out_first + TOKEN_W'(m);
            req.write_k[m] = CHAN_W'(out_channel);
            req.write_data[m] = 16'($signed(y[m]));
        end
    end
endmodule
