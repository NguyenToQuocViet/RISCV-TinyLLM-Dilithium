module tinyllm_perf #(
    parameter int MEM_DW = 512,
    localparam int LAYER_W = tinyllm_pkg::LAYER_W, PERF_W = tinyllm_pkg::PERF_W
) (
    input logic clk, rst_n, cmd_fire, st_busy, kill,
    input logic [3:0] cmd_state,
    input logic mm_valid, mm_ready,
    input logic [LAYER_W-1:0] mm_layer,
    input tinyllm_pkg::op_t mm_op,
    input logic layer_end, attn_end,
    input logic [2:0] array_event,
    input logic drn_valid, drn_ready,
    input logic rd_fire, wr_fire, rd_pending, w_full,
    input logic tok_out_valid, tok_out_ready,
    input logic perf_req,
    input logic [PERF_W-1:0] perf_index,
    output logic perf_valid,
    output logic [31:0] perf_data,
    output logic perf_overflow
);
    import tinyllm_pkg::*;
    localparam logic [3:0] DESC=1, GLOBAL=2, EMB=3, RUN=4, HEAD=5, OUT=6, DRAIN=7;
    localparam int TOTALS = 22, PHASES = 11;
    localparam logic [LAYER_W-1:0] NO_LAYER = '1;

    // The counters observe the core one cycle late, from registers.
    typedef struct packed {
        logic clear, busy, kill, mm_fire, layer_end, attn_end;
        logic [3:0] state;
        logic [LAYER_W-1:0] mm_layer;
        op_t mm_op;
        logic [2:0] array_event;
        logic w_full, drn_block, rd_fire, wr_fire, rd_pending, out_wait;
    } event_t;
    event_t ev;

    logic [TOTALS-1:0][31:0] total;
    logic [TOTALS-1:0] carry, saturated, full;
    logic [6:0] inc[TOTALS];
    logic [31:0] basic_data, layer_data;
    logic basic_valid, layer_read_valid, lookup_layer, query;
    logic [PERF_W-1:0] index, index_relative;
    logic [LAYER_W-1:0] index_layer, complete_layers;
    op_t index_op;

    // Only the running phase counts in registers. The other phases of the
    // layer keep their subtotal in a small RAM that is valid where written.
    (* ram_style = "distributed" *) logic [31:0] subtotal[16];
    logic [31:0] phase_count, resumed, store_data;
    logic [32:0] phase_sum;
    logic [LAYER_W-1:0] phase_layer;
    op_t phase_op, effective_op;
    logic [PHASES-1:0] written;
    logic phase_overflow, running, in_layer, phase_end, switch_phase, store;

    function automatic logic [3:0] slot(input op_t op);
        return 4'(op) - 4'(OP_NORM_ATTN);
    endfunction

    assign running = ev.busy && ev.state == RUN;
    assign in_layer = running && phase_layer != NO_LAYER;
    assign phase_end = ev.kill || ev.attn_end || ev.layer_end;
    assign switch_phase = running && ev.mm_fire && !phase_end
                        && (ev.mm_layer != phase_layer || ev.mm_op != phase_op);
    assign effective_op = running && ev.mm_fire && !phase_end ? ev.mm_op : phase_op;

    assign phase_sum = {1'b0,phase_count} + 33'd1;
    assign store = in_layer && (phase_end || switch_phase);
    assign store_data = !phase_end ? phase_count : phase_sum[32] ? '1 : phase_sum[31:0];
    assign resumed = written[slot(ev.mm_op)] ? subtotal[slot(ev.mm_op)] : '0;

    always_comb begin
        for (int idx = 0; idx < TOTALS; ++idx) inc[idx] = '0;
        inc[0] = 1;
        if (!ev.kill && ev.state != DRAIN) begin
            for (int idx = 1; idx < 8; ++idx) inc[idx] = 7'(ev.array_event == 3'(idx));
            inc[12] = 7'(ev.w_full);
            inc[13] = 7'(ev.drn_block);
        end
        inc[8] = ev.rd_fire ? 7'(MEM_DW/8) : '0;
        inc[9] = ev.wr_fire ? 7'(MEM_DW/8) : '0;
        inc[10] = 7'(!ev.rd_fire && !ev.wr_fire);
        inc[11] = 7'(ev.rd_pending && !ev.rd_fire);
        inc[14] = 7'(ev.out_wait);
        inc[15] = 7'(ev.state == DRAIN);
        inc[16] = 7'(ev.state == DESC);
        inc[17] = 7'(ev.state == GLOBAL);
        inc[18] = 7'(ev.state == EMB);
        inc[19] = 7'(ev.state == RUN && phase_layer == NO_LAYER && effective_op == OP_NORM_ATTN);
        inc[20] = 7'(ev.state == HEAD || (ev.state == RUN && effective_op == OP_HEAD));
        inc[21] = 7'(ev.state == OUT);
    end

    assign full = saturated | carry;
    assign index_relative = index - PERF_W'(32);
    assign index_layer = LAYER_W'(index_relative >> 4);
    assign index_op = op_t'(index_relative[3:0]);
    assign lookup_layer = index >= 32 && index_op >= OP_NORM_ATTN && index_op <= OP_DOWN &&
        (index_layer < complete_layers || (index_layer == complete_layers && written[slot(index_op)]));
    tinyllm_bram_sdp #(.WIDTH(32), .DEPTH(2**(LAYER_W+4))) counts (
        .clk, .rst_n, .kill(1'b0), .wr_valid(store), .wr_addr({phase_layer,phase_op}), .wr_data(store_data),
        .rd_valid(query && lookup_layer), .rd_addr({index_layer,index_op}),
        .out_valid(layer_read_valid), .out_data(layer_data)
    );
    assign perf_valid = rst_n && (basic_valid || layer_read_valid);
    assign perf_data = layer_read_valid ? layer_data : basic_data;

    always_ff @(posedge clk) begin
        ev <= '{clear: cmd_fire, busy: st_busy, kill: kill, mm_fire: mm_valid && mm_ready,
                layer_end: layer_end, attn_end: attn_end, state: cmd_state, mm_layer: mm_layer,
                mm_op: mm_op, array_event: array_event, w_full: w_full,
                drn_block: drn_valid && !drn_ready, rd_fire: rd_fire, wr_fire: wr_fire,
                rd_pending: rd_pending, out_wait: tok_out_valid && !tok_out_ready};

        if (!rst_n) begin
            ev.busy <= 1'b0;  // the last cycle before a reset must not count after it
            query <= 1'b0;
            basic_valid <= 1'b0;
            perf_overflow <= 1'b0;
        end else begin
            // The last event of a command reaches its counter before the read.
            query <= perf_req && !st_busy && !cmd_fire;
            basic_valid <= query && !lookup_layer;
            if (query) perf_overflow <= (|full) || phase_overflow;
        end
        if (perf_req) index <= perf_index;
        if (query && !lookup_layer)
            basic_data <= index >= PERF_W'(TOTALS) ? '0 : full[index[4:0]] ? '1 : total[index[4:0]];

        if (!rst_n || ev.clear) begin
            total <= '0;
            carry <= '0;
            saturated <= '0;
            phase_count <= '0;
            complete_layers <= '0;
            written <= '0;
            phase_overflow <= 1'b0;
            phase_layer <= '0;
            phase_op <= OP_NORM_ATTN;
        end else begin
            saturated <= full;
            carry <= '0;
            if (ev.busy)
                for (int idx = 0; idx < TOTALS; ++idx)
                    if (inc[idx] != 0) {carry[idx],total[idx]} <= {1'b0,total[idx]} + 33'(inc[idx]);
            if (in_layer) begin
                if (phase_sum[32]) phase_overflow <= 1'b1;
                if (phase_end) phase_count <= '0;
                else if (switch_phase) phase_count <= resumed == '1 ? '1 : resumed + 1'b1;
                else phase_count <= phase_sum[32] ? '1 : phase_sum[31:0];
            end
            if (store) written[slot(phase_op)] <= 1'b1;

            if (running && !ev.kill) begin
                if (ev.layer_end && in_layer) begin
                    complete_layers <= complete_layers + 1'b1;
                    phase_layer <= phase_layer == LAYER_W'(MAX_LAYERS - 1) ? NO_LAYER : phase_layer + 1'b1;
                    phase_op <= OP_NORM_ATTN;
                    written <= '0;
                end else if (ev.attn_end && in_layer) phase_op <= OP_NORM_FFN;
                else if (switch_phase) begin
                    phase_op <= ev.mm_op;
                    phase_layer <= ev.mm_layer;
                end
            end
        end
        if (store) subtotal[slot(phase_op)] <= store_data;
    end
endmodule
