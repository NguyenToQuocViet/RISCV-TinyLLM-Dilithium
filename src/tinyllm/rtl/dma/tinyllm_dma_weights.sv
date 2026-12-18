module tinyllm_dma_weights #(
    parameter int MEM_AW = 31
) (
    input logic clk, rst_n, start_valid, kill, run_enable,
    input tinyllm_pkg::model_params_t model,
    input logic [9:0] token_count,
    input logic [MEM_AW-1:0] head_base,
    output logic lookup_valid,
    output logic [7:0] lookup_u,
    input logic lookup_ready, page_valid,
    input logic [MEM_AW-1:0] page_addr,
    output logic eligible, wait_space, issued_all,
    output logic [MEM_AW-1:0] req_addr,
    output logic [17:0] req_offset,
    output logic [1:0] req_bank,
    input logic select_req,
    input logic weight_valid,
    input logic [1:0] weight_lane,
    output logic w_split,
    output logic [2:0] w_present,
    input logic w_take, w_repeat, w_last_use,
    input logic [10:0] w_k_len,
    output logic [2:0] w_rd_en,
    output logic [2:0][9:0] w_rd_pos
);
    localparam logic [2:0] Q=0, K=1, V=2, O=3, GATE=4, UP=5, DOWN=6;
    logic prefill, large_prefill;
    logic [4:0] layer, next_layer;
    logic [2:0] kind, next_kind;
    logic [7:0] u, next_u, lookup_pending_u;
    logic [6:0] base_valid;
    logic [6:0][4:0] base_layer;
    logic [6:0][MEM_AW-1:0] base_addr;
    logic have_base, have_next, lookup_pending, is_head, split_next, change_mode;
    logic [8:0] tile, tile_last;
    logic [9:0] tiles;
    logic [4:0] last_layer;
    assign last_layer = model.layers - 5'd1;
    logic [4:0] chunk, chunks_per_tile;
    logic [1:0] group_id;
    logic group_end, chunk_end, tile_end, final_request;
    logic [12:0] ddr_page;
    logic [9:0] physical_tile;

    logic [2:0][10:0] split_present;
    logic [4:0] slots_held;
    logic [3:0] write_slot;
    logic [9:0] split_pos;
    logic [1:0] delayed_en;
    logic [1:0][9:0] delayed_pos;
    logic split_take, common_take, reserve_slot, release_slot;
    logic [11:0] common_held, common_present, common_base, common_write, common_read;
    logic [10:0] common_k;
    logic [12:0] common_sum, common_next_base;
    logic space;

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

    assign is_head = layer == model.layers;
    assign u = {layer,kind};
    assign next_u = {next_layer,next_kind};
    assign have_base = base_valid[kind] && base_layer[kind] == layer;
    assign have_next = base_valid[next_kind] && base_layer[next_kind] == next_layer;
    assign lookup_valid = run_enable && !lookup_pending && !is_head &&
        (!have_base || (!have_next && next_layer < model.layers));
    assign lookup_u = have_base ? next_u : u;

    assign split_next = !large_prefill || is_head ||
        (layer == last_layer && kind != K && kind != V);
    assign change_mode = run_enable && split_next && !w_split;
    // Each 64-column W tile consumes one page per 64 input channels.
    assign chunks_per_tile = !is_head && kind == DOWN ? model.ffn[10:6] : {1'b0,model.hidden[9:6]};
    always_comb begin
        case (kind)
            Q: tiles = 10'(model.heads);
            K,V: tiles = 10'(model.kv_heads);
            GATE,UP: tiles = 10'(model.ffn[10:6]);
            default: tiles = 10'(model.hidden[9:6]);
        endcase
        if (is_head) tiles = model.vocab[15:6];
        tile_last = 9'(split_next ? tiles / 10'd3 : tiles) - 9'd1;
    end
    assign group_end = !split_next || group_id == 2;
    assign chunk_end = chunk == chunks_per_tile - 1'b1 && group_end;
    assign tile_end = tile == tile_last;
    assign final_request = is_head && tile_end && chunk_end;
    assign physical_tile = split_next ? (10'(tile) << 1) + 10'(tile) + 10'(group_id) : 10'(tile);
    // Physical strides are fixed by the validated image format (DR-01-10).
    assign ddr_page = (kind == DOWN && !is_head)
                    ? (13'(physical_tile) << 4) + (13'(physical_tile) << 3) + 13'(chunk)
                    : (13'(physical_tile) << 3) + 13'(physical_tile) + 13'(chunk);
    assign req_addr = (is_head ? head_base : base_addr[kind]) + MEM_AW'({ddr_page,12'b0});

    assign reserve_slot = select_req && w_split && group_id == 0;
    assign release_slot = w_split && delayed_en[1] && delayed_pos[1][5:0] == 63;
    assign space = w_split ? (group_id != 0 || slots_held < 16) : common_held <= 3072-64;
    assign eligible = run_enable && !issued_all && (is_head || have_base)
                     && !change_mode && space;
    assign wait_space = run_enable && !issued_all && (is_head || have_base)
                       && !change_mode && w_split && !space;
    assign req_offset = w_split ? {2'b0,write_slot,12'b0} : {common_write,6'b0};
    assign req_bank = w_split ? group_id : common_write[11:10];

    assign split_take = w_take && w_split;
    assign common_take = w_take && !w_split;
    assign common_sum = 13'(common_base) + 13'(common_k);
    assign common_read = 12'(common_sum >= 3072 ? common_sum - 13'd3072 : common_sum);
    assign common_next_base = 13'(common_base) + 13'(w_k_len);
    assign w_present = w_split ? {split_present[2]!=0,split_present[1]!=0,split_present[0]!=0}
                               : {2'b0,common_present!=0};
    always_comb begin
        w_rd_en = '0;
        w_rd_pos = '0;
        if (w_split) begin
            w_rd_en = {delayed_en,split_take};
            w_rd_pos = {delayed_pos,split_pos};
        end else if (common_take) begin
            w_rd_en[common_read[11:10]] = 1'b1;
            w_rd_pos[common_read[11:10]] = common_read[9:0];
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n || start_valid || kill) begin
            prefill <= token_count > 1;
            large_prefill <= token_count >= 4;
            layer <= '0;
            kind <= Q;
            tile <= '0;
            chunk <= '0;
            group_id <= '0;
            issued_all <= 1'b0;
            base_valid <= '0;
            lookup_pending <= 1'b0;
            w_split <= token_count < 4;
            slots_held <= '0;
            write_slot <= '0;
            split_pos <= '0;
            split_present <= '0;
            delayed_en <= '0;
            common_held <= '0;
            common_present <= '0;
            common_base <= '0;
            common_k <= '0;
            common_write <= '0;
        end else begin
            if (lookup_valid && lookup_ready) begin
                lookup_pending_u <= lookup_u;
                lookup_pending <= 1'b1;
            end
            if (page_valid) begin
                lookup_pending <= 1'b0;
                base_valid[lookup_pending_u[2:0]] <= 1'b1;
                base_layer[lookup_pending_u[2:0]] <= lookup_pending_u[7:3];
                base_addr[lookup_pending_u[2:0]] <= page_addr;
            end
            if (select_req) begin
                group_id <= group_end ? '0 : group_id + 1'b1;
                if (group_end) chunk <= chunk_end ? '0 : chunk + 1'b1;
                if (chunk_end) begin
                    if (tile_end && !is_head) base_valid[kind] <= 1'b0;
                    if (kind == GATE && !is_head) kind <= UP;
                    else if (kind == UP && !tile_end && !is_head) begin
                        kind <= GATE;
                        tile <= tile + 1'b1;
                    end else if (!tile_end) tile <= tile + 1'b1;
                    else if (final_request) issued_all <= 1'b1;
                    else begin
                        kind <= next_kind;
                        layer <= next_layer;
                        tile <= '0;
                    end
                end
            end

            delayed_en <= {delayed_en[0],split_take};
            if (split_take) delayed_pos[0] <= split_pos;
            if (delayed_en[0]) delayed_pos[1] <= delayed_pos[0];
            if (change_mode && common_held == 0) begin
                w_split <= 1'b1;
                split_pos <= '0;
                write_slot <= '0;
                slots_held <= '0;
                split_present <= '0;
            end else if (w_split) begin
                slots_held <= slots_held + 5'(reserve_slot) - 5'(release_slot);
                if (select_req && group_end) write_slot <= write_slot + 1'b1;
                if (split_take) split_pos <= split_pos + 1'b1;
                for (int g = 0; g < 3; ++g)
                    split_present[g] <= split_present[g] + 11'(weight_valid && weight_lane == 2'(g))
                                                         - 11'(split_take);
            end else begin
                common_held <= common_held + (select_req ? 12'd64 : 12'd0)
                    - (common_take && w_last_use ? 12'(w_k_len) : 12'd0);
                common_present <= common_present + 12'(weight_valid) - 12'(common_take && !w_repeat);
                if (select_req) common_write <= common_write == 3008 ? '0 : common_write + 12'd64;
                if (common_take) begin
                    common_k <= common_k == w_k_len - 1'b1 ? '0 : common_k + 1'b1;
                    if (w_last_use) common_base <= 12'(common_next_base >= 3072
                                             ? common_next_base - 13'd3072 : common_next_base);
                end
            end
        end
    end
endmodule
