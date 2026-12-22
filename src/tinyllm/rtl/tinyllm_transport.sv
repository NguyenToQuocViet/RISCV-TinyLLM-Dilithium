module tinyllm_transport #(
    parameter int MEM_DW = tinyllm_pkg::MEM_DW,
    parameter int MEM_AW = tinyllm_pkg::MEM_AW,
    parameter int RD_OUTSTANDING = tinyllm_pkg::RD_OUTSTANDING,
    parameter int WR_OUTSTANDING = tinyllm_pkg::WR_OUTSTANDING,
    parameter int DMA_STAGE_WORDS = tinyllm_pkg::DMA_STAGE_WORDS,
    localparam int MEM_LEN_W = $clog2(32768 / MEM_DW),
    localparam int COUNT_W = tinyllm_pkg::COUNT_W, ID_W = tinyllm_pkg::ID_W,
    localparam int LAYER_W = tinyllm_pkg::LAYER_W, PERF_W = tinyllm_pkg::PERF_W
) (
    input  logic cmd_valid,
    output logic cmd_ready,
    input  logic cmd_load_desc,
    input  logic [MEM_AW-1:0] cmd_model_addr,
    input  logic [COUNT_W-1:0] cmd_l_prev,
    input  logic [COUNT_W-1:0] cmd_t,
    input  logic cmd_logits_en,
    input  logic [MEM_AW-1:0] cmd_logits_addr,
    input  logic tok_in_valid,
    output logic tok_in_ready,
    input  logic [ID_W-1:0] tok_in_id,
    output logic tok_out_valid,
    input  logic tok_out_ready,
    output logic [ID_W-1:0] tok_out_id,
    output logic mem_rd_req_valid,
    input  logic mem_rd_req_ready,
    output logic [MEM_AW-1:0] mem_rd_req_addr,
    output logic [MEM_LEN_W-1:0] mem_rd_req_len,
    input  logic mem_rd_valid,
    output logic mem_rd_ready,
    input  logic [MEM_DW-1:0] mem_rd_data,
    input  logic mem_rd_last,
    input  logic [1:0] mem_rd_err,
    output logic mem_wr_req_valid,
    input  logic mem_wr_req_ready,
    output logic [MEM_AW-1:0] mem_wr_req_addr,
    output logic [MEM_LEN_W-1:0] mem_wr_req_len,
    output logic mem_wr_valid,
    input  logic mem_wr_ready,
    output logic [MEM_DW-1:0] mem_wr_data,
    output logic mem_wr_last,
    input  logic mem_wr_resp_valid,
    output logic mem_wr_resp_ready,
    input  logic [1:0] mem_wr_resp_err,
    output logic st_busy,
    output logic st_done,
    output logic st_err,
    output logic [2:0] st_err_code,
    output logic [LAYER_W-1:0] st_err_layer,
    output logic [3:0] st_err_op,
    output logic [MEM_AW-1:0] st_err_addr,
    output logic [COUNT_W-1:0] st_cache_len,
    input  logic err_clr,
    input  logic perf_req,
    input  logic [PERF_W-1:0] perf_index,
    output logic perf_valid,
    output logic [31:0] perf_data,
    output logic perf_overflow,
    input  logic clk,
    input  logic rst_n,
    input tinyllm_pkg::compute_req_t compute_req,
    output tinyllm_pkg::compute_rsp_t compute_rsp
);
    localparam int GROUPS = tinyllm_pkg::ARR_GROUPS;
    localparam int POS_W = $clog2(tinyllm_pkg::PREFETCH_BYTES / 64 / GROUPS);
    logic cmd_fire, start_load, halt, draining, desc_ok, desc_bad, desc_valid;
    logic [31:0] desc_data;
    logic [3:0][MEM_AW-1:0] root_addr;
    logic lookup_valid, page_valid;
    logic [LAYER_W+2:0] lookup_u;
    logic [MEM_AW-1:0] page_addr, rd_addr, wr_addr;
    logic global_done, dma_done, drain_done, rd_fault, wr_fault;
    logic id_valid, id_ready;
    logic [tinyllm_pkg::TOKEN_W-1:0] id_t;
    logic [ID_W-1:0] id_token;
    logic [3:0] cmd_state;
    logic record_valid, record_slot, record_free, record_free_slot;
    logic [tinyllm_pkg::RECORD_WORD_W-1:0] record_word;
    logic [511:0] record_data;
    logic param_valid, param_half;
    logic [1:0] param_kind;
    logic [tinyllm_pkg::DMA_OFFSET_W-3:0] param_index;
    logic [31:0] param_data;
    logic log_full, log_full_slot, log_slot;
    logic [1:0] log_occupied, log_word;
    logic [511:0] log_data;
    logic weight_valid;
    logic [1:0] weight_lane;
    logic [POS_W-1:0] weight_pos;
    logic [511:0] weight_data;
    logic [GROUPS-1:0] w_rd_en;
    logic [GROUPS-1:0][POS_W-1:0] w_rd_pos;
    logic rd_fire, wr_fire, rd_pending, w_full;

    assign start_load = cmd_state == 4'd1;

    tinyllm_model_table #(
        .MEM_AW(MEM_AW)
    ) model_table (
        .clk, .rst_n, .cmd_fire, .reload(compute_rsp.start_valid && start_load), .model_addr(cmd_model_addr),
        .desc_valid, .desc_data, .desc_ok, .desc_bad, .model(compute_rsp.model), .root_addr,
        .lookup_valid, .lookup_u, .page_valid,
        .page_addr
    );

    tinyllm_command #(
        .MEM_DW(MEM_DW),
        .MEM_AW(MEM_AW)
    ) command_control (
        .clk, .rst_n, .cmd_valid, .cmd_fire, .cmd_load_desc, .cmd_logits_en, .cmd_model_addr, .cmd_logits_addr,
        .cmd_l_prev, .cmd_t, .cmd_ready, .tok_in_valid, .tok_in_id, .tok_in_ready, .tok_out_ready,
        .tok_out_valid, .tok_out_id, .err_clr, .st_busy, .st_done, .st_err, .st_err_code, .st_err_layer,
        .st_err_op, .st_err_addr, .st_cache_len, .start_valid(compute_rsp.start_valid),
        .kill(compute_rsp.kill), .clear(compute_rsp.clear),
        .model_ok(compute_rsp.model_ok), .run_enable(compute_rsp.run_enable),
        .halt, .draining, .model_vocab(compute_rsp.model.vocab), .start_prev(compute_rsp.start_prev), .start_count(compute_rsp.start_count),
        .start_logits(compute_rsp.start_logits), .cmd_state, .desc_ok, .desc_bad, .global_done, .dma_done,
        .drain_done, .rd_fault, .wr_fault, .rd_addr, .wr_addr, .id_valid, .id_ready, .id_t, .id_token,
        .emb_valid(compute_rsp.emb_valid), .emb_ready(compute_req.emb_ready),
        .emb_done(compute_req.emb_done),
        .head_accept(compute_req.mm_valid && compute_req.mm_ready && compute_req.mm_op == tinyllm_pkg::OP_HEAD),
        .arg_done(compute_req.arg_done), .best_id(compute_req.best_id), .run_op(compute_req.run_op),
        .run_layer(compute_req.run_layer)
    );

    tinyllm_dma #(
        .MEM_DW(MEM_DW),
        .MEM_AW(MEM_AW),
        .RD_OUTSTANDING(RD_OUTSTANDING),
        .WR_OUTSTANDING(WR_OUTSTANDING),
        .DMA_STAGE_WORDS(DMA_STAGE_WORDS)
    ) dma (
        .clk, .rst_n, .kill(compute_rsp.kill), .halt, .draining, .cmd_fire, .start_valid(compute_rsp.start_valid),
        .start_load, .start_logits(compute_rsp.start_logits), .run_enable(compute_rsp.run_enable),
        .start_count(compute_rsp.start_count), .start_model_addr(cmd_model_addr), .start_logits_addr(cmd_logits_addr),
        .model(compute_rsp.model), .desc_ok, .root_addr, .desc_valid, .desc_data, .lookup_valid, .lookup_u, .page_valid, .page_addr,
        .id_valid, .id_ready, .id_t, .id_token, .record_valid, .record_slot, .record_word, .record_data,
        .record_free, .record_free_slot, .param_valid, .param_half, .param_kind, .param_index, .param_data,
        .half_ok(compute_rsp.half_ok), .half_layer(compute_rsp.half_layer),
        .half_free(compute_req.half_free), .half_free_layer(compute_req.half_free_layer),
        .lm_written(compute_rsp.lm_written), .lm_free(compute_req.lm_free), .log_full, .log_full_slot,
        .log_occupied, .log_slot, .log_word, .log_data, .log_free(compute_rsp.log_free),
        .log_free_slot(compute_rsp.log_free_slot), .weight_valid, .weight_lane, .weight_pos, .weight_data,
        .w_split(compute_rsp.w_split), .w_present(compute_rsp.w_present), .w_take(compute_req.w_take),
        .w_repeat(compute_req.w_repeat), .w_last_use(compute_req.w_last_use), .w_k_len(compute_req.w_k_len),
        .w_rd_en, .w_rd_pos, .global_done, .dma_done, .drain_done, .rd_fault, .wr_fault, .rd_addr, .wr_addr,
        .rd_fire, .wr_fire, .rd_pending, .w_full, .mem_rd_req_valid, .mem_rd_req_ready, .mem_rd_req_addr,
        .mem_rd_req_len, .mem_rd_valid, .mem_rd_last, .mem_rd_data, .mem_rd_err, .mem_rd_ready,
        .mem_wr_req_valid, .mem_wr_req_ready, .mem_wr_req_addr, .mem_wr_req_len, .mem_wr_valid,
        .mem_wr_ready, .mem_wr_data, .mem_wr_last, .mem_wr_resp_valid, .mem_wr_resp_ready, .mem_wr_resp_err
    );

    tinyllm_weight_buffer weight_buffer (
        .clk, .rst_n, .kill(compute_rsp.kill), .weight_valid, .weight_lane, .weight_pos, .weight_data,
        .w_split(compute_rsp.w_split), .w_rd_en, .w_rd_pos, .w_g_valid(compute_rsp.w_g_valid),
        .w_g_data(compute_rsp.w_g_data)
    );

    tinyllm_token_buffers token_buffers (
        .clk, .rst_n, .kill(compute_rsp.kill), .record_valid, .record_slot, .record_word, .record_data,
        .record_rd_valid(compute_req.record_rd_valid), .record_rd_slot(compute_req.record_rd_slot),
        .record_rd_index(compute_req.record_rd_index), .record_ready(compute_rsp.record_ready),
        .record_q_valid(compute_rsp.record_q_valid), .record_q_data(compute_rsp.record_q_data),
        .record_q_scale(compute_rsp.record_q_scale), .record_free, .record_free_slot,
        .logits_enabled(compute_rsp.start_logits && compute_rsp.run_enable), .logits_valid(compute_req.logits_valid),
        .logits_slot(compute_req.logits_slot), .logits_col(compute_req.logits_col),
        .logits_data(compute_req.logits_data), .logits_ready(compute_rsp.logits_ready), .log_occupied,
        .log_full, .log_full_slot, .log_slot, .log_word, .log_data
    );

    tinyllm_coefficients coefficients (
        .clk, .rst_n, .kill(compute_rsp.kill), .param_valid, .param_half, .param_kind, .param_index,
        .param_data, .half_ok(compute_rsp.half_ok), .half_layer(compute_rsp.half_layer),
        .coef_rd_layer(compute_req.coef_rd_layer), .coef_rd_en(compute_req.coef_rd_en),
        .coef_rd_addr(compute_req.coef_rd_addr), .coef_q_en(compute_rsp.coef_q_en),
        .coef_q_data(compute_rsp.coef_q_data), .lm_rd_valid(compute_req.lm_rd_valid),
        .lm_rd_addr(compute_req.lm_rd_addr), .lm_q_valid(compute_rsp.lm_q_valid),
        .lm_q_data(compute_rsp.lm_q_data), .silu_rd_layer(compute_req.silu_rd_layer),
        .silu_rd_half(compute_req.silu_rd_half), .silu_rd_en(compute_req.silu_rd_en),
        .silu_rd_addr(compute_req.silu_rd_addr), .silu_q_en(compute_rsp.silu_q_en),
        .silu_q_data(compute_rsp.silu_q_data)
    );

    tinyllm_global_tables global_tables (
        .clk, .rst_n, .kill(compute_rsp.kill), .model_ok(compute_rsp.model_ok),
        .param_valid(param_valid && param_kind == 0), .param_index, .param_data,
        .omega_rd_valid(compute_req.omega_rd_valid), .omega_rd_addr(compute_req.omega_rd_addr),
        .omega_q_valid(compute_rsp.omega_q_valid), .omega_q_data(compute_rsp.omega_q_data),
        .tau_rd_en(compute_req.tau_rd_en), .tau_rd_addr(compute_req.tau_rd_addr),
        .tau_q_en(compute_rsp.tau_q_en), .tau_q_data(compute_rsp.tau_q_data),
        .correction_rd_valid(compute_req.correction_rd_valid),
        .correction_rd_addr(compute_req.correction_rd_addr),
        .correction_q_valid(compute_rsp.correction_q_valid),
        .correction_q_data(compute_rsp.correction_q_data), .r192_rd_valid(compute_req.r192_rd_valid),
        .r192_rd_addr(compute_req.r192_rd_addr), .r192_q_valid(compute_rsp.r192_q_valid),
        .r192_q_data(compute_rsp.r192_q_data), .gamma_rd_valid(compute_req.gamma_rd_valid),
        .gamma_rd_addr(compute_req.gamma_rd_addr), .gamma_q_valid(compute_rsp.gamma_q_valid),
        .gamma_q_data(compute_rsp.gamma_q_data), .final_scale(compute_rsp.final_scale),
        .epsilon(compute_rsp.epsilon)
    );

    tinyllm_activation activation (
        .clk, .rst_n, .kill(compute_rsp.kill), .act_a_valid(compute_req.act_a_valid),
        .act_a_ready(compute_rsp.act_a_ready), .act_a_region(compute_req.act_a_region),
        .act_a_first(compute_req.act_a_first), .act_a_mask(compute_req.act_a_mask),
        .act_a_k(compute_req.act_a_k), .act_q_valid(compute_rsp.act_q_valid),
        .act_q_data(compute_rsp.act_q_data), .act_b_valid(compute_req.act_b_valid),
        .act_b_region(compute_req.act_b_region), .act_b_mask(compute_req.act_b_mask),
        .act_b_t(compute_req.act_b_t), .act_b_k(compute_req.act_b_k), .old_valid(compute_rsp.old_valid),
        .old_data(compute_rsp.old_data), .write_valid(compute_req.write_valid),
        .write_ready(compute_rsp.write_ready), .write_region(compute_req.write_region),
        .write_mask(compute_req.write_mask), .write_t(compute_req.write_t), .write_k(compute_req.write_k),
        .write_data(compute_req.write_data)
    );

    tinyllm_kv kv (
        .clk, .rst_n, .kill(compute_rsp.kill), .start_prev(compute_rsp.start_prev),
        .start_count(compute_rsp.start_count), .collect_valid(compute_req.collect_valid),
        .collect_ready(compute_rsp.collect_ready), .collect_tag(compute_req.collect_tag),
        .collect_mask(compute_req.collect_mask), .collect_dim(compute_req.collect_dim),
        .collect_data(compute_req.collect_data), .kv_done(compute_rsp.kv_done),
        .kv_rd_valid(compute_req.kv_rd_valid), .kv_rd_addr(compute_req.kv_rd_addr),
        .kv_q_valid(compute_rsp.kv_q_valid), .kv_q_data(compute_rsp.kv_q_data)
    );

    tinyllm_perf #(
        .MEM_DW(MEM_DW)
    ) perf (
        .clk, .rst_n, .cmd_fire, .st_busy, .kill(compute_rsp.kill), .cmd_state,
        .mm_valid(compute_req.mm_valid), .mm_ready(compute_req.mm_ready), .mm_layer(compute_req.mm_layer),
        .mm_op(compute_req.mm_op), .layer_end(compute_req.layer_end), .attn_end(compute_req.attn_end),
        .array_event(compute_req.array_event), .drn_valid(compute_req.drn_valid),
        .drn_ready(compute_req.drn_ready), .rd_fire, .wr_fire, .rd_pending, .w_full, .tok_out_valid,
        .tok_out_ready, .perf_req, .perf_index, .perf_valid, .perf_data, .perf_overflow
    );
endmodule
