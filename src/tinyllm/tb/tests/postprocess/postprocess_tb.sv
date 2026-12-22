module postprocess_tb #(
    parameter int COEF_RD_LAT = tinyllm_pkg::COEF_RD_LAT
) (
    input logic clk, rst_n, kill, start,
    input logic copy_valid, copy_allowed,
    input logic [4:0] copy_layer,
    output logic copy_ready, scale_ok,
    output logic [4:0] scale_layer,
    output logic [24:0][31:0] scale_data,
    output logic lut_wr_valid,
    output logic [8:0] lut_wr_index,
    output logic [31:0] lut_wr_data,
    input logic [1:0] half_ok,
    input logic [1:0][4:0] half_layer,
    input logic [5:0] lm_written,
    input logic [9:0] count,
    input logic drn_valid, block_dest, branch_ready,
    output logic drn_ready, branch_valid, branch_take,
    input logic [26:0] drn_tag,
    input logic [8:0] drn_mask,
    input logic [5:0] drn_col,
    input logic [8:0][31:0] sums,
    input tinyllm_pkg::pv_norm_t pv_norm,
    output logic pv_free,
    output logic sat_valid, result_valid, out_valid,
    output logic [26:0] sat_tag, out_tag,
    output logic [8:0] sat_mask,
    output logic [5:0] sat_col, out_col,
    output logic [8:0][15:0] sat_data,
    output logic [8:0][31:0] normalized,
    output logic prod_valid,
    output logic [2:0][18:0] prod,
    output logic collect_valid, write_valid,
    output logic [8:0][10:0] write_k,
    output logic [8:0][8:0] write_t,
    output logic [8:0] write_mask,
    output logic [8:0] coef_en,
    output logic lm_rd_valid, half_free, lm_free,
    output logic [9:0] lm_rd_addr,
    output logic copying,
    output logic [4:0] half_free_layer,
    output logic [5:0] in_flight, queued,
    output logic returned_both
);
    import tinyllm_pkg::*;
    compute_rsp_t mem;
    compute_req_t req;
    drain_t drn;
    pp_item_t sat, out, branch_result;
    logic branch_result_valid, branch_done, res_result_valid, rope_result_valid;
    pp_item_t res_result, rope_result;
    logic [8:0][31:0] coef_data, coef_q;
    logic [8:0] coef_q_en;
    logic [2:0][31:0] lm_data, lm_q;
    logic lm_q_valid;
    logic do_rope, do_res, do_direct;
    localparam int ROPE_LAT = 19, RES_LAT = 6;
    logic scale_wr_valid;

    function automatic logic [31:0] coefficient(int word_index, int layer);
        logic signed [6:0] shift;
        logic [15:0] mul;
        if (word_index >= 5824 && word_index < 6112)
            return 32'h864233e1 ^ 32'(word_index*13 + layer*57);
        case (word_index%7)
            0: shift = -7;
            1: shift = 51;
            default: shift = 18 + 7'((word_index + layer)%16);
        endcase
        mul = 16'(32768 + (word_index*17 + layer*19)%32768);
        return {shift,9'b0,mul};
    endfunction

    always_comb begin
        for (int b = 0; b < 9; ++b)
            coef_data[b] = coefficient((int'(req.coef_rd_addr[b][9:6])*9+b)*64 +
                                       int'(req.coef_rd_addr[b][5:0]), int'(req.coef_rd_layer));
        for (int b = 0; b < 3; ++b)
            lm_data[b] = coefficient(int'(req.lm_rd_addr[9:6])*192 + b*64 +
                                    int'(req.lm_rd_addr[5:0]), 31);
    end
    always_comb begin
        mem = '0;
        mem.half_ok = half_ok;
        mem.half_layer = half_layer;
        mem.lm_written = lm_written;
        mem.start_count = count;
        mem.model.hidden = 576;
        mem.coef_q_en = coef_q_en;
        mem.coef_q_data = coef_q;
        mem.lm_q_valid = lm_q_valid;
        mem.lm_q_data = lm_q;
        mem.collect_ready = !block_dest;
        mem.write_ready = !block_dest;
    end
    tinyllm_pipe #(.WIDTH(297), .LAT(COEF_RD_LAT)) bank_read (
        .clk, .rst_n, .kill, .in_valid(1'b1), .in_data({req.coef_rd_en,coef_data}),
        .out_valid(), .out_data({coef_q_en,coef_q})
    );
    tinyllm_pipe #(.WIDTH(96), .LAT(COEF_RD_LAT)) lm_read (
        .clk, .rst_n, .kill, .in_valid(req.lm_rd_valid), .in_data(lm_data), .out_valid(lm_q_valid), .out_data(lm_q)
    );
    for (genvar m = 0; m < 9; ++m) begin : g_lane
        assign drn.data[m] = sums[m][29:0];
        assign normalized[m] = 32'($signed(dut.lanes.g_lane[m].normalized));
    end
    assign drn.tag = drain_tag_t'(drn_tag);
    assign drn.mask = drn_mask;
    assign drn.col = drn_col;
    assign do_rope = branch_valid && (sat.tag.op == OP_Q || sat.tag.op == OP_K) && sat.col[0];
    assign do_direct = branch_valid && (sat.tag.op == OP_QK || sat.tag.op == OP_HEAD);
    assign do_res = branch_valid && (sat.tag.op == OP_O || sat.tag.op == OP_DOWN ||
                                     sat.tag.op == OP_GATE || sat.tag.op == OP_UP);
    tinyllm_pipe #(.WIDTH($bits(pp_item_t)), .LAT(RES_LAT)) res (
        .clk, .rst_n, .kill(kill || start), .in_valid(do_res), .in_data(sat),
        .out_valid(res_result_valid), .out_data(res_result)
    );
    tinyllm_pipe #(.WIDTH($bits(pp_item_t)), .LAT(ROPE_LAT)) rope (
        .clk, .rst_n, .kill(kill || start), .in_valid(do_rope), .in_data(sat),
        .out_valid(rope_result_valid), .out_data(rope_result)
    );
    tinyllm_pipe #(.LAT(1)) direct_done (
        .clk, .rst_n, .kill(kill || start), .in_valid(do_direct), .in_data(1'b0),
        .out_valid(branch_done), .out_data()
    );
    assign branch_result_valid = res_result_valid || rope_result_valid;
    assign branch_result = rope_result_valid ? rope_result : res_result;
    tinyllm_postprocess #(.COEF_RD_LAT(COEF_RD_LAT)) dut (
        .clk, .rst_n, .clear(kill || start), .copy_valid, .copy_layer, .copy_allowed, .copy_ready,
        .scale_ok, .scale_layer, .scale_wr_valid, .lut_wr_valid, .copy_wr_index(lut_wr_index), .copy_wr_data(lut_wr_data),
        .word_valid(1'b0), .word_layer('0), .word_segment('0), .word_col('0), .word_q(),
        .mem, .req, .pv_norm, .pv_free, .drn_valid, .drn_ready, .drn,
        .branch_ready, .branch_take, .branch_valid, .sat_valid, .sat_last(), .sat, .prod_valid, .prod,
        .branch_result_valid, .branch_done, .branch_result(branch_result.data), .result_valid,
        .out_valid, .out_last(), .out_fire(), .idle(), .out
    );
    assign sat_tag = sat.tag;
    assign sat_mask = sat.mask;
    assign sat_col = sat.col;
    assign sat_data = sat.data;
    assign out_tag = out.tag;
    assign out_col = out.col;
    assign collect_valid = req.collect_valid;
    assign write_valid = req.write_valid;
    assign write_k = req.write_k;
    assign write_t = req.write_t;
    assign write_mask = req.write_mask;
    assign coef_en = req.coef_rd_en;
    assign lm_rd_valid = req.lm_rd_valid;
    assign lm_rd_addr = req.lm_rd_addr;
    assign half_free = req.half_free;
    assign half_free_layer = req.half_free_layer;
    assign lm_free = req.lm_free;
    assign copying = dut.copying;
    assign in_flight = dut.output_fifo.in_flight;
    assign queued = dut.output_fifo.queued;
    assign returned_both = dut.result_valid && dut.discarded;
    always_ff @(posedge clk) if (scale_wr_valid) scale_data[lut_wr_index[4:0]] <= lut_wr_data;
    always @(posedge clk) if (rst_n && !kill && !start) begin
        assert (int'(in_flight) + int'(queued) <= 32) else $fatal(1, "output credit overflow");
        assert (!(res_result_valid && rope_result_valid)) else $fatal(1, "overlapping branch results");
        assert (!(branch_result_valid && sat_valid && !branch_valid)) else $fatal(1, "overlapping FIFO returns");
    end
endmodule
