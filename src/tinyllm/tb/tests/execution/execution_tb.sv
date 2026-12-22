module execution_tb (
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
    input logic mm_valid, norm_valid, copy_valid,
    input tinyllm_pkg::mm_desc_t mm,
    input tinyllm_pkg::norm_desc_t norm,
    output logic mm_ready, norm_ready, copy_ready, scale_ok,
    output logic emb_done, norm_done, q_done, kv_done, ctx_done, product_done,
    output logic res_write_done, sum_done, arg_done,
    output logic [15:0] best_id,
    output logic half0_ready, half_free, kill, log_full, log_free, dma_done, record_free,
    output logic [1:0] log_occupied,
    input logic block_write, read_activation, read_kv, block_exp,
    input logic [9:0] seeded_previous,
    input logic seed_valid, seed_v,
    input logic [8:0] seed_token,
    input logic [5:0] seed_dim,
    input logic [8:0][7:0] seed_data,
    output logic seed_ready,
    output logic [5:0] exp_used, pp_used,
    output logic cap_stalled, qk_issue,
    output logic [8:0] qk_issue_token,
    output logic qk_item_done, arg_item_done,
    output logic record_read,
    output logic [9:0] record_index,
    output logic pv_u_valid,
    output logic [5:0] pv_u_col,
    output logic [8:0] pv_u_token,
    output logic [8:0][31:0] pv_u_data,
    input logic [2:0] read_region,
    input logic [8:0] read_token,
    input logic [10:0] read_channel,
    input logic [14:0] kv_addr,
    output logic [15:0] read_data,
    output logic [2:0][511:0] kv_q,
    output logic [7:0] act_b_latency, kv_latency,
    input logic head_mode, head_load, head_present,
    input logic [1:0] head_lane,
    input logic [9:0] head_pos,
    input logic [511:0] head_word,
    output logic head_take,
    output logic collect_valid, write_valid, write_ready,
    output logic [2:0] write_region,
    output logic [3:0] write_op,
    output logic [8:0] write_mask,
    output logic [8:0][8:0] write_t,
    output logic [8:0][10:0] write_k,
    output logic [8:0][15:0] write_data,
    output logic drn_valid, drn_take, sat_valid, exp_take, den_valid, pv_ok, square_valid, rope_odd_take,
    output logic [26:0] drn_tag, sat_tag,
    output logic [8:0] drn_mask, sat_mask,
    output logic [5:0] drn_col, sat_col,
    output logic [8:0][31:0] sums,
    output logic [8:0][15:0] sat_data,
    output logic [8:0][7:0] exp_data, score_max, score_point,
    output logic score_return, sigma_return,
    output logic [8:0][15:0] sigma_data,
    output logic [8:0][16:0] den, pv_recip,
    output logic [8:0][4:0] pv_power,
    output logic [8:0] pv_token,
    output logic total_valid, mean_valid, factor_valid,
    output logic [8:0] total_token, mean_token, factor_token,
    output logic [39:0] total_value,
    output logic [69:0] mean_value,
    output logic [13:0] factor_value,
    output logic [4:0] factor_exponent
);
    import tinyllm_pkg::*;
    unisim_globals glbl();
    compute_rsp_t transport_mem, mem;
    compute_req_t req, execution_req;
    logic [2:0] head_en, head_valid;
    logic [2:0][9:0] head_index;
    logic [2:0][511:0] head_data;
    logic [9:0] head_k;

    assign head_take = head_mode && execution_req.w_take;
    assign head_en[0] = head_take;
    assign head_index[0] = head_k;
    always_ff @(posedge clk) begin
        if (!rst_n || !head_present || mem.kill) head_k <= 0;
        else if (head_take) head_k <= head_k + 1'b1;
    end
    for (genvar g = 1; g < 3; ++g) begin : g_group
        tinyllm_pipe #(.WIDTH(10), .LAT(g)) skew (
            .clk, .rst_n, .kill(mem.kill), .in_valid(head_take),
            .in_data(head_k), .out_valid(head_en[g]), .out_data(head_index[g])
        );
    end
    tinyllm_weight_buffer injected_weights (
        .clk, .rst_n, .kill(mem.kill), .weight_valid(head_load), .weight_lane(head_lane),
        .weight_pos(head_pos), .weight_data(head_word), .w_split(1'b1), .w_rd_en(head_en),
        .w_rd_pos(head_index), .w_g_valid(head_valid), .w_g_data(head_data)
    );

    // The branch test starts with a prepared KV prefix. The command still
    // loads the model normally. Only the already retained position is seeded.
    always @(seeded_previous) begin
        if (seeded_previous != 0) force transport.command_control.prev_q = seeded_previous;
        else release transport.command_control.prev_q;
    end
    always_comb begin
        mem = transport_mem;
        mem.write_ready = transport_mem.write_ready && !block_write;
        if (head_mode) begin
            mem.w_split = 1;
            mem.w_present = {3{head_present}};
            mem.w_g_valid = head_valid;
            mem.w_g_data = head_data;
        end
        req = execution_req;
        req.w_take = execution_req.w_take && !head_mode;
        if (seed_valid) begin
            req.collect_valid = 1;
            req.collect_tag = '{5'd0,seed_v ? OP_V : OP_K,1'b1,seed_token,8'd0};
            req.collect_mask = 9'h049;
            req.collect_dim = seed_dim;
            req.collect_data = seed_data;
        end
        req.write_valid = execution_req.write_valid && !block_write;
        if (read_activation) begin
            req.act_b_valid = 1;
            req.act_b_region = read_region;
            req.act_b_mask = 1;
            req.act_b_t[0] = read_token;
            req.act_b_k[0] = read_channel;
        end
        if (read_kv) begin
            req.kv_rd_valid = 1;
            req.kv_rd_addr = kv_addr;
        end
    end

    tinyllm_execution execute (
        .clk, .rst_n, .mem, .req(execution_req), .run_layer(5'd0), .run_op(mm.op),
        .layer_end(1'b0), .attn_end(1'b0), .mm_valid, .mm_ready, .mm, .norm_valid,
        .norm_ready, .norm, .copy_valid, .copy_ready, .copy_layer(5'd0),
        .norm_done, .q_done, .kv_done, .ctx_done, .product_done, .res_write_done, .sum_done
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
        .compute_req(req), .compute_rsp(transport_mem)
    );
    assign half_free = execution_req.half_free;
    assign half0_ready = mem.half_ok[0] && mem.half_layer[0] == 0;
    assign scale_ok = execute.scale_ok;
    assign kill = mem.kill;
    assign emb_done = req.emb_done;
    assign arg_done = req.arg_done;
    assign best_id = req.best_id;
    assign log_full = transport.log_full;
    assign log_free = mem.log_free;
    assign log_occupied = transport.log_occupied;
    assign dma_done = transport.dma_done;
    assign record_free = transport.record_free;
    assign record_read = req.record_rd_valid;
    assign record_index = req.record_rd_index;
    assign cap_stalled = execution_req.array_event == 3;
    assign qk_issue = execute.datapath.matmul.acc && execute.datapath.matmul.is_qk;
    assign qk_issue_token = execute.datapath.matmul.token;
    assign pp_used = execute.datapath.postprocess.output_fifo.in_flight +
                     execute.datapath.postprocess.output_fifo.queued;
    assign qk_item_done = execute.qk_done;
    assign arg_item_done = execute.arg_item_done;
    assign read_data = mem.old_data[0];
    // Bank g answers g cycles after bank 0; line the banks up for the checker.
    for (genvar g = 0; g < 3; ++g) begin : g_kv_align
        tinyllm_pipe #(.WIDTH(512), .LAT(2-g)) data (
            .clk, .rst_n, .kill(1'b0), .in_valid(1'b1), .in_data(mem.kv_q_data[g]),
            .out_valid(), .out_data(kv_q[g])
        );
    end
    assign act_b_latency = 8'(B_LAT);
    assign kv_latency = 8'(KV_LAT);
    assign collect_valid = req.collect_valid && mem.collect_ready;
    assign write_valid = execution_req.write_valid;
    assign write_ready = mem.write_ready;
    assign write_region = execution_req.write_region;
    assign write_op = execute.out.tag.op;
    assign write_mask = execution_req.write_mask;
    assign write_t = execution_req.write_t;
    assign write_k = execution_req.write_k;
    assign write_data = execution_req.write_data;
    assign drn_valid = execute.datapath.drn_valid;
    assign drn_take = execute.datapath.drn_valid && execute.datapath.drn_ready;
    assign drn_tag = execute.drn.tag;
    assign drn_mask = execute.drn.mask;
    assign drn_col = execute.drn.col;
    assign sat_valid = execute.datapath.sat_valid;
    assign sat_tag = execute.sat.tag;
    assign sat_mask = execute.sat.mask;
    assign sat_col = execute.sat.col;
    assign sat_data = execute.sat.data;
    // Delay PV at the array's mode-transition wait point. This leaves
    // the E FIFO's actual valid/ready connection and reservations intact.
    always @(block_exp) begin
        if (block_exp) force execute.datapath.matmul.switch_wait = 1'b1;
        else release execute.datapath.matmul.switch_wait;
    end
    assign exp_take = execute.exp_valid && execute.exp_ready;
    assign seed_ready = mem.collect_ready;
    assign exp_used = execute.attention.exp_fifo.in_flight + execute.attention.exp_fifo.queued;
    // The lanes hold the normalized value five cycles after their operands.
    tinyllm_pipe #(.WIDTH(15), .LAT(COEF_LAT+4)) pv_u_tag (
        .clk, .rst_n, .kill(mem.clear),
        .in_valid(execute.datapath.postprocess.taken_valid &&
                  execute.datapath.postprocess.taken.tag.op == OP_PV),
        .in_data({execute.datapath.postprocess.taken.tag.token,execute.datapath.postprocess.taken.col}),
        .out_valid(pv_u_valid), .out_data({pv_u_token,pv_u_col})
    );
    assign exp_data = execute.exp_data;
    assign den_valid = execute.attention.den_valid;
    assign den = execute.attention.next_sum;
    assign score_return = execute.attention.score_q_valid;
    assign score_point = execute.attention.point;
    logic up_return;
    tinyllm_delay #(.LAT(B_LAT)) up_delay (.clk, .in_data(execute.sat.tag.op == OP_UP), .out_data(up_return));
    assign sigma_return = execute.ffn.start && up_return;
    assign sigma_data = mem.old_data;
    always_ff @(posedge clk)
        if (rst_n && !mem.kill && sigma_return)
            assert (mem.old_valid) else $fatal(1,"missing SiLU RAM response");
    assign score_max = execute.attention.eg_row.maximum;
    assign pv_ok = execute.pv_norm.ok;
    assign pv_recip = execute.pv_norm.recip;
    assign pv_power = execute.pv_norm.power;
    assign pv_token = execute.pv_norm.token;
    assign square_valid = execute.sum_committed;
    // Tokens enter the norm pipeline in order: total at stage 1, mean at 9, factor at N1_LAT.
    always_ff @(posedge clk)
        if (execute.rmsnorm.start) begin
            total_token <= norm.first;
            mean_token <= norm.first;
            factor_token <= norm.first;
        end else begin
            total_token <= total_token + 9'(total_valid);
            mean_token <= mean_token + 9'(mean_valid);
            factor_token <= factor_token + 9'(factor_valid);
        end
    assign total_valid = execute.rmsnorm.stage[1];
    assign mean_valid = execute.rmsnorm.stage[9];
    assign mean_value = execute.rmsnorm.mu;
    assign factor_valid = execute.rmsnorm.stage[execute.rmsnorm.N1_LAT];
    assign factor_value = execute.rmsnorm.new_factor.u;
    assign factor_exponent = execute.rmsnorm.new_factor.exponent;
    assign total_value = execute.sum_data;
    assign rope_odd_take = drn_take && (execute.drn.tag.op == OP_Q || execute.drn.tag.op == OP_K) &&
                          execute.drn.col[0];

    for (genvar m = 0; m < 9; ++m) begin : g_lanes
        assign sums[m] = 32'($signed(execute.drn.data[m]));
        assign pv_u_data[m] = 32'($signed(execute.datapath.postprocess.lanes.g_lane[m].normalized));
    end

    // Port B takes its layout from lanes 0, 1 and 3 (DR-03-31).
    logic port_b;
    logic [8:0] b_mask;
    logic [8:0][8:0] b_t;
    logic [8:0][10:0] b_k;
    assign port_b = req.act_b_valid || req.write_valid;
    assign {b_mask,b_t,b_k} = req.act_b_valid ? {req.act_b_mask,req.act_b_t,req.act_b_k} :
                                                {req.write_mask,req.write_t,req.write_k};
    for (genvar m = 0; m < 9; ++m) begin : g_layout
        logic heads, split;
        assign heads = b_k[1][6] != b_k[0][6];
        assign split = !heads && b_k[3][6] != b_k[0][6];
        always_ff @(posedge clk)
            if (rst_n && !kill && port_b && b_mask[m] && !read_activation)
                assert (32'(b_t[m]) == 32'(b_t[0]) + (heads ? 0 : split ? m % 3 : m) &&
                        32'(b_k[m]) == 32'(b_k[0]) + (heads ? 64*m : split ? 64*(m/3) : 0) &&
                        b_t[m] / 9 == b_t[0] / 9)
                    else $fatal(1,"port B lanes do not match a layout");
    end

    always_ff @(posedge clk) begin
        if (rst_n && !kill) begin
            assert (!(req.logits_valid && !mem.logits_ready));
            // The norm shares memory ports with the array, the copy and the embedding.
            assert (!(norm_valid && norm_ready) ||
                    (execute.array_ready && execute.pp_idle && !execute.drn_valid && !execute.copy_busy &&
                     !execute.emb_busy && !mm_valid && !copy_valid))
                else $fatal(1,"norm started while its ports were in use");
            assert (!(execute.res_req.act_b_valid && execute.ffn_req.act_b_valid));
            assert (!(execute.rope_valid && execute.res_valid) &&
                    !(execute.rope_valid && execute.ffn_valid) &&
                    !(execute.res_valid && execute.ffn_valid));
        end
    end
endmodule
