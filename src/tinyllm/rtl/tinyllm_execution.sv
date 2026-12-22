// All compute consumers and destinations at the micro-operation boundary.
module tinyllm_execution #(
    parameter int A_LAT = tinyllm_pkg::A_LAT, B_LAT = tinyllm_pkg::B_LAT,
    parameter int W_LAT = tinyllm_pkg::W_LAT, KV_LAT = tinyllm_pkg::KV_LAT,
    parameter int COEF_RD_LAT = tinyllm_pkg::COEF_RD_LAT,
    parameter int A_TREE_LAT = tinyllm_pkg::A_TREE_LAT,
    parameter int DRN_FIFO_DEPTH = tinyllm_pkg::DRN_FIFO_DEPTH,
    parameter int PP_OUT_DEPTH = 32, EG_FIFO_DEPTH = 32,
    parameter int QK_LAT = 1, ARG_LAT = 1
) (
    input logic clk, rst_n,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    input logic [tinyllm_pkg::LAYER_W-1:0] run_layer,
    input tinyllm_pkg::op_t run_op,
    input logic layer_end, attn_end,
    input logic mm_valid,
    output logic mm_ready,
    input tinyllm_pkg::mm_desc_t mm,
    input logic norm_valid,
    output logic norm_ready,
    input tinyllm_pkg::norm_desc_t norm,
    input logic copy_valid,
    output logic copy_ready,
    input logic [tinyllm_pkg::LAYER_W-1:0] copy_layer,
    output logic norm_done, q_done, kv_done, ctx_done, product_done,
    output logic res_write_done, sum_done
);
    import tinyllm_pkg::*;
    compute_req_t scheduler, emb_req, norm_req, rope_req, res_req, ffn_req, arg_req;
    pv_norm_t pv_norm;
    drain_t drn;
    pp_item_t sat, out;
    logic [ARR_ROWS-1:0][15:0] rope_result, res_result, ffn_result, branch_result;
    square_t square;
    total_t total;
    logic clear, norm_busy, emb_busy, copy_busy;
    logic scale_ok, scale_wr_valid, lut_wr_valid;
    logic [COPY_W-1:0] copy_wr_index;
    logic [31:0] copy_wr_data, word_q;
    logic word_valid;
    logic [LAYER_W-1:0] word_layer;
    logic [SEG_W-1:0] word_segment;
    logic [COL_W-1:0] word_col;
    logic [SUM_ROW_W-1:0] sum_row;
    logic [$clog2(SUM_BANKS)-1:0] sum_bank;
    logic [39:0] sum_data;
    logic sum_read, sum_committed;
    logic array_ready, array_enabled, pp_idle, pp_drained, drn_valid, ports_free;
    logic branch_ready, branch_take, branch_valid, branch_result_valid;
    logic rope_valid, res_valid, ffn_valid, out_valid, out_last, out_fire, sat_last;
    logic score_ready, qk_reserve, qk_done, arg_ready, arg_reserve, arg_item_done;
    logic exp_valid, exp_ready, pv_free, prod_valid;
    logic [ARR_ROWS-1:0][7:0] exp_data;
    logic [ARR_GROUPS-1:0][18:0] prod;

    // The scheduler offers a norm, a copy or an array operation only after the previous
    // user of the shared ports has finished, so registered conditions are enough here.
    assign clear = mem.clear;
    assign array_enabled = !norm_busy && !emb_busy;
    assign mm_ready = array_ready && array_enabled;
    assign kv_done = mem.kv_done && !clear;
    assign q_done = out_fire && out_last && out.tag.op == OP_Q;
    assign ctx_done = out_fire && out_last && out.tag.op == OP_PV;
    assign product_done = out_fire && out_last && out.tag.op == OP_UP;
    assign res_write_done = out_fire && out_last && (out.tag.op == OP_O || out.tag.op == OP_DOWN);
    assign sum_done = sum_committed && !emb_busy;

    always_ff @(posedge clk)
        ports_free <= rst_n && !clear && array_ready && pp_idle && !drn_valid && !emb_busy && !copy_busy;
    always_ff @(posedge clk) begin
        if (!rst_n || clear) copy_busy <= 0;
        else if (copy_valid && copy_ready) copy_busy <= 1;
        else if (scale_ok) copy_busy <= 0;
    end
    // An FFN item holds admission for five cycles, so the registered flag already covers
    // the last gate item when the first up item is offered.
    always_ff @(posedge clk) pp_drained <= pp_idle;
    always_comb begin
        branch_ready = 1;
        if (drn.col == 0)
            case (drn.tag.op)
                OP_QK: if (drn.tag.index == 0) branch_ready &= score_ready;
                OP_UP: if (drn.tag.split || drn.tag.token == 0) branch_ready &= pp_drained;
                OP_HEAD: branch_ready &= arg_ready;
                default: ;
            endcase
    end
    assign qk_reserve = branch_take && drn.tag.op == OP_QK && drn.tag.index == 0 && drn.col == 0;
    assign arg_reserve = branch_take && drn.tag.op == OP_HEAD && drn.col == 0;
    assign branch_result_valid = rope_valid || res_valid || ffn_valid;
    assign branch_result = rope_valid ? rope_result : res_valid ? res_result : ffn_result;

    tinyllm_compute_datapath #(.A_LAT(A_LAT), .W_LAT(W_LAT), .KV_LAT(KV_LAT),
        .COEF_RD_LAT(COEF_RD_LAT), .A_TREE_LAT(A_TREE_LAT),
        .DRN_FIFO_DEPTH(DRN_FIFO_DEPTH), .PP_OUT_DEPTH(PP_OUT_DEPTH)) datapath (
        .clk, .rst_n, .clear, .mem, .req, .scheduler, .mm_valid(mm_valid && array_enabled),
        .mm_ready(array_ready), .mm, .copy_valid, .copy_allowed(!norm_busy), .copy_layer, .copy_ready,
        .scale_ok, .scale_wr_valid, .lut_wr_valid, .copy_wr_index, .copy_wr_data,
        .word_valid, .word_layer, .word_segment, .word_col, .word_q,
        .exp_valid, .exp_data, .exp_ready, .pv_norm, .pv_free, .drn_valid, .drn_ready(), .drn,
        .branch_ready, .branch_take, .branch_valid, .branch_result_valid,
        .branch_done(qk_done || arg_item_done), .branch_result, .sat_valid(), .sat_last, .sat,
        .prod_valid, .prod, .result_valid(), .out_valid, .out_last, .out_fire, .pp_idle, .out
    );
    tinyllm_embedding embedding (
        .clk, .rst_n, .clear, .mem, .req(emb_req), .total,
        .sum_done(sum_committed && emb_busy), .busy(emb_busy)
    );
    tinyllm_square_sum totals (
        .clk, .rst_n, .clear, .square, .total, .sum_done(sum_committed),
        .read_valid(sum_read), .read_row(sum_row), .read_bank(sum_bank), .read_sum(sum_data)
    );
    tinyllm_rmsnorm #(.A_LAT(A_LAT), .WORD_LAT(COEF_LAT + COEF_RD_LAT - tinyllm_pkg::COEF_RD_LAT - 1)) rmsnorm (
        .clk, .rst_n, .clear, .ports_available(ports_free), .norm_valid, .norm_ready, .norm_done,
        .busy(norm_busy), .norm, .mem, .req(norm_req),
        .word_valid, .word_segment, .word_col, .word_layer, .word_q,
        .sum_read, .sum_row, .sum_bank, .sum_data
    );
    tinyllm_rope rope (
        .clk, .rst_n, .clear, .sat_valid(branch_valid && (sat.tag.op == OP_Q || sat.tag.op == OP_K)),
        .sat, .scale_wr_valid, .scale_wr_index(copy_wr_index), .scale_wr_data(copy_wr_data),
        .mem, .req(rope_req), .result_valid(rope_valid), .result(rope_result)
    );
    tinyllm_residual #(.B_LAT(B_LAT)) residual (
        .clk, .rst_n, .clear, .sat_valid(branch_valid && (sat.tag.op == OP_O || sat.tag.op == OP_DOWN)),
        .sat_last, .sat, .scale_wr_valid, .scale_wr_index(copy_wr_index), .scale_wr_data(copy_wr_data),
        .mem, .req(res_req), .result_valid(res_valid), .result(res_result), .square
    );
    tinyllm_ffn #(.B_LAT(B_LAT)) ffn (
        .clk, .rst_n, .clear, .sat_valid(branch_valid && (sat.tag.op == OP_GATE || sat.tag.op == OP_UP)),
        .sat, .prod_valid, .prod, .mem, .req(ffn_req), .result_valid(ffn_valid), .result(ffn_result)
    );
    tinyllm_attention #(.QK_LAT(QK_LAT), .EG_FIFO_DEPTH(EG_FIFO_DEPTH)) attention (
        .clk, .rst_n, .clear, .previous(mem.start_prev), .lut_wr_valid, .lut_wr_index(copy_wr_index),
        .lut_wr_data(copy_wr_data), .qk_reserve, .score_ready, .qk_valid(branch_valid && sat.tag.op == OP_QK),
        .sat, .qk_done, .exp_valid, .exp_ready, .exp_data, .pv_norm, .pv_free
    );
    tinyllm_argmax #(.ARG_LAT(ARG_LAT)) argmax (
        .clk, .rst_n, .clear, .logits_enabled(mem.start_logits), .vocab(mem.model.vocab),
        .round_index(drn.tag.index), .reserve(arg_reserve), .slot_ready(arg_ready),
        .log_free(mem.log_free), .log_free_slot(mem.log_free_slot),
        .sat_valid(branch_valid && sat.tag.op == OP_HEAD), .sat, .item_done(arg_item_done), .req(arg_req)
    );

    always_comb begin
        scheduler = '0;
        scheduler.run_layer = run_layer;
        scheduler.run_op = run_op;
        scheduler.layer_end = layer_end;
        scheduler.attn_end = attn_end;
        scheduler.emb_ready = emb_req.emb_ready;
        scheduler.emb_done = emb_req.emb_done;
        scheduler.record_rd_valid = emb_req.record_rd_valid;
        scheduler.record_rd_slot = emb_req.record_rd_slot;
        scheduler.record_rd_index = emb_req.record_rd_index;
        scheduler.act_a_valid = norm_req.act_a_valid;
        scheduler.act_a_region = norm_req.act_a_region;
        scheduler.act_a_first = norm_req.act_a_first;
        scheduler.act_a_mask = norm_req.act_a_mask;
        scheduler.act_a_k = norm_req.act_a_k;
        scheduler.r192_rd_valid = norm_req.r192_rd_valid;
        scheduler.r192_rd_addr = norm_req.r192_rd_addr;
        scheduler.gamma_rd_valid = norm_req.gamma_rd_valid;
        scheduler.gamma_rd_addr = norm_req.gamma_rd_addr;
        scheduler.act_b_valid = res_req.act_b_valid || ffn_req.act_b_valid;
        scheduler.act_b_region = ffn_req.act_b_valid ? ffn_req.act_b_region : res_req.act_b_region;
        scheduler.act_b_mask = ffn_req.act_b_valid ? ffn_req.act_b_mask : res_req.act_b_mask;
        scheduler.act_b_t = ffn_req.act_b_valid ? ffn_req.act_b_t : res_req.act_b_t;
        scheduler.act_b_k = ffn_req.act_b_valid ? ffn_req.act_b_k : res_req.act_b_k;
        scheduler.silu_rd_layer = ffn_req.silu_rd_layer;
        scheduler.silu_rd_half = ffn_req.silu_rd_half;
        scheduler.silu_rd_en = ffn_req.silu_rd_en;
        scheduler.silu_rd_addr = ffn_req.silu_rd_addr;
        scheduler.omega_rd_valid = rope_req.omega_rd_valid;
        scheduler.omega_rd_addr = rope_req.omega_rd_addr;
        scheduler.tau_rd_en = rope_req.tau_rd_en;
        scheduler.tau_rd_addr = rope_req.tau_rd_addr;
        scheduler.correction_rd_valid = rope_req.correction_rd_valid;
        scheduler.correction_rd_addr = rope_req.correction_rd_addr;
        scheduler.logits_valid = arg_req.logits_valid;
        scheduler.logits_slot = arg_req.logits_slot;
        scheduler.logits_col = arg_req.logits_col;
        scheduler.logits_data = arg_req.logits_data;
        scheduler.arg_done = arg_req.arg_done;
        scheduler.best_id = arg_req.best_id;
        if (emb_busy) begin
            scheduler.write_valid = emb_req.write_valid;
            scheduler.write_region = emb_req.write_region;
            scheduler.write_mask = emb_req.write_mask;
            scheduler.write_t = emb_req.write_t;
            scheduler.write_k = emb_req.write_k;
            scheduler.write_data = emb_req.write_data;
        end else begin
            scheduler.write_valid = norm_req.write_valid;
            scheduler.write_region = norm_req.write_region;
            scheduler.write_mask = norm_req.write_mask;
            scheduler.write_t = norm_req.write_t;
            scheduler.write_k = norm_req.write_k;
            scheduler.write_data = norm_req.write_data;
        end
    end
endmodule
