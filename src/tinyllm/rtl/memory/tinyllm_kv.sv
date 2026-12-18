module tinyllm_kv #(
    parameter int KV_LAT = 1
) (
    input logic clk, rst_n, kill,
    input logic [9:0] start_prev, start_count,
    input logic collect_valid,
    output logic collect_ready,
    input tinyllm_pkg::drain_tag_t collect_tag,
    input logic [8:0] collect_mask,
    input logic [5:0] collect_dim,
    input logic [8:0][7:0] collect_data,
    output logic kv_done,
    input logic kv_rd_valid,
    input logic [14:0] kv_rd_addr,
    output logic kv_q_valid,
    output logic [2:0][511:0] kv_q_data
);
    import tinyllm_pkg::*;
    typedef enum logic [1:0] {EMPTY, FILL, FULL, DRAIN} half_state_t;
    logic [2:0] bank_used, bank_ready, bank_idle_after, kv_wr_valid;
    logic [2:0][14:0] kv_wr_addr;
    logic [2:0][63:0] kv_wr_mask;
    logic [2:0][511:0] kv_wr_data;
    logic [2:0][8:0] mask;
    logic [2:0][8:0][7:0] data;
    logic received_k, received_v, last_k, last_v, accept;
    logic [8:0] first;
    logic last_tile;

    assign first = 9'(start_prev) + collect_tag.token;
    assign collect_ready = &(bank_ready | ~bank_used);
    assign accept = collect_valid && collect_ready && !kill && rst_n;
    assign last_tile = collect_dim == 63 && (collect_tag.split ||
        (collect_tag.index == 2 && 10'(collect_tag.token) + 10'd9 >= start_count));
    assign last_k = accept && last_tile && collect_tag.op == OP_K;
    assign last_v = accept && last_tile && collect_tag.op == OP_V;
    assign kv_done = rst_n && !kill && (received_k || last_k) && (received_v || last_v)
                     && (&bank_idle_after);


    always_ff @(posedge clk) begin
        if (!rst_n || kill || kv_done) begin
            received_k <= 1'b0;
            received_v <= 1'b0;
        end else begin
            if (last_k) received_k <= 1'b1;
            if (last_v) received_v <= 1'b1;
        end
    end
    for (genvar bank = 0; bank < 3; ++bank) begin : g_bank
        half_state_t state[2];
        logic [1:0][4:0] layer;
        logic [1:0] is_v;
        logic [1:0][8:0] first_pos, token_mask;
        logic [63:0][7:0] tile[2][9];
        logic fill_slot, drain_slot, oldest, begin_drain, any_drain;
        logic wr_valid, wr_last, wr_block_hi;
        logic [5:0] drain_dim;
        logic [3:0] drain_token;
        logic [8:0] token_pos, end_pos;
        wire [8:0] row_pos[9];
        for (genvar r = 0; r < 9; ++r) assign row_pos[r] = first_pos[drain_slot] + 9'(r);
        logic crosses;
        logic [14:0] wr_addr;
        logic [63:0] wr_bytes;
        logic [511:0] wr_data;

        assign mask[bank] = collect_tag.split ? {6'b0,collect_mask[bank*3+:3]} : collect_mask;
        assign bank_used[bank] = (|mask[bank]) && (collect_tag.split || collect_tag.index == 8'(bank));
        for (genvar row = 0; row < 9; ++row) begin : g_row
            if (row < 3) begin
                assign data[bank][row] = collect_tag.split ? collect_data[bank*3+row] : collect_data[row];
            end else assign data[bank][row] = collect_data[row];
        end

        assign bank_ready[bank] = state[0] == EMPTY || state[1] == EMPTY
                                || state[0] == FILL || state[1] == FILL;
        assign fill_slot = state[1] == FILL || (state[0] != FILL && state[0] != EMPTY);
        assign any_drain = state[0] == DRAIN || state[1] == DRAIN;
        assign begin_drain = !any_drain && (state[0] == FULL || state[1] == FULL);
        assign wr_valid = any_drain && !kill && rst_n;

        always_comb begin
            token_pos = first_pos[drain_slot] + 9'(drain_token);
            end_pos = first_pos[drain_slot];
            for (int row = 1; row < 9; ++row)
                if (token_mask[drain_slot][row]) end_pos = first_pos[drain_slot] + 9'(row);
            crosses = first_pos[drain_slot][8:6] != end_pos[8:6];
            wr_data = '0;
            wr_bytes = '0;
            if (is_v[drain_slot]) begin
                wr_addr = {layer[drain_slot],1'b1,token_pos};
                wr_bytes = '1;
                wr_data = tile[drain_slot][drain_token];
                wr_last = token_pos == end_pos;
            end else begin
                wr_addr = {layer[drain_slot],1'b0,
                           wr_block_hi ? end_pos[8:6] : first_pos[drain_slot][8:6],drain_dim};
                for (int row = 0; row < 9; ++row) begin
                    if (token_mask[drain_slot][row] && row_pos[row][8:6] == wr_addr[8:6]) begin
                        wr_bytes[row_pos[row][5:0]] = 1'b1;
                        wr_data[8*row_pos[row][5:0]+:8] = tile[drain_slot][row][drain_dim];
                    end
                end
                wr_last = drain_dim == 63 && (!crosses || wr_block_hi);
            end
        end
        assign bank_idle_after[bank] = !(accept && bank_used[bank]) &&
            (state[0] == EMPTY || (state[0] == DRAIN && wr_last)) &&
            (state[1] == EMPTY || (state[1] == DRAIN && wr_last));

        always_ff @(posedge clk) begin
            if (!rst_n || kill) begin
                state[0] <= EMPTY;
                state[1] <= EMPTY;
                oldest <= 1'b0;
                drain_slot <= 1'b0;
                drain_dim <= '0;
                drain_token <= '0;
                wr_block_hi <= 1'b0;
            end else begin
                if (begin_drain) begin
                    drain_slot <= oldest;
                    state[oldest] <= DRAIN;
                    oldest <= !oldest;
                    drain_dim <= '0;
                    wr_block_hi <= 1'b0;
                    // The first valid row of a partial tile need not be row 0.
                    for (int row = 8; row >= 0; --row)
                        if (token_mask[oldest][row]) drain_token <= 4'(row);
                end
                if (accept && bank_used[bank]) begin
                    if (state[fill_slot] == EMPTY) begin
                        layer[fill_slot] <= collect_tag.layer;
                        is_v[fill_slot] <= collect_tag.op == OP_V;
                        first_pos[fill_slot] <= first;
                        token_mask[fill_slot] <= mask[bank];
                        state[fill_slot] <= FILL;
                    end
                    if (collect_dim == 63) begin
                        state[fill_slot] <= FULL;
                        if (state[!fill_slot] != FULL) oldest <= fill_slot;
                    end
                end
                if (wr_valid) begin
                    if (wr_last) state[drain_slot] <= EMPTY;
                    else if (is_v[drain_slot]) begin
                        for (int row = 8; row >= 0; --row)
                            if (row > int'(drain_token) && token_mask[drain_slot][row])
                                drain_token <= 4'(row);
                    end else begin
                        wr_block_hi <= crosses && !wr_block_hi;
                        if (!crosses || wr_block_hi) drain_dim <= drain_dim + 1'b1;
                    end
                end
            end
        end

        for (genvar h = 0; h < 2; ++h) begin : g_half
            for (genvar row = 0; row < 9; ++row) begin : g_row_data
                always_ff @(posedge clk)
                    if (accept && bank_used[bank] && fill_slot == 1'(h) && mask[bank][row])
                        tile[h][row][collect_dim] <= data[bank][row];
            end
        end

        assign kv_wr_valid[bank] = wr_valid;
        assign kv_wr_addr[bank] = wr_addr;
        assign kv_wr_mask[bank] = wr_bytes;
        assign kv_wr_data[bank] = wr_data;
    end

    tinyllm_kv_cache #(.KV_LAT(KV_LAT)) cache (
        .clk, .rst_n, .kill, .kv_wr_valid, .kv_wr_addr, .kv_wr_mask, .kv_wr_data,
        .kv_rd_valid, .kv_rd_addr, .kv_q_valid, .kv_q_data
    );
endmodule
