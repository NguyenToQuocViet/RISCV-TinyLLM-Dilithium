module tinyllm_rmsnorm #(
    parameter int A_LAT = 1, COEF_RD_LAT = 1
) (
    input logic clk, rst_n, clear, ports_available,
    input logic norm_valid,
    output logic norm_ready, norm_done, busy,
    input tinyllm_pkg::norm_desc_t norm,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output logic sum_read,
    output logic [8:0] sum_token,
    input logic [39:0] sum_data
);
    import tinyllm_pkg::*;
    localparam int READ_LAT = A_LAT > COEF_RD_LAT ? A_LAT : COEF_RD_LAT;
    localparam int N1_LAT = 5;
    localparam int N2_LAT = READ_LAT + 3;
    typedef enum logic [2:0] {IDLE, SCALE, SCALE_WAIT, FACTORS, CHANNELS, DRAIN} state_t;
    typedef struct packed {
        logic [5:0] block;
        logic [9:0] channel;
        logic [8:0] mask;
        logic last;
    } vector_tag_t;

    state_t state;
    norm_desc_t work;
    logic [9:0] end_token, factor_token;
    logic more_factors, scale_arrives, final_norm;
    logic [31:0] mu_scale, coef_word, gamma, layer_gamma, final_gamma;
    logic [7:0] node_addr;
    logic mu_valid, result_valid;
    logic [13:0] coef_index;
    logic [3:0] coef_bank, bank_q;
    logic [5:0] block_index;
    logic [9:0] channel;
    logic issue, room, norm_u_valid, calc_valid, y_valid;
    logic [8:0] u_token;
    logic [13:0] u;
    logic signed [4:0] exponent;
    logic [8:0][18:0] vec_read, vec_q;
    logic [8:0][15:0] residual_q, result, y;
    vector_tag_t issuing, aligned, written;

    assign busy = state != IDLE;
    assign norm_ready = rst_n && !clear && mem.model_ok && ports_available && !busy &&
        (norm.kind == NORM_FINAL ||
         (mem.half_ok[norm.layer[0]] && mem.half_layer[norm.layer[0]] == norm.layer));
    assign final_norm = work.kind == NORM_FINAL;
    assign sum_read = rst_n && !clear && state == FACTORS && more_factors;
    assign sum_token = factor_token[8:0];
    assign issue = rst_n && !clear && state == CHANNELS && room && mem.act_a_ready;
    assign norm_done = y_valid && mem.write_ready && written.last;

    assign coef_index = state == SCALE ? (work.kind == NORM_ATTN ? 14'd7296 : 14'd7297) :
        (work.kind == NORM_ATTN ? 14'd6144 : 14'd6720) + 14'(channel);
    assign coef_bank = 4'(coef_index[13:6] % 8'd9);
    assign coef_word = mem.coef_q_data[bank_q];

    always_comb begin
        issuing.block = block_index;
        issuing.channel = channel;
        issuing.last = channel == 575 && 10'(block_index)*10'd9 + 10'd9 >= end_token;
        req = '0;
        req.coef_rd_layer = work.layer;
        if (!final_norm && (state == SCALE || issue) && !clear) begin
            req.coef_rd_en[coef_bank] = 1;
            req.coef_rd_addr[coef_bank] = {work.layer[0],4'(coef_index[13:6]/8'd9),coef_index[5:0]};
        end
        req.r192_rd_valid = mu_valid;
        req.r192_rd_addr = node_addr;
        req.gamma_rd_valid = final_norm && issue;
        req.gamma_rd_addr = channel;
        req.act_a_valid = issue;
        req.act_a_first = 9'(block_index * 9);
        req.act_a_k = 11'(channel);
        req.write_valid = y_valid;
        req.write_region = 1;
        req.write_mask = written.mask;
        for (int m = 0; m < 9; ++m) begin
            issuing.mask[m] = 10'(req.act_a_first) + 10'(m) >= 10'(work.first) &&
                              10'(req.act_a_first) + 10'(m) < end_token;
            req.write_t[m] = 9'(written.block * 9 + m);
            req.write_k[m] = 11'(written.channel);
            req.write_data[m] = y[m];
        end
        req.act_a_mask = issuing.mask;
    end

    tinyllm_pipe #(.WIDTH(4), .LAT(COEF_RD_LAT)) coef_tag (
        .clk, .rst_n, .kill(clear), .in_valid(!final_norm && (state == SCALE || issue)),
        .in_data(coef_bank), .out_valid(), .out_data(bank_q)
    );
    tinyllm_pipe #(.WIDTH(1), .LAT(COEF_RD_LAT)) scale_delay (
        .clk, .rst_n, .kill(clear), .in_valid(state == SCALE && !final_norm),
        .in_data(1'b0), .out_valid(scale_arrives), .out_data()
    );

    logic sum_q_valid, product_valid, interpolation_valid;
    logic [8:0] sum_q_token, product_token, mu_token, interpolation_token;
    logic [63:0] product;
    logic [69:0] mu_raw, mu;
    logic signed [6:0] mu_shift;
    logic signed [70:0] mu_right, w_rounded;
    logic [17:0] w;
    logic signed [4:0] e, interpolation_e;
    logic signed [7:0] highest_bit;
    logic [6:0] w_shift;
    logic [9:0] fraction;
    logic [6:0] node_difference;
    logic [23:0] numerator;
    logic signed [24:0] interpolated;

    tinyllm_pipe #(.WIDTH(9), .LAT(1)) sum_tag (
        .clk, .rst_n, .kill(clear), .in_valid(sum_read), .in_data(sum_token),
        .out_valid(sum_q_valid), .out_data(sum_q_token)
    );
    tinyllm_pipe #(.WIDTH(73), .LAT(1)) mean_product (
        .clk, .rst_n, .kill(clear), .in_valid(sum_q_valid),
        .in_data({sum_q_token,64'(sum_data * mu_scale[23:0])}),
        .out_valid(product_valid), .out_data({product_token,product})
    );
    assign mu_shift = 7'(bounded_shift(8'($signed(mu_scale[31:25])), -6, 19));
    tinyllm_rshift_rne #(.WIDTH(71)) mean_round (
        .clk, .rst_n, .kill(clear), .in_valid(product_valid), .in_data($signed({7'b0,product})),
        .shift(7'(mu_shift)), .out_valid(), .out_data(mu_right)
    );
    tinyllm_pipe #(.WIDTH(79), .LAT(1)) mean (
        .clk, .rst_n, .kill(clear), .in_valid(product_valid),
        .in_data({product_token,
                  (mu_shift < 0 ? 70'(product) << -mu_shift : 70'(mu_right)) + 70'(mem.epsilon)}),
        .out_valid(mu_valid), .out_data({mu_token,mu_raw})
    );
    assign mu = mu_raw == 0 ? 70'd10995116 : mu_raw;
    always_comb begin
        highest_bit = 0;
        for (int b = 0; b < 70; ++b)
            if (mu[b]) highest_bit = 8'(b);
        // A corrupt, nonzero epsilon can also put the exponent below -9.
        e = 5'(bounded_shift((highest_bit - 8'sd40) >>> 1, -9, 14));
        w_shift = 7'(8'sd24 + 8'(e) * 8'sd2);
    end
    tinyllm_rshift_rne #(.WIDTH(71)) mantissa_round (
        .clk, .rst_n, .kill(clear), .in_valid(mu_valid), .in_data($signed({1'b0,mu})),
        .shift(w_shift), .out_valid(), .out_data(w_rounded)
    );
    assign w = w_rounded < 65536 ? 18'd65536 : w_rounded > 262143 ? 18'd262143 : 18'(w_rounded);
    assign node_addr = w[17:10] - 8'd64;
    tinyllm_pipe #(.WIDTH(24), .LAT(1)) node_tag (
        .clk, .rst_n, .kill(clear), .in_valid(mu_valid), .in_data({mu_token,e,w[9:0]}),
        .out_valid(interpolation_valid), .out_data({interpolation_token,interpolation_e,fraction})
    );
    assign node_difference = 7'(mem.r192_q_data[0] - mem.r192_q_data[1]);
    assign numerator = {mem.r192_q_data[0],10'd0} - 24'(node_difference * fraction);
    tinyllm_rshift_rne #(.WIDTH(25), .LAT(1)) interpolate (
        .clk, .rst_n, .kill(clear), .in_valid(interpolation_valid),
        .in_data($signed({1'b0,numerator})), .shift(7'd10),
        .out_valid(norm_u_valid), .out_data(interpolated)
    );
    tinyllm_pipe #(.WIDTH(14), .LAT(N1_LAT-4)) factor_tag (
        .clk, .rst_n, .kill(clear), .in_valid(interpolation_valid),
        .in_data({interpolation_token,interpolation_e}), .out_valid(),
        .out_data({u_token,exponent})
    );
    assign u = 14'(interpolated);

    tinyllm_pipe #(.WIDTH(171), .LAT(READ_LAT-1)) factor_read_align (
        .clk, .rst_n, .kill(clear), .in_valid(1'b1), .in_data(vec_read),
        .out_valid(), .out_data(vec_q)
    );
    tinyllm_pipe #(.WIDTH(144), .LAT(READ_LAT-A_LAT)) act_read_align (
        .clk, .rst_n, .kill(clear), .in_valid(mem.act_q_valid), .in_data(mem.act_q_data),
        .out_valid(), .out_data(residual_q)
    );
    tinyllm_pipe #(.WIDTH(32), .LAT(READ_LAT-COEF_RD_LAT)) coef_align (
        .clk, .rst_n, .kill(clear), .in_valid(1'b1), .in_data(coef_word),
        .out_valid(), .out_data(layer_gamma)
    );
    tinyllm_pipe #(.WIDTH(32), .LAT(READ_LAT-1)) gamma_align (
        .clk, .rst_n, .kill(clear), .in_valid(mem.gamma_q_valid), .in_data(mem.gamma_q_data),
        .out_valid(), .out_data(final_gamma)
    );
    assign gamma = final_norm ? final_gamma : layer_gamma;
    tinyllm_pipe #(.WIDTH($bits(vector_tag_t)), .LAT(READ_LAT)) read_coordinates (
        .clk, .rst_n, .kill(clear), .in_valid(issue), .in_data(issuing),
        .out_valid(calc_valid), .out_data()
    );
    tinyllm_pipe #(.WIDTH($bits(vector_tag_t)), .LAT(N2_LAT)) result_coordinates (
        .clk, .rst_n, .kill(clear), .in_valid(issue), .in_data(issuing),
        .out_valid(result_valid), .out_data(aligned)
    );
    for (genvar m = 0; m < 9; ++m) begin : g_factor
        (* ram_style = "distributed" *) logic [18:0] factors [57];
        logic signed [29:0] first_product;
        logic signed [53:0] rounded;
        logic [31:0] gamma_q;
        logic signed [4:0] exponent_q;
        logic signed [7:0] shift;
        logic product_ready;
        logic signed [11:0] clipped;

        always_ff @(posedge clk) begin
            if (norm_u_valid && u_token % 9'd9 == 9'(m))
                factors[6'(u_token / 9'd9)] <= {u,exponent};
            if (issue) vec_read[m] <= factors[block_index];
        end
        tinyllm_pipe #(.WIDTH(67), .LAT(1)) normalized_product (
            .clk, .rst_n, .kill(clear), .in_valid(calc_valid),
            .in_data({30'($signed(residual_q[m]) * $signed({1'b0,vec_q[m][18:5]})),gamma,vec_q[m][4:0]}),
            .out_valid(product_ready), .out_data({first_product,gamma_q,exponent_q})
        );
        assign shift = bounded_shift(8'($signed(gamma_q[31:25])) + 8'sd14 + 8'(exponent_q), 20, 60);
        tinyllm_requant_datapath #(.Q_W(30), .NONLINEAR(1), .S_MIN(20), .S_MAX(60)) apply_gamma (
            .clk, .rst_n, .kill(clear), .in_valid(product_ready), .q(first_product),
            .mul(gamma_q[24:0]), .shift_offset(6'(shift - 8'sd20)),
            .out_valid(), .out_data(rounded)
        );
        tinyllm_sat #(.IN_W(54), .OUT_W(12)) clip (
            .clk, .rst_n, .kill(clear), .in_valid(result_valid), .in_data(rounded),
            .out_valid(), .out_data(clipped)
        );
        assign result[m] = 16'(clipped);
    end
    tinyllm_reserved_fifo #(.WIDTH($bits(vector_tag_t)+144), .DEPTH(N2_LAT+2)) output_fifo (
        .clk, .rst_n, .kill(clear), .reserve_valid(issue), .reserve_ready(room),
        .result_valid, .result_data({aligned,result}), .discard_valid(1'b0), .discard_extra(1'b0),
        .pipeline_empty(), .out_valid(y_valid), .out_ready(mem.write_ready), .out_data({written,y})
    );

    always_ff @(posedge clk) begin
        if (!rst_n || clear) state <= IDLE;
        else case (state)
            IDLE: if (norm_valid && norm_ready) begin
                work <= norm;
                end_token <= 10'(norm.first) + norm.count;
                factor_token <= 10'(norm.first);
                more_factors <= 1;
                block_index <= 6'(norm.first / 9'd9);
                channel <= 0;
                state <= SCALE;
            end
            SCALE: if (final_norm) begin
                mu_scale <= mem.final_scale;
                state <= FACTORS;
            end else state <= SCALE_WAIT;
            SCALE_WAIT: if (scale_arrives) begin
                mu_scale <= coef_word;
                state <= FACTORS;
            end
            FACTORS: begin
                if (sum_read) begin
                    factor_token <= factor_token + 1'b1;
                    if (factor_token + 1'b1 == end_token) more_factors <= 0;
                end
                if (norm_u_valid && 10'(u_token) + 10'd1 == end_token) state <= CHANNELS;
            end
            CHANNELS: if (issue) begin
                if (issuing.last) state <= DRAIN;
                else if (channel == 575) begin
                    block_index <= block_index + 1'b1;
                    channel <= 0;
                end else channel <= channel + 1'b1;
            end
            DRAIN: if (norm_done) state <= IDLE;
            default: state <= IDLE;
        endcase
    end
endmodule
