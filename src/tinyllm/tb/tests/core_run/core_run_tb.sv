module core_run_tb (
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
    input logic rst_n,
    input logic check_guards,
    output logic [6:0] guard_seen,
    input logic block_context,
    input logic preload_w,
    input logic [2:0][511:0] feeder_w,
    output logic [4:0] operand_layer,
    output logic [8:0] operand_tile,
    output logic [10:0] operand_k, operand_k_len,
    input logic read_activation, read_context,
    input logic [8:0] read_t,
    input logic [10:0] read_k,
    output logic [15:0] read_value,
    // Slots count from the first token of the operation that wrote the totals.
    input logic [8:0] read_slot,
    output logic [39:0] read_total,
    input logic seed_valid,
    input logic [9:0] seed_previous,
    input string seed_directory,
    output logic emb_fire, norm_fire, copy_fire, mm_fire, emb_done, norm_done,
    output logic attn_end, layer_end, fault_detect, kill, dma_done, arg_done, half_free, mm_offer, norm_offer,
    output logic [4:0] layer, half_free_layer, copy_layer,
    output logic [3:0] op, command_state,
    output tinyllm_pkg::mm_desc_t mm,
    output tinyllm_pkg::norm_desc_t norm,
    output logic [1:0] half_ok,
    output logic [1:0][4:0] half_layer,
    output logic w_take, w_full, w_split, w_wait, rd_pending, drn_stall,
    output logic [1:0] w_group,
    output logic [4:0] w_slots, w_layer,
    output logic [2:0] w_kind, array_event,
    output logic w_has_page, w_issued_all, w_select, read_slot_available, other_read_ready,
    output logic [3:0] array_op,
    output logic exp_take, pv_ok, ctx_done, ctx_stalled,
    output logic res_done, sum_done,
    output logic write_fire, sat_valid,
    output logic [2:0] write_region,
    output logic [8:0] write_mask,
    output logic [8:0][8:0] write_t,
    output logic [8:0][10:0] write_k,
    output logic [8:0][15:0] write_data, sat_data,
    output logic [26:0] sat_tag,
    output logic [5:0] sat_col,
    output logic [8:0] sat_mask,
    output logic collect_fire,
    output logic [26:0] collect_tag,
    output logic [8:0] collect_mask,
    output logic [5:0] collect_dim,
    output logic [8:0][7:0] collect_data,
    output logic out_fire,
    output logic [26:0] out_tag,
    output logic [5:0] out_col,
    output logic [8:0][15:0] out_data,
    output logic [2:0] kv_wr_valid,
    output logic [2:0][14:0] kv_wr_addr,
    output logic [2:0][63:0] kv_wr_mask,
    output logic [2:0][511:0] kv_wr_data,
    output logic kv_read,
    output logic [14:0] kv_addr,
    output logic kv_valid,
    output logic [7:0] act_b_latency, kv_latency,
    output logic [2:0][511:0] kv_data,
    input logic inspect_kv,
    input logic [14:0] inspect_kv_addr,
    output logic [2:0][511:0] inspect_kv_data,
    output logic model_loaded, dma_write_internal, embedding_id_fire
);
    import tinyllm_pkg::*;
    unisim_globals glbl();
    tinyllm_core dut (.*);

    // Stage n of the norm and of the rope follows its first stage by n cycles.
    logic zero_mean_14, zero_mean_18, gamma_ready_2, gamma_negative_2, rope_query;
    tinyllm_delay #(.LAT(5)) zero_w (
        .clk, .in_data(dut.execution.rmsnorm.mu_zero), .out_data(zero_mean_14)
    );
    tinyllm_delay #(.LAT(4)) zero_factor (.clk, .in_data(zero_mean_14), .out_data(zero_mean_18));
    tinyllm_delay #(.WIDTH(2), .LAT(2)) gamma_shift (
        .clk, .in_data({dut.execution.rmsnorm.codes_valid,dut.execution.rmsnorm.gamma[31]}),
        .out_data({gamma_ready_2,gamma_negative_2})
    );
    tinyllm_delay #(.LAT(18)) rope_op (
        .clk, .in_data(dut.execution.sat.tag.op == OP_Q), .out_data(rope_query)
    );

    // 5E-11 uses a deliberately corrupted copy of the one-token image.
    // Check the delivered offsets, not just the input coefficients.
    always_ff @(posedge clk) begin
        if (!rst_n) guard_seen <= '0;
        else if (check_guards) begin
            if (dut.execution.embedding.code_valid) begin
                assert (dut.execution.embedding.shift == 0);
                guard_seen[0] <= 1;
            end
            if (dut.execution.rmsnorm.stage[9]) begin
                assert (dut.execution.rmsnorm.shift_t == 0);
                assert (dut.execution.rmsnorm.top <= 23);
            end
            if (dut.execution.rmsnorm.stage[14] && zero_mean_14)
                assert (dut.execution.rmsnorm.w == 171799);
            if (dut.execution.rmsnorm.stage[18] && zero_mean_18) begin
                assert (dut.execution.rmsnorm.new_factor.exponent == -5'sd9);
                guard_seen[1] <= 1;
            end
            if (dut.compute_req.r192_rd_valid) assert (dut.compute_req.r192_rd_addr < 192);
            if (gamma_ready_2) begin
                assert (dut.execution.rmsnorm.g_factor[0].offset_2 == (gamma_negative_2 ? 6'd0 : 6'd40));
                guard_seen[gamma_negative_2 ? 2 : 3] <= 1;
            end
            if (dut.execution.rope.start[18]) begin
                assert (dut.execution.rope.scale_18.doubled == rope_query);
                guard_seen[4] <= 1;
            end
            if (dut.execution.attention.div_issue) begin
                assert (dut.execution.attention.g_divide[0].divide.sum == 0 &&
                        dut.execution.attention.g_divide[0].divide.next_divisor == 255);
                guard_seen[5] <= 1;
            end
            // Stored as 18 minus the shift: 17 for a left shift of 1, 0 for a right shift of 18.
            if (dut.execution.residual.lead_start) begin
                assert (dut.execution.residual.scales[1][20:16] == 17 &&
                        dut.execution.residual.scales[3][20:16] == 17);
                assert (dut.execution.residual.scales[0][20:16] == 0 &&
                        dut.execution.residual.scales[2][20:16] == 0);
                guard_seen[6] <= 1;
            end
        end
    end

    // The norm shares memory ports with the array, the copy and the embedding.
    always_ff @(posedge clk)
        if (rst_n && !kill)
            assert (!(dut.norm_valid && dut.norm_ready) ||
                    (dut.execution.array_ready && dut.execution.pp_idle && !dut.execution.drn_valid &&
                     !dut.execution.copy_busy && !dut.execution.emb_busy && !dut.mm_valid && !dut.copy_valid))
                else $fatal(1,"norm started while its ports were in use");

    // The full-command tests leave these controls deasserted. Segment tests
    // can seed KV before opening the schedule and block one consumer.
    always @(block_context or out_tag) begin
        if (block_context && out_tag[21:18] == OP_PV) begin
            force dut.execution.datapath.postprocess.write_valid = 1'b0;
            force dut.execution.datapath.postprocess.write_fire = 1'b0;
        end else begin
            release dut.execution.datapath.postprocess.write_valid;
            release dut.execution.datapath.postprocess.write_fire;
        end
    end
    always @(seed_previous) begin
        if (seed_previous != 0) force dut.transport.command_control.prev_q = seed_previous;
        else release dut.transport.command_control.prev_q;
    end
    // A prepared prefix occupies the K and V words of layer 0 in depth
    // bank 0. Load that part of the RAM model before the command starts.
    for (genvar bank = 0; bank < 3; ++bank) begin : g_seed_bank
        for (genvar slice = 0; slice < 8; ++slice) begin : g_seed_slice
            always @(posedge clk) begin
                if (seed_valid) begin
                    assert (!st_busy) else $fatal(1, "KV seed during command");
                    $readmemh($sformatf("%s/%0d-%0d.hex",seed_directory,bank,slice),
                        dut.transport.kv.cache.g_bank[bank].ram.g_depth[0].g_slice[slice].ram.mem.mem,
                        0, 1023);
                end
            end
        end
    end

    // Source-ready segment measurements feed the operands at the same
    // registered, group-skewed boundary as the physical W buffer.
    compute_rsp_t feeder_mem;
    logic [2:0] feeder_valid;
    logic [2:0][511:0] feeder_data;
    for (genvar g = 0; g < 3; ++g) begin : g_feeder
        tinyllm_pipe #(.WIDTH(512), .LAT(W_LAT + g)) delay_w (
            .clk, .rst_n, .kill(kill), .in_valid(preload_w && w_take),
            .in_data(feeder_w[g]), .out_valid(feeder_valid[g]), .out_data(feeder_data[g])
        );
    end
    always_comb begin
        feeder_mem = dut.compute_rsp;
        feeder_mem.act_a_ready &= !dut.execution.scheduler.act_a_valid;
        feeder_mem.w_split = 1;
        feeder_mem.w_present = 3'b111;
        feeder_mem.w_g_valid = feeder_valid;
        feeder_mem.w_g_data = feeder_data;
    end
    always @(preload_w or feeder_mem) begin
        if (preload_w) begin
            force dut.execution.datapath.array_mem = feeder_mem;
            force dut.transport.dma.weights.split_take = 1'b0;
        end else begin
            release dut.execution.datapath.array_mem;
            release dut.transport.dma.weights.split_take;
        end
    end
    assign operand_layer = dut.execution.datapath.matmul.op.layer;
    assign operand_tile = dut.execution.datapath.matmul.index;
    assign operand_k = dut.execution.datapath.matmul.k;
    assign operand_k_len = dut.execution.datapath.matmul.op.k_len;

    // Observe the physical memory of the default configuration at a
    // completion boundary, including the upper depth banks of a full context.
    logic [8:0][63:0] activation_word;
    logic [2:0][39:0] total_word;
    logic [15:0] activation_addr;
    logic [3:0] read_bank;
    assign activation_addr = 16'((int'(read_t) / 9) * 144 + int'(read_k[10:2]))
                             + (read_context ? 16'd20520 : 16'd0);
    assign read_bank = 4'((int'(read_t) + int'(read_k[5:0]) +
        3 * (int'(read_k[10:6]) % 3) + (int'(read_k[10:6]) / 3) % 3) % 9);
    for (genvar bank = 0; bank < 9; ++bank) begin : g_readback
        logic [9:0][63:0] words;
        for (genvar depth = 0; depth < 10; ++depth) begin : g_depth
            assign words[depth] = read_activation && activation_addr[15:12] == 4'(depth) ?
                dut.transport.activation.g_bank[bank].ram.g_depth[depth].g_slice[0].ram.mem.mem[
                    activation_addr[11:0]][63:0] : '0;
        end
        assign activation_word[bank] = words[activation_addr[15:12]];
    end
    assign read_value = 16'(activation_word[read_bank] >> (16 * read_k[1:0]));
    for (genvar bank = 0; bank < 3; ++bank) begin : g_total
        assign total_word[bank] = dut.execution.totals.g_bank[bank].ram.mem[8'(read_slot / 9'd3)];
    end
    assign read_total = total_word[2'(read_slot % 9'd3)];

    assign emb_fire = dut.compute_rsp.emb_valid && dut.compute_req.emb_ready;
    assign norm_fire = dut.norm_valid && dut.norm_ready;
    assign copy_fire = dut.copy_valid && dut.copy_ready;
    assign mm_offer = dut.mm_valid;
    assign norm_offer = dut.norm_valid;
    assign mm_fire = dut.mm_valid && dut.mm_ready;
    assign emb_done = dut.compute_req.emb_done;
    assign norm_done = dut.norm_done;
    assign attn_end = dut.attn_end;
    assign layer_end = dut.layer_end;
    assign fault_detect = dut.transport.command_control.detected;
    assign kill = dut.compute_rsp.kill;
    assign dma_done = dut.transport.dma_done;
    assign arg_done = dut.compute_req.arg_done;
    assign half_free = dut.compute_req.half_free;
    assign half_free_layer = dut.compute_req.half_free_layer;
    assign layer = dut.run_layer;
    assign op = dut.run_op;
    assign command_state = dut.transport.cmd_state;
    assign mm = dut.mm;
    assign norm = dut.norm;
    assign copy_layer = dut.copy_layer;
    assign half_ok = dut.compute_rsp.half_ok;
    assign half_layer = dut.compute_rsp.half_layer;
    assign w_take = dut.compute_req.w_take;
    assign w_full = dut.transport.w_full;
    assign w_split = dut.compute_rsp.w_split;
    assign w_slots = dut.transport.dma.weights.slots_held;
    assign w_layer = dut.transport.dma.weights.layer;
    assign w_kind = dut.transport.dma.weights.kind;
    assign w_group = dut.transport.dma.weights.group_id;
    assign w_has_page = dut.transport.dma.weights.have_base;
    assign w_issued_all = dut.transport.dma.weights.issued_all;
    assign w_select = dut.transport.dma.select_req[4];
    assign read_slot_available = dut.transport.dma.reader.count < 8 && !mem_rd_req_valid;
    assign other_read_ready = |dut.transport.dma.select_req[3:0];
    assign w_wait = dut.execution.datapath.matmul.w_wait;
    assign rd_pending = dut.transport.rd_pending;
    assign drn_stall = dut.compute_req.drn_valid && !dut.compute_req.drn_ready;
    assign array_event = dut.compute_req.array_event;
    assign array_op = dut.execution.datapath.matmul.op.op;
    assign exp_take = dut.execution.exp_valid && dut.execution.exp_ready;
    assign pv_ok = dut.execution.pv_norm.ok;
    assign ctx_done = dut.ctx_done;
    assign ctx_stalled = out_tag[21:18] == OP_PV && dut.execution.out_valid && !out_fire;
    assign res_done = dut.res_write_done;
    assign sum_done = dut.sum_done;
    assign write_fire = dut.compute_req.write_valid && dut.compute_rsp.write_ready;
    assign write_region = dut.compute_req.write_region;
    assign write_mask = dut.compute_req.write_mask;
    assign write_t = dut.compute_req.write_t;
    assign write_k = dut.compute_req.write_k;
    assign write_data = dut.compute_req.write_data;
    assign sat_valid = dut.execution.datapath.sat_valid;
    assign sat_tag = dut.execution.sat.tag;
    assign sat_col = dut.execution.sat.col;
    assign sat_mask = dut.execution.sat.mask;
    assign sat_data = dut.execution.sat.data;
    assign collect_fire = dut.compute_req.collect_valid && dut.compute_rsp.collect_ready;
    assign collect_tag = dut.compute_req.collect_tag;
    assign collect_mask = dut.compute_req.collect_mask;
    assign collect_dim = dut.compute_req.collect_dim;
    assign collect_data = dut.compute_req.collect_data;
    assign out_fire = dut.execution.out_fire;
    assign out_tag = dut.execution.out.tag;
    assign out_col = dut.execution.out.col;
    assign out_data = dut.execution.out.data;
    // Writes that the URAM itself accepts.
    for (genvar g = 0; g < 3; ++g) begin : g_kv_write
        assign kv_wr_valid[g] = dut.transport.kv.cache.g_bank[g].ram.accept[1];
    end
    assign kv_wr_addr = dut.transport.kv.kv_wr_addr;
    assign kv_wr_mask = dut.transport.kv.kv_wr_mask;
    assign kv_wr_data = dut.transport.kv.kv_wr_data;
    assign kv_read = dut.compute_req.kv_rd_valid;
    assign kv_addr = dut.compute_req.kv_rd_addr;
    // Bank g answers g cycles after bank 0; line the banks up for the checker.
    tinyllm_pipe #(.LAT(2)) delay_kv_valid (
        .clk, .rst_n, .kill, .in_valid(dut.compute_rsp.kv_q_valid), .in_data(1'b0),
        .out_valid(kv_valid), .out_data()
    );
    for (genvar g = 0; g < 3; ++g) begin : g_kv_align
        tinyllm_pipe #(.WIDTH(512), .LAT(2-g)) delay_kv (
            .clk, .rst_n, .kill(1'b0), .in_valid(1'b1), .in_data(dut.compute_rsp.kv_q_data[g]),
            .out_valid(), .out_data(kv_data[g])
        );
    end
    assign act_b_latency = 8'(B_LAT);
    assign kv_latency = 8'(KV_LAT);
    assign model_loaded = dut.transport.command_control.model_ok;
    assign embedding_id_fire = dut.transport.id_valid && dut.transport.id_ready;
    assign dma_write_internal = dut.transport.param_valid || dut.transport.record_valid ||
                                dut.transport.weight_valid;

    // Inspect the actual storage at command boundaries without changing a RAM port.
    for (genvar bank = 0; bank < 3; ++bank) begin : g_inspect_bank
        for (genvar slice = 0; slice < 8; ++slice) begin : g_inspect_slice
            wire [7:0][63:0] words;
            for (genvar depth = 0; depth < 8; ++depth) begin : g_inspect_depth
                assign words[depth] = inspect_kv ?
                    dut.transport.kv.cache.g_bank[bank].ram.g_depth[depth].g_slice[slice].ram.mem.mem[
                        inspect_kv_addr[11:0]][63:0] : '0;
            end
            assign inspect_kv_data[bank][64*slice+:64] = words[inspect_kv_addr[14:12]];
        end
    end
endmodule
