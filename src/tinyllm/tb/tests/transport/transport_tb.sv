module transport_tb #(
    parameter int MEM_DW = tinyllm_pkg::MEM_DW,
    parameter int MEM_AW = tinyllm_pkg::MEM_AW,
    parameter int RD_OUTSTANDING = tinyllm_pkg::RD_OUTSTANDING,
    parameter int WR_OUTSTANDING = tinyllm_pkg::WR_OUTSTANDING,
    parameter int DMA_STAGE_WORDS = tinyllm_pkg::DMA_STAGE_WORDS,
    parameter bit LOCAL_MEMORY = 1,
    localparam int MEM_LEN_W = $clog2(32768 / MEM_DW)
) (
    input  logic cmd_valid,
    output logic cmd_ready,
    input  logic cmd_load_desc,
    input  logic [MEM_AW-1:0] cmd_model_addr,
    input  logic [9:0] cmd_l_prev,
    input  logic [9:0] cmd_t,
    input  logic cmd_logits_en,
    input  logic [MEM_AW-1:0] cmd_logits_addr,
    input  logic tok_in_valid,
    output logic tok_in_ready,
    input  logic [15:0] tok_in_id,
    output logic tok_out_valid,
    input  logic tok_out_ready,
    output logic [15:0] tok_out_id,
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
    output logic [4:0] st_err_layer,
    output logic [3:0] st_err_op,
    output logic [MEM_AW-1:0] st_err_addr,
    output logic [9:0] st_cache_len,
    input  logic err_clr,
    input  logic perf_req,
    input  logic [8:0] perf_index,
    output logic perf_valid,
    output logic [31:0] perf_data,
    output logic perf_overflow,
    input  logic clk,
    input  logic rst_n,
    input logic drive_emb_ready,
    input logic drive_emb_done,
    input logic drive_arg_done,
    input logic [15:0] drive_best_id,
    input logic [4:0] drive_run_layer,
    input logic [3:0] drive_run_op,
    input logic drive_mm_valid,
    input logic drive_mm_ready,
    input logic [4:0] drive_mm_layer,
    input logic [3:0] drive_mm_op,
    input logic drive_layer_end,
    input logic drive_attn_end,
    input logic [2:0] drive_array_event,
    input logic drive_drn_valid,
    input logic drive_drn_ready,
    input logic drive_half_free,
    input logic [4:0] drive_half_free_layer,
    input logic drive_lm_free,
    input logic drive_w_take,
    input logic drive_w_repeat,
    input logic drive_w_last_use,
    input logic [10:0] drive_w_k_len,
    input logic drive_record_rd_valid,
    input logic drive_record_rd_slot,
    input logic [9:0] drive_record_rd_index,
    input logic drive_logits_valid,
    input logic drive_logits_slot,
    input logic [5:0] drive_logits_col,
    input logic [2:0][7:0] drive_logits_data,
    input logic [4:0] drive_coef_rd_layer,
    input logic [8:0] drive_coef_rd_en,
    input logic [8:0][10:0] drive_coef_rd_addr,
    input logic drive_lm_rd_valid,
    input logic [9:0] drive_lm_rd_addr,
    input logic [4:0] drive_silu_rd_layer,
    input logic drive_silu_rd_half,
    input logic [1:0] drive_silu_rd_en,
    input logic [1:0][11:0] drive_silu_rd_addr,
    input logic drive_omega_rd_valid,
    input logic [4:0] drive_omega_rd_addr,
    input logic [1:0] drive_tau_rd_en,
    input logic [1:0][8:0] drive_tau_rd_addr,
    input logic drive_correction_rd_valid,
    input logic [13:0] drive_correction_rd_addr,
    input logic drive_r192_rd_valid,
    input logic [7:0] drive_r192_rd_addr,
    input logic drive_gamma_rd_valid,
    input logic [9:0] drive_gamma_rd_addr,
    input logic drive_act_a_valid,
    input logic drive_act_b_valid,
    input logic [2:0] drive_act_a_region,
    input logic [2:0] drive_act_b_region,
    input logic [8:0] drive_act_a_first,
    input logic [8:0] drive_act_a_mask,
    input logic [8:0] drive_act_b_mask,
    input logic [10:0] drive_act_a_k,
    input logic [8:0][8:0] drive_act_b_t,
    input logic [8:0][10:0] drive_act_b_k,
    input logic drive_write_valid,
    input logic [2:0] drive_write_region,
    input logic [8:0] drive_write_mask,
    input logic [8:0][8:0] drive_write_t,
    input logic [8:0][10:0] drive_write_k,
    input logic [8:0][15:0] drive_write_data,
    input logic drive_collect_valid,
    input logic [26:0] drive_collect_tag,
    input logic [8:0] drive_collect_mask,
    input logic [5:0] drive_collect_dim,
    input logic [8:0][7:0] drive_collect_data,
    input logic drive_kv_rd_valid,
    input logic [14:0] drive_kv_rd_addr,
    output logic observe_start_valid,
    output logic observe_kill,
    output logic observe_emb_valid,
    output logic observe_run_enable,
    output logic observe_model_ok,
    output logic observe_start_logits,
    output logic [9:0] observe_start_prev,
    output logic [9:0] observe_start_count,
    output logic [1:0] observe_half_ok,
    output logic [1:0][4:0] observe_half_layer,
    output logic [5:0] observe_lm_written,
    output logic observe_w_split,
    output logic [2:0] observe_w_present,
    output logic [2:0] observe_w_g_valid,
    output logic [2:0][511:0] observe_w_g_data,
    output logic [1:0] observe_record_ready,
    output logic observe_record_q_valid,
    output logic [7:0] observe_record_q_data,
    output logic [31:0] observe_record_q_scale,
    output logic observe_logits_ready,
    output logic observe_log_free,
    output logic observe_log_free_slot,
    output logic [8:0] observe_coef_q_en,
    output logic [8:0][31:0] observe_coef_q_data,
    output logic observe_lm_q_valid,
    output logic [2:0][31:0] observe_lm_q_data,
    output logic [1:0] observe_silu_q_en,
    output logic [1:0][11:0] observe_silu_q_data,
    output logic observe_omega_q_valid,
    output logic [25:0] observe_omega_q_data,
    output logic [1:0] observe_tau_q_en,
    output logic [1:0][16:0] observe_tau_q_data,
    output logic observe_correction_q_valid,
    output logic [1:0] observe_correction_q_data,
    output logic observe_r192_q_valid,
    output logic [1:0][13:0] observe_r192_q_data,
    output logic observe_gamma_q_valid,
    output logic [31:0] observe_gamma_q_data,
    output logic [31:0] observe_final_scale,
    output logic [23:0] observe_epsilon,
    output logic observe_act_a_ready,
    output logic observe_act_q_valid,
    output logic observe_old_valid,
    output logic observe_write_ready,
    output logic [8:0][15:0] observe_act_q_data,
    output logic [8:0][15:0] observe_old_data,
    output logic observe_collect_ready,
    output logic observe_kv_done,
    output logic observe_kv_q_valid,
    output logic [2:0][511:0] observe_kv_q_data,
    output logic [3:0] command_state,
    output logic [1:0] memory_fault,
    output logic descriptor_commit, global_commit, dma_complete, write_buffer_full,
    output logic lookup_valid, page_valid,
    output logic [7:0] lookup_u,
    output logic [MEM_AW-1:0] page_addr,
    output logic [2:0] kv_wr_valid,
    output logic [2:0][14:0] kv_wr_addr,
    output logic [2:0][63:0] kv_wr_mask,
    output logic [2:0][511:0] kv_wr_data,
    output logic [7:0] act_a_latency, act_b_latency, weight_latency, kv_latency
);
    unisim_globals glbl();
    tinyllm_pkg::compute_req_t compute_req;
    tinyllm_pkg::compute_rsp_t compute_rsp;

    assign compute_req.emb_ready = drive_emb_ready;
    assign compute_req.emb_done = drive_emb_done;
    assign compute_req.arg_done = drive_arg_done;
    assign compute_req.best_id = drive_best_id;
    assign compute_req.run_layer = drive_run_layer;
    assign compute_req.run_op = tinyllm_pkg::op_t'(drive_run_op);
    assign compute_req.mm_valid = drive_mm_valid;
    assign compute_req.mm_ready = drive_mm_ready;
    assign compute_req.mm_layer = drive_mm_layer;
    assign compute_req.mm_op = tinyllm_pkg::op_t'(drive_mm_op);
    assign compute_req.layer_end = drive_layer_end;
    assign compute_req.attn_end = drive_attn_end;
    assign compute_req.array_event = drive_array_event;
    assign compute_req.drn_valid = drive_drn_valid;
    assign compute_req.drn_ready = drive_drn_ready;
    assign compute_req.half_free = drive_half_free;
    assign compute_req.half_free_layer = drive_half_free_layer;
    assign compute_req.lm_free = drive_lm_free;
    assign compute_req.w_take = drive_w_take;
    assign compute_req.w_repeat = drive_w_repeat;
    assign compute_req.w_last_use = drive_w_last_use;
    assign compute_req.w_k_len = drive_w_k_len;
    assign compute_req.record_rd_valid = drive_record_rd_valid;
    assign compute_req.record_rd_slot = drive_record_rd_slot;
    assign compute_req.record_rd_index = drive_record_rd_index;
    assign compute_req.logits_valid = drive_logits_valid;
    assign compute_req.logits_slot = drive_logits_slot;
    assign compute_req.logits_col = drive_logits_col;
    assign compute_req.logits_data = drive_logits_data;
    assign compute_req.coef_rd_layer = drive_coef_rd_layer;
    assign compute_req.coef_rd_en = drive_coef_rd_en;
    assign compute_req.coef_rd_addr = drive_coef_rd_addr;
    assign compute_req.lm_rd_valid = drive_lm_rd_valid;
    assign compute_req.lm_rd_addr = drive_lm_rd_addr;
    assign compute_req.silu_rd_layer = drive_silu_rd_layer;
    assign compute_req.silu_rd_half = drive_silu_rd_half;
    assign compute_req.silu_rd_en = drive_silu_rd_en;
    assign compute_req.silu_rd_addr = drive_silu_rd_addr;
    assign compute_req.omega_rd_valid = drive_omega_rd_valid;
    assign compute_req.omega_rd_addr = drive_omega_rd_addr;
    assign compute_req.tau_rd_en = drive_tau_rd_en;
    assign compute_req.tau_rd_addr = drive_tau_rd_addr;
    assign compute_req.correction_rd_valid = drive_correction_rd_valid;
    assign compute_req.correction_rd_addr = drive_correction_rd_addr;
    assign compute_req.r192_rd_valid = drive_r192_rd_valid;
    assign compute_req.r192_rd_addr = drive_r192_rd_addr;
    assign compute_req.gamma_rd_valid = drive_gamma_rd_valid;
    assign compute_req.gamma_rd_addr = drive_gamma_rd_addr;
    assign compute_req.act_a_valid = LOCAL_MEMORY ? drive_act_a_valid : '0;
    assign compute_req.act_b_valid = LOCAL_MEMORY ? drive_act_b_valid : '0;
    assign compute_req.act_a_region = LOCAL_MEMORY ? drive_act_a_region : '0;
    assign compute_req.act_b_region = LOCAL_MEMORY ? drive_act_b_region : '0;
    assign compute_req.act_a_first = LOCAL_MEMORY ? drive_act_a_first : '0;
    assign compute_req.act_a_mask = LOCAL_MEMORY ? drive_act_a_mask : '0;
    assign compute_req.act_b_mask = LOCAL_MEMORY ? drive_act_b_mask : '0;
    assign compute_req.act_a_k = LOCAL_MEMORY ? drive_act_a_k : '0;
    assign compute_req.act_b_t = LOCAL_MEMORY ? drive_act_b_t : '0;
    assign compute_req.act_b_k = LOCAL_MEMORY ? drive_act_b_k : '0;
    assign compute_req.write_valid = LOCAL_MEMORY ? drive_write_valid : '0;
    assign compute_req.write_region = LOCAL_MEMORY ? drive_write_region : '0;
    assign compute_req.write_mask = LOCAL_MEMORY ? drive_write_mask : '0;
    assign compute_req.write_t = LOCAL_MEMORY ? drive_write_t : '0;
    assign compute_req.write_k = LOCAL_MEMORY ? drive_write_k : '0;
    assign compute_req.write_data = LOCAL_MEMORY ? drive_write_data : '0;
    assign compute_req.collect_valid = LOCAL_MEMORY ? drive_collect_valid : '0;
    assign compute_req.collect_tag = LOCAL_MEMORY ? tinyllm_pkg::drain_tag_t'(drive_collect_tag) : '0;
    assign compute_req.collect_mask = LOCAL_MEMORY ? drive_collect_mask : '0;
    assign compute_req.collect_dim = LOCAL_MEMORY ? drive_collect_dim : '0;
    assign compute_req.collect_data = LOCAL_MEMORY ? drive_collect_data : '0;
    assign compute_req.kv_rd_valid = LOCAL_MEMORY ? drive_kv_rd_valid : '0;
    assign compute_req.kv_rd_addr = LOCAL_MEMORY ? drive_kv_rd_addr : '0;
    assign observe_start_valid = compute_rsp.start_valid;
    assign observe_kill = compute_rsp.kill;
    assign observe_emb_valid = compute_rsp.emb_valid;
    assign observe_run_enable = compute_rsp.run_enable;
    // DR-01-10/08-27. No model-dependent request is legal during validation.
    always_ff @(posedge clk) begin
        if (rst_n && !compute_rsp.kill) begin
            if (|dut.dma.select_req[4:1]) assert (compute_rsp.run_enable && compute_rsp.model_ok);
            if (compute_rsp.run_enable) begin
                assert (dut.dma.weights.model == compute_rsp.model);
                assert (dut.dma.lm_pages == 48 && dut.dma.writer.lm_rounds == 256);
                assert (dut.dma.coef_layer < 30 && dut.dma.weights.last_layer == 29);
            end
        end
    end
    // DR-05-36/42, DR-08-41/42. A fault never meets a completion, and between the
    // fault and ERROR the core selects no request and moves no token.
    always_ff @(posedge clk) begin
        if (rst_n) begin
            assert (!dut.dma_done || !(dut.rd_fault || dut.wr_fault));
            if (dut.halt) begin
                assert (dut.dma.select_req == 0 && !dut.dma.writer.select_req);
                assert (!tok_in_ready && !tok_out_valid && !st_done && !dut.dma_done && !dut.id_ready);
            end
            if (dut.draining)
                assert (!dut.command_control.arg_seen && !dut.command_control.dma_seen);
        end
    end
    assign observe_model_ok = compute_rsp.model_ok;
    assign observe_start_logits = compute_rsp.start_logits;
    assign observe_start_prev = compute_rsp.start_prev;
    assign observe_start_count = compute_rsp.start_count;
    assign observe_half_ok = compute_rsp.half_ok;
    assign observe_half_layer = compute_rsp.half_layer;
    assign observe_lm_written = compute_rsp.lm_written;
    assign observe_w_split = compute_rsp.w_split;
    assign observe_w_present = compute_rsp.w_present;
    assign observe_w_g_valid = compute_rsp.w_g_valid;
    assign observe_w_g_data = compute_rsp.w_g_data;
    assign observe_record_ready = compute_rsp.record_ready;
    assign observe_record_q_valid = compute_rsp.record_q_valid;
    assign observe_record_q_data = compute_rsp.record_q_data;
    assign observe_record_q_scale = compute_rsp.record_q_scale;
    assign observe_logits_ready = compute_rsp.logits_ready;
    assign observe_log_free = compute_rsp.log_free;
    assign observe_log_free_slot = compute_rsp.log_free_slot;
    assign observe_coef_q_en = compute_rsp.coef_q_en;
    assign observe_coef_q_data = compute_rsp.coef_q_data;
    assign observe_lm_q_valid = compute_rsp.lm_q_valid;
    assign observe_lm_q_data = compute_rsp.lm_q_data;
    assign observe_silu_q_en = compute_rsp.silu_q_en;
    assign observe_silu_q_data = compute_rsp.silu_q_data;
    assign observe_omega_q_valid = compute_rsp.omega_q_valid;
    assign observe_omega_q_data = compute_rsp.omega_q_data;
    assign observe_tau_q_en = compute_rsp.tau_q_en;
    assign observe_tau_q_data = compute_rsp.tau_q_data;
    assign observe_correction_q_valid = compute_rsp.correction_q_valid;
    assign observe_correction_q_data = compute_rsp.correction_q_data;
    assign observe_r192_q_valid = compute_rsp.r192_q_valid;
    assign observe_r192_q_data = compute_rsp.r192_q_data;
    assign observe_gamma_q_valid = compute_rsp.gamma_q_valid;
    assign observe_gamma_q_data = compute_rsp.gamma_q_data;
    assign observe_final_scale = compute_rsp.final_scale;
    assign observe_epsilon = compute_rsp.epsilon;
    assign observe_act_a_ready = compute_rsp.act_a_ready;
    assign observe_act_q_valid = compute_rsp.act_q_valid;
    assign observe_old_valid = compute_rsp.old_valid;
    assign observe_write_ready = compute_rsp.write_ready;
    assign observe_act_q_data = compute_rsp.act_q_data;
    assign observe_old_data = compute_rsp.old_data;
    assign observe_collect_ready = compute_rsp.collect_ready;
    assign observe_kv_done = compute_rsp.kv_done;
    assign observe_kv_q_valid = compute_rsp.kv_q_valid;
    assign observe_kv_q_data = compute_rsp.kv_q_data;

    tinyllm_transport #(
        .MEM_DW(MEM_DW), .MEM_AW(MEM_AW), .RD_OUTSTANDING(RD_OUTSTANDING),
        .WR_OUTSTANDING(WR_OUTSTANDING), .DMA_STAGE_WORDS(DMA_STAGE_WORDS)
    ) dut (
        .cmd_valid,
        .cmd_ready,
        .cmd_load_desc,
        .cmd_model_addr,
        .cmd_l_prev,
        .cmd_t,
        .cmd_logits_en,
        .cmd_logits_addr,
        .tok_in_valid,
        .tok_in_ready,
        .tok_in_id,
        .tok_out_valid,
        .tok_out_ready,
        .tok_out_id,
        .mem_rd_req_valid,
        .mem_rd_req_ready,
        .mem_rd_req_addr,
        .mem_rd_req_len,
        .mem_rd_valid,
        .mem_rd_ready,
        .mem_rd_data,
        .mem_rd_last,
        .mem_rd_err,
        .mem_wr_req_valid,
        .mem_wr_req_ready,
        .mem_wr_req_addr,
        .mem_wr_req_len,
        .mem_wr_valid,
        .mem_wr_ready,
        .mem_wr_data,
        .mem_wr_last,
        .mem_wr_resp_valid,
        .mem_wr_resp_ready,
        .mem_wr_resp_err,
        .st_busy,
        .st_done,
        .st_err,
        .st_err_code,
        .st_err_layer,
        .st_err_op,
        .st_err_addr,
        .st_cache_len,
        .err_clr,
        .perf_req,
        .perf_index,
        .perf_valid,
        .perf_data,
        .perf_overflow,
        .clk,
        .rst_n,
        .compute_req, .compute_rsp
    );
    assign command_state = dut.cmd_state;
    assign memory_fault = {dut.wr_fault,dut.rd_fault};
    assign descriptor_commit = dut.desc_ok;
    assign global_commit = dut.global_done;
    assign dma_complete = dut.dma_done;
    assign write_buffer_full = dut.w_full;
    assign lookup_valid = dut.lookup_valid;
    assign lookup_u = dut.lookup_u;
    assign page_valid = dut.page_valid;
    assign page_addr = dut.page_addr;
    // Writes that the URAM itself accepts.
    for (genvar g = 0; g < 3; ++g) begin : g_kv_write
        assign kv_wr_valid[g] = dut.kv.cache.g_bank[g].ram.accept[1];
    end
    assign kv_wr_addr = dut.kv.kv_wr_addr;
    assign kv_wr_mask = dut.kv.kv_wr_mask;
    assign kv_wr_data = dut.kv.kv_wr_data;
    assign act_a_latency = 8'(tinyllm_pkg::A_LAT);
    assign act_b_latency = 8'(tinyllm_pkg::B_LAT);
    assign weight_latency = 8'(tinyllm_pkg::W_LAT);
    assign kv_latency = 8'(tinyllm_pkg::KV_LAT);
endmodule
