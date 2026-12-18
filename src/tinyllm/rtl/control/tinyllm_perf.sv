module tinyllm_perf #(
    parameter int MEM_DW = 512
) (
    input logic clk, rst_n, cmd_fire, st_busy, kill,
    input logic [3:0] cmd_state,
    input logic mm_valid, mm_ready,
    input logic [4:0] mm_layer,
    input tinyllm_pkg::op_t mm_op,
    input logic layer_end, attn_end,
    input logic [2:0] array_event,
    input logic drn_valid, drn_ready,
    input logic rd_fire, wr_fire, rd_pending, w_full,
    input logic tok_out_valid, tok_out_ready,
    input logic perf_req,
    input logic [8:0] perf_index,
    output logic perf_valid,
    output logic [31:0] perf_data,
    output logic perf_overflow
);
    import tinyllm_pkg::*;
    localparam logic [3:0] DESC=1, GLOBAL=2, EMB=3, RUN=4, HEAD=5, OUT=6, DRAIN=7;
    logic [21:0][31:0] total;
    logic [31:0] layer_count[11], basic_data;
    logic [6:0] inc[22];
    logic [32:0] total_sum[22], phase_sum;
    logic overflow, any_overflow, accept, layer_read_valid, lookup_layer, basic_valid;
    logic [31:0] layer_data;
    logic [4:0] phase_layer, effective_layer, complete_layers, index_layer;
    op_t phase_op, effective_op, index_op;
    logic in_layer, old_layer, switch_phase, mm_fire;
    logic [3:0] phase_index, old_index;
    logic [10:0] written;
    logic store;
    logic [9:0] store_addr;
    logic [31:0] store_data;
    logic [8:0] index_relative;

    assign mm_fire = cmd_state == RUN && mm_valid && mm_ready && !kill && !attn_end && !layer_end;
    assign switch_phase = mm_fire && (mm_layer != phase_layer || mm_op != phase_op);
    assign effective_layer = mm_fire ? mm_layer : phase_layer;
    assign effective_op = mm_fire ? mm_op : phase_op;
    assign old_layer = cmd_state == RUN && phase_layer < 30;
    assign in_layer = cmd_state == RUN && effective_layer < 30;
    assign phase_index = 4'(effective_op) - 4'd4;
    assign old_index = 4'(phase_op) - 4'd4;
    assign phase_sum = {1'b0,layer_count[phase_index]} + 33'd1;

    always_comb begin
        for (int idx = 0; idx < 22; ++idx) inc[idx] = '0;
        inc[0] = 1;
        if (!kill && cmd_state != DRAIN) begin
            if (array_event != 0) inc[5'(array_event)] = 1;
            inc[12] = 7'(w_full);
            inc[13] = 7'(drn_valid && !drn_ready);
        end
        inc[8] = rd_fire ? 7'(MEM_DW/8) : '0;
        inc[9] = wr_fire ? 7'(MEM_DW/8) : '0;
        inc[10] = 7'(!rd_fire && !wr_fire);
        inc[11] = 7'(rd_pending && !rd_fire);
        inc[14] = 7'(tok_out_valid && !tok_out_ready);
        inc[15] = 7'(cmd_state == DRAIN);
        inc[16] = 7'(cmd_state == DESC);
        inc[17] = 7'(cmd_state == GLOBAL);
        inc[18] = 7'(cmd_state == EMB);
        inc[19] = 7'(cmd_state == RUN && effective_layer == 31 && effective_op == OP_NORM_ATTN);
        inc[20] = 7'(cmd_state == HEAD || (cmd_state == RUN && effective_op == OP_HEAD));
        inc[21] = 7'(cmd_state == OUT);

        any_overflow = in_layer && phase_sum[32];
        for (int idx = 0; idx < 22; ++idx) begin
            total_sum[idx] = {1'b0,total[idx]} + 33'(inc[idx]);
            any_overflow |= total_sum[idx][32];
        end
    end

    assign store = st_busy && old_layer && (kill || attn_end || layer_end || switch_phase);
    assign store_addr = 10'd32 + {1'b0,phase_layer,phase_op};
    assign store_data = (kill || attn_end || layer_end)
        ? (phase_sum[32] ? 32'hffffffff : phase_sum[31:0]) : layer_count[old_index];

    assign accept = perf_req && !st_busy && !cmd_fire;
    assign index_relative = perf_index - 9'd32;
    assign index_layer = index_relative[8:4];
    assign index_op = op_t'(index_relative[3:0]);
    assign lookup_layer = perf_index >= 32 && index_op >= OP_NORM_ATTN && index_op <= OP_DOWN &&
        (index_layer < complete_layers || (index_layer == complete_layers && written[4'(index_op)-4'd4]));
    tinyllm_bram_sdp #(.WIDTH(32), .DEPTH(1024)) counts (
        .clk, .rst_n, .kill(1'b0), .wr_valid(store), .wr_addr(store_addr), .wr_data(store_data),
        .rd_valid(accept && lookup_layer), .rd_addr({1'b0,perf_index}),
        .out_valid(layer_read_valid), .out_data(layer_data)
    );
    assign perf_valid = rst_n && (basic_valid || layer_read_valid);
    assign perf_data = layer_read_valid ? layer_data : basic_data;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            basic_valid <= 1'b0;
            perf_overflow <= 1'b0;
        end else begin
            basic_valid <= accept && !lookup_layer;
            if (accept) begin
                perf_overflow <= overflow;
                if (!lookup_layer) basic_data <= perf_index < 22 ? total[perf_index[4:0]] : 32'b0;
            end
        end

        if (!rst_n || cmd_fire) begin
            for (int idx = 0; idx < 22; ++idx) total[idx] <= '0;
            for (int idx = 0; idx < 11; ++idx) layer_count[idx] <= '0;
            complete_layers <= '0;
            written <= '0;
            overflow <= 1'b0;
            phase_layer <= '0;
            phase_op <= OP_NORM_ATTN;
        end else if (st_busy) begin
            for (int idx = 0; idx < 22; ++idx)
                if (inc[idx] != 0)
                    total[idx] <= total_sum[idx][32] ? 32'hffffffff : total_sum[idx][31:0];
            if (any_overflow) overflow <= 1'b1;
            if (in_layer)
                layer_count[phase_index] <= phase_sum[32] ? 32'hffffffff : phase_sum[31:0];
            if (store) written[old_index] <= 1'b1;

            if (!kill) begin
                if (layer_end && old_layer) begin
                    complete_layers <= complete_layers + 1'b1;
                    phase_layer <= phase_layer == 29 ? 5'd31 : phase_layer + 1'b1;
                    phase_op <= OP_NORM_ATTN;
                    for (int idx = 0; idx < 11; ++idx) layer_count[idx] <= '0;
                    written <= '0;
                end else if (attn_end && old_layer) phase_op <= OP_NORM_FFN;
                else if (mm_fire) begin
                    phase_op <= mm_op;
                    phase_layer <= mm_layer;
                end
            end
        end
    end
endmodule
