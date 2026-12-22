// Compute path at the internal scheduling boundary of tinyllm_transport.
module tinyllm_compute_datapath #(
    parameter int A_TREE_LAT = tinyllm_pkg::A_TREE_LAT,
    parameter int DRN_FIFO_DEPTH = tinyllm_pkg::DRN_FIFO_DEPTH,
    parameter int A_LAT = tinyllm_pkg::A_LAT, W_LAT = tinyllm_pkg::W_LAT, KV_LAT = tinyllm_pkg::KV_LAT,
    parameter int COEF_RD_LAT = tinyllm_pkg::COEF_RD_LAT,
    parameter int PP_OUT_DEPTH = 32
) (
    input logic clk, rst_n, clear,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    input tinyllm_pkg::compute_req_t scheduler,
    input logic mm_valid,
    output logic mm_ready,
    input tinyllm_pkg::mm_desc_t mm,
    input logic copy_valid, copy_allowed,
    input logic [tinyllm_pkg::LAYER_W-1:0] copy_layer,
    output logic copy_ready,
    output logic scale_ok,
    output logic scale_wr_valid, lut_wr_valid,
    output logic [tinyllm_pkg::COPY_W-1:0] copy_wr_index,
    output logic [31:0] copy_wr_data,
    input logic word_valid,
    input logic [tinyllm_pkg::LAYER_W-1:0] word_layer,
    input logic [tinyllm_pkg::SEG_W-1:0] word_segment,
    input logic [tinyllm_pkg::COL_W-1:0] word_col,
    output logic [31:0] word_q,
    input logic exp_valid,
    input logic [tinyllm_pkg::ARR_ROWS-1:0][7:0] exp_data,
    output logic exp_ready,
    input tinyllm_pkg::pv_norm_t pv_norm,
    output logic pv_free,
    output logic drn_valid, drn_ready,
    output tinyllm_pkg::drain_t drn,
    input logic branch_ready,
    output logic branch_take, branch_valid,
    input logic branch_result_valid, branch_done,
    input logic [tinyllm_pkg::ARR_ROWS-1:0][15:0] branch_result,
    output logic sat_valid, sat_last,
    output tinyllm_pkg::pp_item_t sat,
    output logic prod_valid,
    output logic [tinyllm_pkg::ARR_GROUPS-1:0][18:0] prod,
    output logic result_valid,
    output logic out_valid, out_last,
    output logic out_fire, pp_idle,
    output tinyllm_pkg::pp_item_t out
);
    import tinyllm_pkg::*;
    compute_rsp_t array_mem;
    compute_req_t array_req, pp_req;

    always_comb begin
        array_mem = mem;
        array_mem.act_a_ready = mem.act_a_ready && !scheduler.act_a_valid;
    end

    tinyllm_matmul #(.A_LAT(A_LAT), .W_LAT(W_LAT), .KV_LAT(KV_LAT),
                    .A_TREE_LAT(A_TREE_LAT), .DRN_FIFO_DEPTH(DRN_FIFO_DEPTH)) matmul (
        .clk, .rst_n, .kill(mem.kill), .mm_valid, .mm_ready, .mm,
        .mem(array_mem), .req(array_req), .exp_valid, .exp_data, .exp_ready,
        .drn_valid, .drn_ready, .drn
    );
    tinyllm_postprocess #(.COEF_RD_LAT(COEF_RD_LAT), .PP_OUT_DEPTH(PP_OUT_DEPTH)) postprocess (
        .clk, .rst_n, .clear, .copy_valid, .copy_allowed, .copy_layer, .copy_ready,
        .scale_ok, .scale_layer(), .scale_wr_valid, .lut_wr_valid, .copy_wr_index, .copy_wr_data,
        .word_valid, .word_layer, .word_segment, .word_col, .word_q,
        .mem, .req(pp_req), .pv_norm, .pv_free, .drn_valid, .drn_ready, .drn,
        .branch_ready, .branch_take, .branch_valid, .sat_valid, .sat_last, .sat, .prod_valid, .prod,
        .branch_result_valid, .branch_done, .branch_result, .result_valid,
        .out_valid, .out_last, .out_fire, .idle(pp_idle), .out
    );

    always_comb begin
        req = scheduler;
        req.mm_valid = array_req.mm_valid;
        req.mm_ready = array_req.mm_ready;
        req.mm_layer = array_req.mm_layer;
        req.mm_op = array_req.mm_op;
        req.array_event = array_req.array_event;
        req.drn_valid = array_req.drn_valid;
        req.drn_ready = array_req.drn_ready;
        req.w_take = array_req.w_take;
        req.w_repeat = array_req.w_repeat;
        req.w_last_use = array_req.w_last_use;
        req.w_k_len = array_req.w_k_len;
        if (!scheduler.act_a_valid) begin
            req.act_a_valid = array_req.act_a_valid;
            req.act_a_region = array_req.act_a_region;
            req.act_a_first = array_req.act_a_first;
            req.act_a_k = array_req.act_a_k;
            req.act_a_mask = array_req.act_a_mask;
        end
        if (array_req.kv_rd_valid) begin
            req.kv_rd_valid = 1;
            req.kv_rd_addr = array_req.kv_rd_addr;
        end
        req.coef_rd_layer = pp_req.coef_rd_layer;
        req.coef_rd_en = pp_req.coef_rd_en;
        req.coef_rd_addr = pp_req.coef_rd_addr;
        req.lm_rd_valid = pp_req.lm_rd_valid;
        req.lm_rd_addr = pp_req.lm_rd_addr;
        req.lm_free = pp_req.lm_free;
        req.half_free = pp_req.half_free;
        req.half_free_layer = pp_req.half_free_layer;
        if (pp_req.write_valid) begin
            req.write_valid = 1;
            req.write_region = pp_req.write_region;
            req.write_mask = pp_req.write_mask;
            req.write_t = pp_req.write_t;
            req.write_k = pp_req.write_k;
            req.write_data = pp_req.write_data;
        end
        if (pp_req.collect_valid) begin
            req.collect_valid = 1;
            req.collect_tag = pp_req.collect_tag;
            req.collect_mask = pp_req.collect_mask;
            req.collect_dim = pp_req.collect_dim;
            req.collect_data = pp_req.collect_data;
        end
    end
endmodule
