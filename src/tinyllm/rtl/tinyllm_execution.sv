// All compute consumers and destinations at the micro-operation boundary.
module tinyllm_execution #(
    parameter int A_LAT = tinyllm_pkg::A_LAT, B_LAT = tinyllm_pkg::B_LAT,
    parameter int W_LAT = tinyllm_pkg::W_LAT, KV_LAT = tinyllm_pkg::KV_LAT,
    parameter int COEF_RD_LAT = 1, COEF_LAT = COEF_RD_LAT + 1,
    parameter int A_TREE_LAT = tinyllm_pkg::A_TREE_LAT,
    parameter int DRN_FIFO_DEPTH = tinyllm_pkg::DRN_FIFO_DEPTH,
    parameter int PP_OUT_DEPTH = 32, EG_FIFO_DEPTH = 32,
    parameter int QK_LAT = 1, ARG_LAT = 1, EMB_LAT = 4, SUM_LAT = 1
) (
    input logic clk, rst_n,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    input logic [4:0] run_layer,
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
    input logic [4:0] copy_layer,
    output logic norm_done, q_done, kv_done, ctx_done, product_done,
    output logic res_write_done, sum_done
);
    import tinyllm_pkg::*;
    localparam int ROPE_LAT = 26, RES_LAT = B_LAT + 4, FFN_LAT = B_LAT + 8;
    compute_req_t scheduler, emb_req, norm_req, rope_req, res_req, ffn_req, arg_req;
    pv_norm_t pv_norm;
    drain_t drn;
    pp_item_t sat, out, rope_result, res_result, ffn_result, branch_result;
    square_t emb_square, res_square, square;
    logic clear, norm_busy, emb_busy, copy_busy;
    logic [24:0][31:0] scale_data;
    logic scale_ok, lut_wr_valid;
    logic [8:0] lut_wr_index, sum_token;
    logic [31:0] lut_wr_data;
    logic [39:0] sum_data;
    logic sum_read, sum_committed;
    logic array_ready, array_enabled, pp_idle, drn_valid;
    logic branch_ready, branch_take, branch_valid, branch_result_valid;
    logic rope_valid, res_valid, ffn_valid, out_valid, out_fire, write_out;
    logic score_ready, qk_reserve, qk_done, arg_ready, arg_reserve, arg_item_done;
    logic exp_valid, exp_ready, pv_free;
    logic [8:0][7:0] exp_data;
    logic [2:0][18:0] prod;

    assign clear = mem.kill || mem.start_valid;
    assign array_enabled = !norm_busy && !emb_busy && !(norm_valid && norm_ready);
    assign mm_ready = array_ready && array_enabled;
    assign kv_done = mem.kv_done && !clear;
    assign write_out = out_valid && (out.tag.op == OP_O || out.tag.op == OP_DOWN ||
                                      out.tag.op == OP_GATE || out.tag.op == OP_UP);
    assign q_done = out_fire && out.tag.op == OP_Q &&
        linear_last(out.tag,out.col,mem.start_count,8'(mem.model.heads));
    assign ctx_done = out_fire && out.tag.op == OP_PV && out.col == 63 &&
                      10'(out.tag.token) + 10'd1 == mem.start_count;
    assign product_done = out_fire && out.tag.op == OP_UP &&
        linear_last(out.tag,out.col,mem.start_count,8'(mem.model.ffn[10:6]));
    assign res_write_done = out_fire && (out.tag.op == OP_O || out.tag.op == OP_DOWN) &&
        linear_last(out.tag,out.col,mem.start_count,8'(mem.model.hidden[9:6]));
    assign sum_done = sum_committed && !emb_busy;
    assign square = emb_busy ? emb_square : res_square;

    always_ff @(posedge clk) begin
        if (!rst_n || clear) copy_busy <= 0;
        else if (copy_valid && copy_ready) copy_busy <= 1;
        else if (scale_ok) copy_busy <= 0;
    end
    always_comb begin
        branch_ready = !norm_busy && !emb_busy;
        if (drn.col == 0)
            case (drn.tag.op)
                OP_QK: if (drn.tag.index == 0) branch_ready &= score_ready;
                OP_UP: if (drn.tag.split || drn.tag.token == 0) branch_ready &= pp_idle;
                OP_HEAD: branch_ready &= arg_ready;
                default: ;
            endcase
    end
    assign qk_reserve = branch_take && drn.tag.op == OP_QK && drn.tag.index == 0 && drn.col == 0;
    assign arg_reserve = branch_take && drn.tag.op == OP_HEAD && drn.col == 0;
    assign branch_result_valid = rope_valid || res_valid || ffn_valid;
    assign branch_result = rope_valid ? rope_result : res_valid ? res_result : ffn_result;

    tinyllm_compute_datapath #(.A_LAT(A_LAT), .W_LAT(W_LAT), .KV_LAT(KV_LAT),
        .COEF_RD_LAT(COEF_RD_LAT), .COEF_LAT(COEF_LAT), .A_TREE_LAT(A_TREE_LAT),
        .DRN_FIFO_DEPTH(DRN_FIFO_DEPTH), .PP_OUT_DEPTH(PP_OUT_DEPTH), .ROPE_LAT(ROPE_LAT),
        .RES_LAT(RES_LAT), .FFN_LAT(FFN_LAT), .QK_LAT(QK_LAT), .ARG_LAT(ARG_LAT)) datapath (
        .clk, .rst_n, .mem, .req, .scheduler, .mm_valid(mm_valid && array_enabled),
        .mm_ready(array_ready), .mm, .copy_valid,
        .copy_allowed(!norm_busy && !(norm_valid && norm_ready)), .copy_layer, .copy_ready,
        .scale_ok, .scale_layer(), .scale_data, .lut_wr_valid(lut_wr_valid), .lut_wr_index, .lut_wr_data,
        .exp_valid, .exp_data, .exp_ready, .pv_norm, .pv_free, .drn_valid, .drn_ready(), .drn,
        .branch_ready, .branch_take, .branch_valid, .branch_result_valid,
        .branch_done(qk_done || arg_item_done), .branch_result, .sat_valid(), .sat, .prod_valid(),
        .prod, .result_valid(), .result(), .out_valid, .out_fire, .pp_idle,
        .other_ready(write_out && mem.write_ready), .out
    );
    tinyllm_embedding #(.EMB_LAT(EMB_LAT)) embedding (
        .clk, .rst_n, .clear, .mem, .req(emb_req), .square(emb_square),
        .sum_done(sum_committed && emb_busy), .busy(emb_busy)
    );
    tinyllm_square_sum #(.SUM_LAT(SUM_LAT)) totals (
        .clk, .rst_n, .clear, .square, .sum_done(sum_committed), .read_valid(sum_read),
        .read_token(sum_token), .read_sum(sum_data)
    );
    tinyllm_rmsnorm #(.A_LAT(A_LAT), .COEF_RD_LAT(COEF_RD_LAT)) rmsnorm (
        .clk, .rst_n, .clear, .ports_available(array_ready && pp_idle && !drn_valid &&
            !emb_busy && !copy_busy), .norm_valid, .norm_ready, .norm_done, .busy(norm_busy),
        .norm, .mem, .req(norm_req), .sum_read, .sum_token, .sum_data
    );
    tinyllm_rope rope (
        .clk, .rst_n, .clear, .sat_valid(branch_valid && (sat.tag.op == OP_Q || sat.tag.op == OP_K)),
        .sat, .scale_data, .mem, .req(rope_req), .result_valid(rope_valid), .result(rope_result)
    );
    tinyllm_residual #(.B_LAT(B_LAT)) residual (
        .clk, .rst_n, .clear, .sat_valid(branch_valid && (sat.tag.op == OP_O || sat.tag.op == OP_DOWN)),
        .sat, .scale_data, .mem, .req(res_req), .result_valid(res_valid), .result(res_result),
        .square(res_square)
    );
    tinyllm_ffn #(.B_LAT(B_LAT)) ffn (
        .clk, .rst_n, .clear, .sat_valid(branch_valid && (sat.tag.op == OP_GATE || sat.tag.op == OP_UP)),
        .sat, .prod, .mem, .req(ffn_req), .result_valid(ffn_valid), .result(ffn_result)
    );
    tinyllm_attention #(.QK_LAT(QK_LAT), .EG_FIFO_DEPTH(EG_FIFO_DEPTH)) attention (
        .clk, .rst_n, .clear, .previous(mem.start_prev), .lut_wr_valid(lut_wr_valid), .lut_wr_index,
        .lut_wr_data, .qk_reserve, .score_ready, .qk_valid(branch_valid && sat.tag.op == OP_QK),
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
        scheduler.coef_rd_layer = norm_req.coef_rd_layer;
        scheduler.coef_rd_en = norm_req.coef_rd_en;
        scheduler.coef_rd_addr = norm_req.coef_rd_addr;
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
        if (write_out) begin
            scheduler.write_valid = 1;
            scheduler.write_region = out.tag.op == OP_GATE || out.tag.op == OP_UP ? 3'd4 : 3'd0;
            scheduler.write_mask = out.mask;
            for (int m = 0; m < 9; ++m) begin
                scheduler.write_t[m] = linear_token(out.tag,m);
                scheduler.write_k[m] = linear_channel(out.tag,out.col,m);
            end
            scheduler.write_data = out.data;
        end else if (emb_busy) begin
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
