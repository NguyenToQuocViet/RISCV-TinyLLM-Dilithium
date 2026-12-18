module residual_ffn_tb (
    input logic clk, rst_n, clear,
    input logic sat_valid,
    input tinyllm_pkg::pp_item_t sat,
    input logic [1:0][31:0] align_scale,
    input logic [2:0][18:0] prod,
    input logic [8:0][15:0] old_codes,
    input logic param_valid,
    input logic [4:0] table_layer,
    input logic [10:0] param_index,
    input logic [31:0] param_data,
    output logic [1:0] silu_req,
    output logic [1:0][11:0] silu_addr,
    output logic silu_half,
    output logic [8:0] ffn_mask,
    output logic [8:0][8:0] ffn_read_token,
    output logic res_valid, ffn_valid,
    output logic [8:0][15:0] res_data, ffn_data,
    output logic sum_done, align_valid, product_valid,
    output logic [8:0][31:0] align_left, align_right,
    output logic [1:0][39:0] ffn_product,
    output logic [39:0] forwarded
);
    import tinyllm_pkg::*;
    compute_req_t res_req, ffn_req;
    compute_rsp_t mem;
    pp_item_t res, ffn;
    square_t square;
    logic old_valid;
    logic [8:0][15:0] old_data;
    logic [1:0] silu_en;
    logic [1:0][11:0] silu_data;
    logic [24:0][31:0] scales;

    tinyllm_pipe #(.WIDTH(144), .LAT(2)) b_read (
        .clk, .rst_n, .kill(clear), .in_valid(res_req.act_b_valid || ffn_req.act_b_valid),
        .in_data(old_codes), .out_valid(old_valid), .out_data(old_data)
    );
    tinyllm_coefficients coefficients (
        .clk, .rst_n, .kill(clear), .param_valid, .param_half(1'b1), .param_kind(2'd2),
        .param_index(16'(param_index)), .param_data, .half_ok(2'b10), .half_layer({table_layer,5'd0}),
        .coef_rd_layer('0), .coef_rd_en('0), .coef_rd_addr('0), .coef_q_en(), .coef_q_data(),
        .lm_rd_valid(1'b0), .lm_rd_addr('0), .lm_q_valid(), .lm_q_data(),
        .silu_rd_layer(ffn_req.silu_rd_layer), .silu_rd_half(ffn_req.silu_rd_half),
        .silu_rd_en(ffn_req.silu_rd_en), .silu_rd_addr(ffn_req.silu_rd_addr),
        .silu_q_en(silu_en), .silu_q_data(silu_data)
    );
    always_comb begin
        mem = '0;
        mem.old_data = old_data;
        mem.old_valid = old_valid;
        mem.silu_q_en = silu_en;
        mem.silu_q_data = silu_data;
        mem.start_count = 3;
        mem.model.hidden = 576;
        scales = '0;
        {scales[22],scales[21]} = align_scale;
    end
    tinyllm_residual #(.B_LAT(2)) residual (
        .clk, .rst_n, .clear, .sat_valid(sat_valid && sat.tag.op == OP_O), .sat,
        .scale_data(scales), .mem, .req(res_req), .result_valid(res_valid), .result(res), .square
    );
    tinyllm_ffn #(.B_LAT(2)) ffn_path (
        .clk, .rst_n, .clear, .sat_valid(sat_valid && sat.tag.op != OP_O), .sat,
        .prod, .mem, .req(ffn_req), .result_valid(ffn_valid), .result(ffn)
    );
    // Read bank zero at the actual write edge to exercise same-cell forwarding.
    tinyllm_square_sum #(.SUM_LAT(2)) totals (
        .clk, .rst_n, .clear, .square, .sum_done,
        .read_valid(totals.pending), .read_token(9'd0), .read_sum(forwarded)
    );
    tinyllm_pipe #(.LAT(2)) align_tag (
        .clk, .rst_n, .kill(clear), .in_valid(residual.old_valid), .in_data(1'b0),
        .out_valid(align_valid), .out_data()
    );
    for (genvar m = 0; m < 9; ++m) begin : g_aligned
        assign align_left[m] = residual.g_lane[m].left;
        assign align_right[m] = residual.g_lane[m].right;
    end
    for (genvar g = 0; g < 2; ++g) begin : g_wide_product
        assign ffn_product[g] = ffn_path.g_product[g].scale_product.full_product[39:0];
    end
    assign product_valid = ffn_path.g_product[0].product_valid;
    assign res_data = res.data;
    assign ffn_data = ffn.data;
    assign ffn_mask = ffn.mask;
    assign ffn_read_token = ffn_req.act_b_t;
    assign silu_req = ffn_req.silu_rd_en;
    assign silu_addr = ffn_req.silu_rd_addr;
    assign silu_half = ffn_req.silu_rd_half;
endmodule
