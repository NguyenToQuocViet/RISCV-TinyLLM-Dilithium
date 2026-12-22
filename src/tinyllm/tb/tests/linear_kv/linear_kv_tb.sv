module linear_kv_tb (
    input  logic cmd_valid,
    output logic cmd_ready,
    input  logic cmd_load_desc,
    input  logic [30:0] cmd_model_addr,
    input  logic [9:0] cmd_l_prev,
    input  logic [9:0] cmd_t,
    input  logic cmd_logits_en,
    input  logic [30:0] cmd_logits_addr,
    input  logic tok_in_valid,
    output logic tok_in_ready,
    input  logic [15:0] tok_in_id,
    output logic tok_out_valid,
    input  logic tok_out_ready,
    output logic [15:0] tok_out_id,
    output logic mem_rd_req_valid,
    input  logic mem_rd_req_ready,
    output logic [30:0] mem_rd_req_addr,
    output logic [5:0] mem_rd_req_len,
    input  logic mem_rd_valid,
    output logic mem_rd_ready,
    input  logic [511:0] mem_rd_data,
    input  logic mem_rd_last,
    input  logic [1:0] mem_rd_err,
    output logic mem_wr_req_valid,
    input  logic mem_wr_req_ready,
    output logic [30:0] mem_wr_req_addr,
    output logic [5:0] mem_wr_req_len,
    output logic mem_wr_valid,
    input  logic mem_wr_ready,
    output logic [511:0] mem_wr_data,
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
    output logic [30:0] st_err_addr,
    output logic [9:0] st_cache_len,
    input  logic err_clr,
    input  logic perf_req,
    input  logic [8:0] perf_index,
    output logic perf_valid,
    output logic [31:0] perf_data,
    output logic perf_overflow,
    input  logic clk,
    input  logic rst_n,
    input logic emb_done, record_read,
    input logic record_slot,
    output logic [1:0] record_ready,
    output logic model_ok, kill, run_enable, half0_ready,
    input logic mm_valid, copy_valid, branch_ready,
    input tinyllm_pkg::mm_desc_t mm,
    output logic mm_ready, copy_ready, scale_ok,
    input logic [3:0] run_op,
    input logic exp_valid,
    input logic [8:0][7:0] exp_data,
    output logic exp_ready,
    input tinyllm_pkg::pv_norm_t pv_norm,
    output logic pv_free,
    input logic a_write, a_read_b,
    input logic [2:0] a_region,
    input logic [8:0] a_mask,
    input logic [8:0][8:0] a_t,
    input logic [8:0][10:0] a_k,
    input logic [8:0][15:0] a_data,
    output logic a_ready, a_q_valid,
    output logic [8:0][15:0] a_q_data,
    input logic seed_kv, kv_read,
    input logic [26:0] seed_tag,
    input logic [5:0] seed_dim,
    input logic [8:0] seed_mask,
    input logic [8:0][7:0] seed_data,
    input logic [14:0] kv_addr,
    output logic collect_ready, kv_q_valid,
    output logic [2:0][511:0] kv_q_data,
    output logic [2:0] ram_wr_valid,
    output logic [2:0][14:0] ram_wr_addr,
    output logic [2:0][63:0] ram_wr_mask,
    output logic [2:0][511:0] ram_wr_data,
    output logic collect_valid, kv_done,
    output logic [26:0] collect_tag,
    output logic [8:0] collect_mask,
    output logic [5:0] collect_dim,
    output logic [8:0][7:0] collect_data,
    output logic [2:0] array_event,
    output logic drn_valid, drn_ready, sat_valid, result_valid,
    output logic [26:0] drn_tag, sat_tag, result_tag,
    output logic [8:0] drn_mask, sat_mask, result_mask,
    output logic [5:0] drn_col, sat_col, result_col,
    output logic [8:0][31:0] sums,
    output logic [8:0][15:0] sat_data, result_data,
    output logic out_valid, w_repeat, w_take,
    output logic [31:0] observed_count,
    output logic pv_u_valid,
    output logic [5:0] pv_u_col,
    output logic [8:0][31:0] pv_u_data,
    output logic [7:0] act_b_latency, kv_latency
);
    import tinyllm_pkg::*;
    unisim_globals glbl();
    compute_rsp_t mem;
    compute_req_t req, scheduler;
    drain_t drn;
    pp_item_t sat, result;
    logic [8:0][15:0] branch_result;
    logic branch_valid, branch_result_valid, branch_done, rope_result_valid;
    logic [8:0][15:0] pair_data;
    logic [8:0][7:0] even_codes;

    always_comb begin
        scheduler = '0;
        scheduler.emb_ready = 1;
        scheduler.emb_done = emb_done;
        scheduler.run_op = op_t'(run_op);
        scheduler.record_rd_valid = record_read;
        scheduler.record_rd_slot = record_slot;
        scheduler.record_rd_index = 575;
        scheduler.write_valid = a_write;
        scheduler.write_region = a_region;
        scheduler.write_mask = a_mask;
        scheduler.write_t = a_t;
        scheduler.write_k = a_k;
        scheduler.write_data = a_data;
        scheduler.act_b_valid = a_read_b;
        scheduler.act_b_region = a_region;
        scheduler.act_b_mask = a_mask;
        scheduler.act_b_t = a_t;
        scheduler.act_b_k = a_k;
        scheduler.collect_valid = seed_kv;
        scheduler.collect_tag = drain_tag_t'(seed_tag);
        scheduler.collect_dim = seed_dim;
        scheduler.collect_mask = seed_mask;
        scheduler.collect_data = seed_data;
        scheduler.kv_rd_valid = kv_read;
        scheduler.kv_rd_addr = kv_addr;
    end
    // Results are observed as they leave the output FIFO, where their tag joins them.
    tinyllm_compute_datapath datapath (
        .clk, .rst_n, .clear(mem.clear), .mem, .req, .scheduler, .mm_valid, .mm_ready, .mm,
        .copy_valid, .copy_allowed(1'b1), .copy_layer(5'b0), .copy_ready,
        .scale_ok, .scale_wr_valid(), .lut_wr_valid(), .copy_wr_index(), .copy_wr_data(),
        .word_valid(1'b0), .word_layer('0), .word_segment('0), .word_col('0), .word_q(),
        .exp_valid, .exp_data, .exp_ready, .pv_norm, .pv_free,
        .drn_valid, .drn_ready, .drn, .branch_ready, .branch_take(), .branch_valid, .branch_result_valid,
        .branch_done, .branch_result, .sat_valid, .sat_last(), .sat, .prod_valid(), .prod(),
        .result_valid(), .out_valid, .out_last(), .out_fire(result_valid), .pp_idle(), .out(result)
    );

    // RoPE is outside 5D. Preserve both input codes so the real Q and K
    // destinations can be exercised without a rotation.
    always_ff @(posedge clk)
        if (branch_valid && (sat.tag.op == OP_Q || sat.tag.op == OP_K) && !sat.col[0])
            for (int m = 0; m < 9; ++m) even_codes[m] <= sat.data[m][7:0];
    always_comb begin
        for (int m = 0; m < 9; ++m) pair_data[m] = {sat.data[m][7:0],even_codes[m]};
    end
    assign rope_result_valid = branch_valid && (sat.tag.op == OP_Q || sat.tag.op == OP_K) && sat.col[0];
    tinyllm_pipe #(.WIDTH(144), .LAT(12)) rope_response (
        .clk, .rst_n, .kill(mem.kill), .in_valid(rope_result_valid), .in_data(pair_data),
        .out_valid(branch_result_valid), .out_data(branch_result)
    );
    tinyllm_pipe #(.LAT(1)) score_response (
        .clk, .rst_n, .kill(mem.kill), .in_valid(branch_valid && sat.tag.op == OP_QK),
        .in_data(1'b0), .out_valid(branch_done), .out_data()
    );

    tinyllm_transport transport (
        .clk, .rst_n, .cmd_valid, .cmd_ready, .cmd_load_desc, .cmd_model_addr, .cmd_l_prev,
        .cmd_t, .cmd_logits_en, .cmd_logits_addr, .tok_in_valid, .tok_in_ready, .tok_in_id, .tok_out_valid,
        .tok_out_ready, .tok_out_id, .mem_rd_req_valid, .mem_rd_req_ready, .mem_rd_req_addr,
        .mem_rd_req_len, .mem_rd_valid, .mem_rd_ready, .mem_rd_data, .mem_rd_last, .mem_rd_err,
        .mem_wr_req_valid, .mem_wr_req_ready, .mem_wr_req_addr, .mem_wr_req_len, .mem_wr_valid,
        .mem_wr_ready, .mem_wr_data, .mem_wr_last, .mem_wr_resp_valid, .mem_wr_resp_ready, .mem_wr_resp_err,
        .st_busy, .st_done, .st_err, .st_err_code, .st_err_layer, .st_err_op, .st_err_addr, .st_cache_len,
        .err_clr, .perf_req, .perf_index, .perf_valid, .perf_data, .perf_overflow,
        .compute_req(req), .compute_rsp(mem)
    );
    assign record_ready = mem.record_ready;
    assign model_ok = mem.model_ok;
    assign kill = mem.kill;
    assign run_enable = mem.run_enable;
    assign half0_ready = mem.half_ok[0] && mem.half_layer[0] == 0;
    assign a_ready = mem.write_ready;
    assign a_q_valid = mem.old_valid;
    assign a_q_data = mem.old_data;
    assign collect_ready = mem.collect_ready;
    // Bank g answers g cycles after bank 0; line the banks up for the checker.
    assign act_b_latency = 8'(B_LAT);
    assign kv_latency = 8'(KV_LAT);
    tinyllm_pipe #(.LAT(2)) kv_q_pipe (
        .clk, .rst_n, .kill(mem.kill), .in_valid(mem.kv_q_valid), .in_data(1'b0),
        .out_valid(kv_q_valid), .out_data()
    );
    for (genvar g = 0; g < 3; ++g) begin : g_kv_align
        tinyllm_pipe #(.WIDTH(512), .LAT(2-g)) data (
            .clk, .rst_n, .kill(1'b0), .in_valid(1'b1), .in_data(mem.kv_q_data[g]),
            .out_valid(), .out_data(kv_q_data[g])
        );
    end
    assign kv_done = mem.kv_done;
    assign collect_valid = req.collect_valid;
    assign collect_tag = req.collect_tag;
    assign collect_mask = req.collect_mask;
    assign collect_dim = req.collect_dim;
    assign collect_data = req.collect_data;
    assign array_event = req.array_event;
    assign w_repeat = req.w_repeat;
    assign w_take = req.w_take;
    assign observed_count = perf_index < 22 ? transport.perf.total[perf_index[4:0]] : 0;
    assign drn_tag = drn.tag;
    assign drn_mask = drn.mask;
    assign drn_col = drn.col;
    assign sat_tag = sat.tag;
    assign sat_mask = sat.mask;
    assign sat_col = sat.col;
    assign sat_data = sat.data;
    assign result_tag = result.tag;
    assign result_mask = result.mask;
    assign result_col = result.col;
    assign result_data = result.data;
    for (genvar g = 0; g < 3; ++g) begin : g_kv
        assign ram_wr_valid[g] = transport.kv.cache.g_bank[g].ram.accept[1];
        assign ram_wr_addr[g] = transport.kv.kv_wr_addr[g];
        assign ram_wr_mask[g] = transport.kv.kv_wr_mask[g];
        assign ram_wr_data[g] = transport.kv.kv_wr_data[g];
    end
    // The lanes hold the normalized value five cycles after their operands.
    tinyllm_pipe #(.WIDTH(6), .LAT(COEF_LAT+4)) observe_normalization (
        .clk, .rst_n, .kill(mem.clear),
        .in_valid(datapath.postprocess.taken_valid && datapath.postprocess.taken.tag.op == OP_PV),
        .in_data(datapath.postprocess.taken.col), .out_valid(pv_u_valid), .out_data(pv_u_col)
    );
    for (genvar m = 0; m < 9; ++m) begin : g_sum
        assign sums[m] = 32'($signed(drn.data[m]));
        assign pv_u_data[m] = 32'($signed(datapath.postprocess.lanes.g_lane[m].normalized));
    end
endmodule
