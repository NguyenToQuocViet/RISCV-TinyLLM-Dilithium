// W stream: request order, page addresses and the occupancy of the W buffer.
module tinyllm_dma_weights #(
    parameter int MEM_AW = 31,
    localparam int LAYER_W = tinyllm_pkg::LAYER_W, KLEN_W = tinyllm_pkg::KLEN_W,
    localparam int COUNT_W = tinyllm_pkg::COUNT_W, SPAN_W = tinyllm_pkg::SPAN_W,
    localparam int GROUPS = tinyllm_pkg::ARR_GROUPS, OFFSET_W = tinyllm_pkg::DMA_OFFSET_W,
    localparam int LANE_WORDS = tinyllm_pkg::PREFETCH_BYTES / 64 / GROUPS, POS_W = $clog2(LANE_WORDS)
) (
    input logic clk, rst_n, start_valid, kill, run_enable,
    input tinyllm_pkg::model_params_t model,
    input logic [SPAN_W-1:0] lm_rounds,
    input logic [COUNT_W-1:0] token_count,
    input logic [MEM_AW-1:0] head_base,
    output logic lookup_valid,
    output logic [LAYER_W+2:0] lookup_u,
    input logic lookup_ready, page_valid,
    input logic [MEM_AW-1:0] page_addr,
    output logic eligible, wait_space, issued_all,
    output logic [MEM_AW-1:0] req_addr,
    output logic [OFFSET_W-1:0] req_offset,
    output logic [1:0] req_bank,
    input logic select_req,
    input logic weight_valid,
    input logic [1:0] weight_lane,
    output logic w_split,
    output logic [GROUPS-1:0] w_present,
    input logic w_take, w_repeat, w_last_use,
    input logic [KLEN_W-1:0] w_k_len,
    output logic [GROUPS-1:0] w_rd_en,
    output logic [GROUPS-1:0][POS_W-1:0] w_rd_pos
);
    import tinyllm_pkg::*;
    localparam logic [2:0] Q=0, K=1, V=2, O=3, GATE=4, UP=5, DOWN=6;
    localparam int REQ_WORDS = PAGE_BYTES / 64;
    localparam int SLOTS = LANE_WORDS / REQ_WORDS;
    localparam int SLOT_W = $clog2(SLOTS);
    localparam int RING_WORDS = GROUPS * LANE_WORDS;
    localparam int RING_W = $clog2(RING_WORDS + 1);
    localparam int PAGE_W = $clog2(HEAD_PAGES + 1);

    logic prefill, large_prefill;
    logic [LAYER_W-1:0] layer, next_layer, last_layer;
    logic [2:0] kind, next_kind;
    logic [6:0] base_valid;
    (* ram_style = "distributed" *) logic [MEM_AW-1:12] base_page[8];
    logic have_base, have_next, lookup_pending, is_head, split_next, change_mode, prepared;
    logic [TILE_W-1:0] tile, tile_last;
    logic [PAIR_W-1:0] tiles, hidden_tiles, ffn_tiles, chunk, stride;
    logic [1:0] group_id;
    logic group_end, chunk_end, tile_end, final_request;
    logic [PAGE_W-1:0] tile_page, group_page, next_page;

    logic [GROUPS-1:0][POS_W:0] split_present;
    logic [SLOT_W:0] slots_held;
    logic [SLOT_W-1:0] write_slot;
    logic [POS_W-1:0] split_pos;
    logic [GROUPS-2:0] delayed_en;
    logic [GROUPS-2:0][POS_W-1:0] delayed_pos;
    logic split_take, common_take, reserve_slot, release_slot, take_word;
    logic [RING_W-1:0] common_held, common_present, common_base, common_write, common_read;
    logic [RING_W-1:0] common_read_next;
    logic [KLEN_W-1:0] common_k;
    logic space;

    // One W tile takes one page per 64 input channels, which is also the
    // distance between two tiles (DR-01-10).
    assign hidden_tiles = PAIR_W'(model.hidden >> 6);
    assign ffn_tiles = PAIR_W'(model.ffn >> 6);
    assign stride = !is_head && kind == DOWN ? ffn_tiles : hidden_tiles;

    always_comb begin
        next_layer = layer;
        case (kind)
            Q: next_kind = layer == last_layer && prefill ? O : K;
            K: next_kind = V;
            V: next_kind = layer == last_layer && prefill ? Q : O;
            O: next_kind = GATE;
            GATE: next_kind = UP;
            UP: next_kind = tile_end ? DOWN : GATE;
            default: begin
                next_layer = layer + 1'b1;
                next_kind = next_layer == last_layer && prefill ? K : Q;
            end
        endcase
    end

    // A base is dropped with the last request of its item, so a valid base
    // always belongs to the next use of that kind.
    assign last_layer = model.layers - 1'b1;
    assign is_head = layer == model.layers;
    assign have_base = base_valid[kind];
    assign have_next = base_valid[next_kind];
    assign split_next = !large_prefill || is_head ||
        (layer == last_layer && kind != K && kind != V);
    assign change_mode = run_enable && split_next && !w_split;
    always_comb begin
        case (kind)
            Q: tiles = PAIR_W'(model.heads);
            K,V: tiles = PAIR_W'(model.kv_heads);
            GATE,UP: tiles = ffn_tiles;
            default: tiles = hidden_tiles;
        endcase
    end
    assign group_end = !split_next || group_id == 2'(GROUPS - 1);
    assign chunk_end = chunk == stride - 1'b1 && group_end;
    assign tile_end = tile == tile_last;
    assign final_request = is_head && tile_end && chunk_end;
    assign next_page = tile_page + group_page + PAGE_W'(stride);

    assign reserve_slot = select_req && w_split && group_id == 0;
    assign release_slot = w_split && delayed_en[GROUPS-2] && (&delayed_pos[GROUPS-2][5:0]);
    assign space = w_split ? group_id != 0 || !slots_held[SLOT_W]
                           : common_held <= RING_W'(RING_WORDS - REQ_WORDS);
    assign eligible = prepared && space;
    assign wait_space = run_enable && !issued_all && (is_head || have_base)
                       && !change_mode && w_split && !space;
    assign req_offset = w_split ? OFFSET_W'({write_slot,12'b0}) : OFFSET_W'({common_write,6'b0});
    assign req_bank = w_split ? group_id : common_write[POS_W+:2];

    assign split_take = w_take && w_split;
    assign common_take = w_take && !w_split;
    assign common_read_next = common_read == RING_W'(RING_WORDS - 1) ? '0 : common_read + 1'b1;
    assign take_word = common_take && !w_repeat;
    always_comb begin
        w_rd_en = '0;
        w_rd_pos = '0;
        if (w_split) begin
            w_rd_en = {delayed_en,split_take};
            w_rd_pos = {delayed_pos,split_pos};
        end else begin
            for (int g = 0; g < GROUPS; ++g) begin
                w_rd_en[g] = common_take && common_read[POS_W+:2] == 2'(g);
                w_rd_pos[g] = common_read[POS_W-1:0];
            end
        end
    end

    // Occupancy after this edge, tested without waiting for the adder.
    function automatic logic occupied_next(input logic [RING_W-1:0] words, input logic put, take);
        return put || words > 1 || (words == 1 && !take);
    endfunction

    always_ff @(posedge clk) begin
        if (!rst_n || start_valid || kill) begin
            prefill <= token_count > 1;
            large_prefill <= token_count > COUNT_W'(ARR_GROUP_ROWS);
            layer <= '0;
            kind <= Q;
            tile <= '0;
            chunk <= '0;
            group_id <= '0;
            tile_page <= '0;
            group_page <= '0;
            prepared <= 1'b0;
            issued_all <= 1'b0;
            base_valid <= '0;
            lookup_valid <= 1'b0;
            lookup_pending <= 1'b0;
            w_split <= token_count <= COUNT_W'(ARR_GROUP_ROWS);
            w_present <= '0;
            slots_held <= '0;
            write_slot <= '0;
            split_pos <= '0;
            split_present <= '0;
            delayed_en <= '0;
            common_held <= '0;
            common_present <= '0;
            common_base <= '0;
            common_read <= '0;
            common_k <= '0;
            common_write <= '0;
        end else begin
            if (run_enable && !lookup_pending && !is_head &&
                    (!have_base || (!have_next && next_layer < model.layers))) begin
                lookup_valid <= 1'b1;
                lookup_pending <= 1'b1;
                lookup_u <= have_base ? {next_layer,next_kind} : {layer,kind};
            end
            if (lookup_valid && lookup_ready) lookup_valid <= 1'b0;
            if (page_valid) begin
                lookup_pending <= 1'b0;
                base_valid[lookup_u[2:0]] <= 1'b1;
            end

            // The cycle after a selection turns the new position into an address.
            // The arbiter cannot select again before that.
            prepared <= run_enable && !issued_all && !select_req && !change_mode && (is_head || have_base);
            if (select_req) begin
                group_id <= group_end ? '0 : group_id + 1'b1;
                group_page <= group_end ? '0 : group_page + PAGE_W'(stride);
                if (group_end) chunk <= chunk_end ? '0 : chunk + 1'b1;
                if (chunk_end) begin
                    if (tile_end && !is_head) base_valid[kind] <= 1'b0;
                    if (kind == GATE && !is_head) kind <= UP;
                    else if (!tile_end) begin
                        if (kind == UP && !is_head) kind <= GATE;
                        tile <= tile + 1'b1;
                        tile_page <= next_page;
                    end else if (final_request) issued_all <= 1'b1;
                    else begin
                        kind <= next_kind;
                        layer <= next_layer;
                        tile <= '0;
                        tile_page <= '0;
                    end
                end
            end

            delayed_en <= {delayed_en[GROUPS-3:0],split_take};
            if (change_mode && common_held == 0) begin
                w_split <= 1'b1;
                w_present <= '0;
                split_pos <= '0;
                write_slot <= '0;
                slots_held <= '0;
                split_present <= '0;
            end else if (w_split) begin
                slots_held <= slots_held + (SLOT_W+1)'(reserve_slot) - (SLOT_W+1)'(release_slot);
                if (select_req && group_end) write_slot <= write_slot + 1'b1;
                if (split_take) split_pos <= split_pos + 1'b1;
                for (int g = 0; g < GROUPS; ++g) begin
                    split_present[g] <= split_present[g] + (POS_W+1)'(weight_valid && weight_lane == 2'(g))
                                                         - (POS_W+1)'(split_take);
                    w_present[g] <= occupied_next(RING_W'(split_present[g]),
                                                  weight_valid && weight_lane == 2'(g), split_take);
                end
            end else begin
                common_held <= common_held + (select_req ? RING_W'(REQ_WORDS) : '0)
                    - (common_take && w_last_use ? RING_W'(w_k_len) : '0);
                common_present <= common_present + RING_W'(weight_valid) - RING_W'(take_word);
                w_present[0] <= occupied_next(common_present, weight_valid, take_word);
                if (select_req) common_write <= common_write == RING_W'(RING_WORDS - REQ_WORDS)
                                              ? '0 : common_write + RING_W'(REQ_WORDS);
                if (common_take) begin
                    // A pass ends one word before the next tile starts.
                    common_k <= common_k == w_k_len - 1'b1 ? '0 : common_k + 1'b1;
                    common_read <= common_k == w_k_len - 1'b1 && !w_last_use ? common_base : common_read_next;
                    if (w_last_use) common_base <= common_read_next;
                end
            end
        end

        if (page_valid) base_page[lookup_u[2:0]] <= page_addr[MEM_AW-1:12];
        if (!prepared) begin
            req_addr <= {(is_head ? head_base[MEM_AW-1:12] : base_page[kind]) +
                         (MEM_AW-12)'(tile_page) + (MEM_AW-12)'(group_page) + (MEM_AW-12)'(chunk), 12'b0};
            tile_last <= is_head ? TILE_W'(lm_rounds - 1'b1)
                                 : TILE_W'((split_next ? 32'(tiles) / GROUPS : 32'(tiles)) - 1);
        end
        if (split_take) delayed_pos[0] <= split_pos;
        for (int g = 1; g < GROUPS-1; ++g)
            if (delayed_en[g-1]) delayed_pos[g] <= delayed_pos[g-1];
    end
endmodule
