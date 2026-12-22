// Writes drained K and V columns into the KV cache.
// A K column already has the byte order of its K word and is written directly, one
// word per key block it touches. V needs a transpose: CHUNK dimensions of a tile are
// gathered per row, with row r delayed by r cycles, so the rows complete one per cycle
// and CHUNK >= ARR_ROWS always leaves time to write them before the next chunk ends.
module tinyllm_kv #(
    parameter int KV_LAT = tinyllm_pkg::KV_LAT,
    localparam int ROWS = tinyllm_pkg::ARR_ROWS, GROUPS = tinyllm_pkg::ARR_GROUPS,
    localparam int COLS = tinyllm_pkg::ARR_COLS
) (
    input logic clk, rst_n, kill,
    input logic [tinyllm_pkg::COUNT_W-1:0] start_prev, start_count,
    input logic collect_valid,
    output logic collect_ready,
    input tinyllm_pkg::drain_tag_t collect_tag,
    input logic [ROWS-1:0] collect_mask,
    input logic [tinyllm_pkg::COL_W-1:0] collect_dim,
    input logic [ROWS-1:0][7:0] collect_data,
    output logic kv_done,
    input logic kv_rd_valid,
    input logic [tinyllm_pkg::KV_ADDR_W-1:0] kv_rd_addr,
    output logic kv_q_valid,
    output logic [GROUPS-1:0][8*COLS-1:0] kv_q_data
);
    import tinyllm_pkg::*;
    localparam int CHUNK = 2**$clog2(ROWS);
    localparam int CW = $clog2(CHUNK);
    localparam int PARTS = COLS / CHUNK;
    localparam int PW = COL_W - CW;
    localparam int GROUP_W = $clog2(GROUPS);
    localparam int RW = $clog2(ARR_GROUP_ROWS);

    logic start, advance, entry_valid;
    drain_tag_t tag;
    logic [ROWS-1:0] mask;
    logic [COL_W-1:0] dim;
    logic [ROWS-1:0][7:0] data;
    logic [TOKEN_W-1:0] first;
    logic is_k, last_tile, received_k, received_v;

    // The entry register isolates the drain path from the write path.
    assign start = collect_valid && collect_ready;
    assign collect_ready = !entry_valid || advance;
    assign is_k = tag.op == OP_K;
    assign last_tile = &dim && (tag.split || (int'(tag.index) == MAX_KV_HEADS-1 &&
                       (COUNT_W+1)'(tag.token) + (COUNT_W+1)'(ROWS) >= (COUNT_W+1)'(start_count)));
    always_ff @(posedge clk) begin
        if (!rst_n || kill) entry_valid <= 1'b0;
        else if (collect_ready) entry_valid <= collect_valid;
        if (start) begin
            tag <= collect_tag;
            mask <= collect_mask;
            dim <= collect_dim;
            data <= collect_data;
            first <= TOKEN_W'(start_prev) + collect_tag.token;
        end
    end

    // K: rotate row m to byte lane (first + m) mod CHUNK. Lanes below the first
    // position have wrapped into the next part of the word, or the next key block.
    logic [CHUNK-1:0][7:0] k_lane, k_data;
    logic [CHUNK-1:0] lane_mask, wrap, k_mask, k_wrap;
    logic k_valid, k_low, k_high, k_second, k_pick_high, k_stall, k_split, v_busy;
    logic [GROUPS-1:0] k_banks;
    logic [LAYER_W-1:0] k_layer;
    logic [TOKEN_W-1:0] k_first;
    logic [COL_W-1:0] k_dim;
    logic [ROWS-1:0] row_mask;
    logic top_part;
    assign row_mask = tag.split ? ROWS'(mask[ARR_GROUP_ROWS-1:0]) : mask;
    assign top_part = &first[COL_W-1:CW];
    assign wrap = ~({CHUNK{1'b1}} << first[CW-1:0]);
    for (genvar n = 0; n < CHUNK; ++n) begin : g_lane
        logic [CW-1:0] row;
        assign row = CW'(n) - first[CW-1:0];
        assign k_lane[n] = CHUNK == ROWS || row < CW'(ROWS) ? data[row] : 'x;
        assign lane_mask[n] = (CHUNK == ROWS || row < CW'(ROWS)) && row_mask[row];
    end
    assign k_pick_high = k_second || !k_low;
    assign k_stall = k_valid && (v_busy || (k_low && k_high && !k_second));
    assign advance = !k_stall;
    always_ff @(posedge clk) begin
        if (!rst_n || kill) begin
            k_valid <= 1'b0;
            k_second <= 1'b0;
        end else begin
            if (advance) k_valid <= entry_valid && is_k;
            k_second <= k_valid && !v_busy && k_low && k_high && !k_second;
        end
        if (advance && entry_valid && is_k) begin
            k_data <= k_lane;
            k_mask <= lane_mask;
            k_wrap <= wrap;
            k_low <= |(lane_mask & ~(wrap & {CHUNK{top_part}}));
            k_high <= top_part && |(lane_mask & wrap);
            k_split <= tag.split;
            k_layer <= tag.layer;
            k_first <= first;
            k_dim <= dim;
            for (int g = 0; g < GROUPS; ++g)
                k_banks[g] <= tag.split ? |mask[g*ARR_GROUP_ROWS+:ARR_GROUP_ROWS] : tag.index == TILE_W'(g);
        end
    end

    // V: row r of the chunk completes r cycles after row 0 and is written in that order.
    logic take_v, chunk_end;
    logic [ROWS-1:0] row_valid, v_rows;
    logic [ROWS-1:0][CW-1:0] row_dim;
    logic [ROWS-2:0][CW-1:0] dim_skew;
    logic [ROWS-1:0][7:0] row_data;
    logic [ROWS-1:0][CHUNK-1:0][7:0] chunk;
    logic v_split;
    logic [ROW_W-1:0] v_row;
    logic [RW-1:0] v_token;
    logic [GROUP_W-1:0] v_group;
    logic [LAYER_W-1:0] v_layer;
    logic [TOKEN_W-1:0] v_first, v_pos;
    logic [PW-1:0] v_part;
    assign take_v = entry_valid && advance && !is_k;
    assign chunk_end = take_v && &dim[CW-1:0];
    assign v_busy = |v_rows;
    always_ff @(posedge clk) dim_skew <= ($bits(dim_skew))'({dim_skew,dim[CW-1:0]});
    assign row_dim = {dim_skew,dim[CW-1:0]};
    for (genvar r = 0; r < ROWS; ++r) begin : g_row
        if (r == 0) begin : g_direct
            assign row_valid[r] = take_v && mask[r];
            assign row_data[r] = data[r];
        end else begin : g_skew
            logic [r-1:0] valid_skew;
            logic [r-1:0][7:0] data_skew;
            always_ff @(posedge clk) begin
                valid_skew <= !rst_n || kill ? '0 : r'({valid_skew,take_v && mask[r]});
                data_skew <= (8*r)'({data_skew,data[r]});
            end
            assign row_valid[r] = valid_skew[r-1];
            assign row_data[r] = data_skew[r-1];
        end
        for (genvar c = 0; c < CHUNK; ++c) begin : g_byte
            always_ff @(posedge clk)
                if (row_valid[r] && row_dim[r] == CW'(c)) chunk[r][c] <= row_data[r];
        end
    end
    always_ff @(posedge clk) begin
        if (!rst_n || kill) v_rows <= '0;
        else v_rows <= chunk_end ? mask : v_rows >> 1;
        if (chunk_end) begin
            v_split <= tag.split;
            v_layer <= tag.layer;
            v_part <= dim[COL_W-1:CW];
            v_first <= first;
            v_pos <= first;
            v_row <= '0;
            v_token <= '0;
            v_group <= tag.split ? '0 : GROUP_W'(tag.index);
        end else if (v_busy) begin
            v_row <= v_row + 1'b1;
            v_pos <= v_pos + 1'b1;
            if (v_split) begin
                v_token <= v_token + 1'b1;
                if (v_token == RW'(ARR_GROUP_ROWS-1)) begin
                    v_token <= '0;
                    v_pos <= v_first;
                    v_group <= v_group + 1'b1;
                end
            end
        end
    end

    // One write register serves both paths. Address and byte mask are common to the
    // banks: rows of a split entry hold the same tokens in every group.
    logic [GROUPS-1:0] kv_wr_valid;
    logic [GROUPS-1:0][KV_ADDR_W-1:0] kv_wr_addr;
    logic [GROUPS-1:0][COLS-1:0] kv_wr_mask;
    logic [GROUPS-1:0][8*COLS-1:0] kv_wr_data;
    logic [KV_ADDR_W-1:0] wr_addr;
    logic [COLS-1:0] wr_mask;
    logic [TOKEN_W-COL_W-1:0] k_block;
    logic [PW-1:0] k_part;
    assign k_block = k_first[TOKEN_W-1:COL_W] + (TOKEN_W-COL_W)'(k_pick_high);
    assign k_part = k_first[COL_W-1:CW];
    always_ff @(posedge clk) begin
        kv_wr_valid <= !rst_n || kill ? '0 : v_busy ? GROUPS'(v_rows[0]) << v_group :
                       k_valid && (k_low || k_high) ? k_banks : '0;
        if (v_rows[0]) begin
            wr_addr <= {v_layer,1'b1,v_pos};
            for (int p = 0; p < PARTS; ++p) wr_mask[p*CHUNK+:CHUNK] <= {CHUNK{v_part == PW'(p)}};
        end else if (k_valid) begin
            wr_addr <= {k_layer,1'b0,k_block,k_dim};
            for (int p = 0; p < PARTS; ++p)
                for (int n = 0; n < CHUNK; ++n)
                    wr_mask[p*CHUNK+n] <= k_mask[n] && (k_wrap[n] && &k_part) == k_pick_high &&
                                          PW'(p) == k_part + PW'(k_wrap[n]);
        end
    end
    for (genvar g = 0; g < GROUPS; ++g) begin : g_bank
        logic [CHUNK-1:0][7:0] wr_data;
        for (genvar n = 0; n < CHUNK; ++n) begin : g_byte
            always_ff @(posedge clk) begin
                if (v_rows[0]) wr_data[n] <= chunk[v_row][n];
                else if (k_valid)
                    wr_data[n] <= k_data[k_split ? CW'(n + g*ARR_GROUP_ROWS) : CW'(n)];
            end
        end
        assign kv_wr_addr[g] = wr_addr;
        assign kv_wr_mask[g] = wr_mask;
        assign kv_wr_data[g] = {PARTS{wr_data}};
    end

    // Both final entries have left the entry register and nothing follows the current write.
    assign kv_done = |kv_wr_valid && received_k && received_v && !k_valid && !v_busy;
    always_ff @(posedge clk) begin
        if (!rst_n || kill || kv_done) begin
            received_k <= 1'b0;
            received_v <= 1'b0;
        end else if (entry_valid && advance && last_tile) begin
            if (is_k) received_k <= 1'b1;
            else received_v <= 1'b1;
        end
    end

    tinyllm_kv_cache #(.KV_LAT(KV_LAT)) cache (
        .clk, .rst_n, .kill, .kv_wr_valid, .kv_wr_addr, .kv_wr_mask, .kv_wr_data,
        .kv_rd_valid, .kv_rd_addr, .kv_q_valid, .kv_q_data
    );
endmodule
