module tinyllm_dma #(
    parameter int MEM_DW = 512, MEM_AW = 31, RD_OUTSTANDING = 8, WR_OUTSTANDING = 2,
    parameter int DMA_STAGE_WORDS = 64,
    localparam int MEM_LEN_W = $clog2(32768/MEM_DW),
    localparam int LAYER_W = tinyllm_pkg::LAYER_W, TOKEN_W = tinyllm_pkg::TOKEN_W,
    localparam int COUNT_W = tinyllm_pkg::COUNT_W, ID_W = tinyllm_pkg::ID_W,
    localparam int KLEN_W = tinyllm_pkg::KLEN_W, OFFSET_W = tinyllm_pkg::DMA_OFFSET_W,
    localparam int GROUPS = tinyllm_pkg::ARR_GROUPS,
    localparam int POS_W = $clog2(tinyllm_pkg::PREFETCH_BYTES / 64 / GROUPS)
) (
    input logic clk, rst_n, kill, halt, draining,
    input logic cmd_fire, start_valid, start_load, start_logits, run_enable,
    input logic [COUNT_W-1:0] start_count,
    input logic [MEM_AW-1:0] start_model_addr, start_logits_addr,
    input tinyllm_pkg::model_params_t model,
    input logic desc_ok,
    input logic [3:0][MEM_AW-1:0] root_addr,
    output logic desc_valid,
    output logic [31:0] desc_data,
    output logic lookup_valid,
    output logic [LAYER_W+2:0] lookup_u,
    input logic page_valid,
    input logic [MEM_AW-1:0] page_addr,
    input logic id_valid,
    output logic id_ready,
    input logic [TOKEN_W-1:0] id_t,
    input logic [ID_W-1:0] id_token,
    output logic record_valid, record_slot,
    output logic [tinyllm_pkg::RECORD_WORD_W-1:0] record_word,
    output logic [511:0] record_data,
    input logic record_free, record_free_slot,
    output logic param_valid, param_half,
    output logic [1:0] param_kind,
    output logic [OFFSET_W-3:0] param_index,
    output logic [31:0] param_data,
    output logic [1:0] half_ok,
    output logic [1:0][LAYER_W-1:0] half_layer,
    input logic half_free,
    input logic [LAYER_W-1:0] half_free_layer,
    output logic [tinyllm_pkg::LM_PAGE_W-1:0] lm_written,
    input logic lm_free,
    input logic log_full, log_full_slot,
    output logic [1:0] log_occupied,
    output logic log_slot,
    output logic [1:0] log_word,
    input logic [511:0] log_data,
    output logic log_free, log_free_slot,
    output logic weight_valid,
    output logic [1:0] weight_lane,
    output logic [POS_W-1:0] weight_pos,
    output logic [511:0] weight_data,
    output logic w_split,
    output logic [GROUPS-1:0] w_present,
    input logic w_take, w_repeat, w_last_use,
    input logic [KLEN_W-1:0] w_k_len,
    output logic [GROUPS-1:0] w_rd_en,
    output logic [GROUPS-1:0][POS_W-1:0] w_rd_pos,
    output logic global_done, dma_done, drain_done, rd_fault, wr_fault,
    output logic [MEM_AW-1:0] rd_addr, wr_addr,
    output logic rd_fire, wr_fire, rd_pending, w_full,
    output logic mem_rd_req_valid,
    input logic mem_rd_req_ready,
    output logic [MEM_AW-1:0] mem_rd_req_addr,
    output logic [MEM_LEN_W-1:0] mem_rd_req_len,
    input logic mem_rd_valid, mem_rd_last,
    input logic [MEM_DW-1:0] mem_rd_data,
    input logic [1:0] mem_rd_err,
    output logic mem_rd_ready,
    output logic mem_wr_req_valid,
    input logic mem_wr_req_ready,
    output logic [MEM_AW-1:0] mem_wr_req_addr,
    output logic [MEM_LEN_W-1:0] mem_wr_req_len,
    output logic mem_wr_valid,
    input logic mem_wr_ready,
    output logic [MEM_DW-1:0] mem_wr_data,
    output logic mem_wr_last,
    input logic mem_wr_resp_valid,
    output logic mem_wr_resp_ready,
    input logic [1:0] mem_wr_resp_err
);
    import tinyllm_pkg::*;
    localparam int SETUP=0, EMBED=1, LAYER=2, HEAD=3, WEIGHT=4;
    localparam int LM_SLOTS = 3;
    typedef logic [MEM_AW-13:0] page_t;
    typedef logic [OFFSET_W-3:0] index_t;
    typedef enum logic [1:0] {EMPTY, LOADING, READY} half_state_t;
    half_state_t half_state[2];

    logic [4:0] eligible, select_req, req_narrow;
    logic [4:0][MEM_AW-1:0] req_addr;
    logic [4:0][12:0] req_bytes;
    logic [4:0][OFFSET_W-1:0] req_offset;
    logic [4:0][1:0] req_bank;
    logic weight_eligible, weight_wait_space, weight_issued;
    logic [MEM_AW-1:0] weight_addr;
    logic [OFFSET_W-1:0] weight_offset;
    logic [1:0] weight_bank;
    logic word_valid, narrow_valid;
    logic [2:0] word_flow, narrow_flow;
    logic [1:0] word_bank, narrow_bank;
    logic [OFFSET_W-7:0] word_pos;
    index_t narrow_index;
    logic [31:0] narrow_data;
    logic global_word, global_last, param_ready;

    // One unit cuts the descriptor table, the global block and the embedding
    // records at page boundaries. These items never run together.
    localparam int SPLIT_W = $clog2(4*GLOBAL_WORDS + 1);
    logic [MEM_AW-1:0] split_addr;
    logic [SPLIT_W-1:0] split_offset, item_left;
    logic [12:0] split_bytes, page_left;
    logic split_ready, split_last;
    (* use_dsp = "no" *) logic [MEM_AW-1:0] record_offset;

    logic [COUNT_W-1:0] ids_issued, token_count;
    logic [1:0] record_held;
    logic setup_pending, setup_global, emb_pending, emb_slot;
    page_t coef_base;
    logic [LAYER_W-1:0] coef_layer;
    logic [$clog2(COEF_PAGES)-1:0] coef_chunk;
    logic coef_issued, coef_reload_zero, coef_lookup_valid, coef_base_valid, page_for_layer;
    logic weight_lookup_valid;
    logic [LAYER_W+2:0] weight_lookup_u;
    logic [LM_PAGE_W-1:0] lm_requested, lm_pages;
    logic [1:0] lm_held;
    logic [SPAN_W-1:0] lm_rounds;
    logic rd_quiet, wr_quiet, wr_issued, dma_sent;
    logic keep_layer_zero;

    // One coefficient per vocabulary entry, PAGE_WORDS per page. One logit per byte.
    assign lm_pages = LM_PAGE_W'(32'(model.vocab) / PAGE_WORDS);

    assign page_left = 13'(PAGE_BYTES) - {1'b0,split_addr[11:0]};
    assign item_left = (emb_pending ? SPLIT_W'(EMB_BYTES) :
                        setup_global ? SPLIT_W'(4*GLOBAL_WORDS) : SPLIT_W'(PAGE_BYTES)) - split_offset;
    assign record_offset = MEM_AW'(id_token * (ID_W + $clog2(EMB_BYTES+1))'(EMB_BYTES));
    assign id_ready = run_enable && !halt && !emb_pending && !record_held[id_t[0]]
                    && ids_issued != token_count;
    assign coef_lookup_valid = run_enable && !coef_issued && !coef_base_valid
                             && !(page_valid && page_for_layer);
    assign lookup_valid = coef_lookup_valid || weight_lookup_valid;
    assign lookup_u = coef_lookup_valid ? {coef_layer,3'd7} : weight_lookup_u;
    assign keep_layer_zero = !start_load && half_state[0] == READY && half_layer[0] == 0;
    for (genvar h = 0; h < 2; ++h) begin : g_half
        assign half_ok[h] = half_state[h] == READY;
    end

    always_comb begin
        req_addr[SETUP] = split_addr;
        req_bytes[SETUP] = split_bytes;
        req_offset[SETUP] = OFFSET_W'(split_offset);
        req_bank[SETUP] = {1'b0,setup_global};
        eligible[SETUP] = setup_pending && split_ready;

        req_addr[EMBED] = split_addr;
        req_bytes[EMBED] = split_bytes;
        req_offset[EMBED] = OFFSET_W'(split_offset);
        req_bank[EMBED] = {1'b0,emb_slot};
        eligible[EMBED] = emb_pending && split_ready;

        req_addr[LAYER] = {coef_base + page_t'(coef_chunk),12'b0};
        req_bytes[LAYER] = 13'(PAGE_BYTES);
        req_offset[LAYER] = OFFSET_W'({coef_chunk,12'b0});
        req_bank[LAYER] = {1'b0,coef_layer[0]};
        eligible[LAYER] = coef_base_valid && (coef_chunk != 0 || half_state[coef_layer[0]] == EMPTY);

        req_addr[HEAD] = {root_addr[1][MEM_AW-1:12] + page_t'(lm_requested),12'b0};
        req_bytes[HEAD] = 13'(PAGE_BYTES);
        req_offset[HEAD] = OFFSET_W'({lm_requested,12'b0});
        req_bank[HEAD] = 0;
        eligible[HEAD] = run_enable && lm_requested != lm_pages && lm_held != 2'(LM_SLOTS);

        req_addr[WEIGHT] = weight_addr;
        req_bytes[WEIGHT] = 13'(PAGE_BYTES);
        req_offset[WEIGHT] = weight_offset;
        req_bank[WEIGHT] = weight_bank;
        eligible[WEIGHT] = weight_eligible;
        req_narrow = 5'b01101;
    end

    assign global_word = narrow_index < 32 || (narrow_index >= 64 && narrow_index < 321)
        || (narrow_index >= 384 && narrow_index < 1601)
        || (narrow_index >= index_t'(GLOBAL_GAMMA) && narrow_index < index_t'(GLOBAL_SCALARS + 2));
    assign desc_data = param_data;
    assign global_done = global_last && !kill;
    assign param_valid = param_ready && !kill;
    assign record_valid = word_valid && word_flow == 3'(EMBED);
    assign record_slot = word_bank[0];
    assign record_word = word_pos[RECORD_WORD_W-1:0];
    assign record_data = weight_data;
    assign weight_valid = word_valid && word_flow == 3'(WEIGHT);
    assign weight_lane = word_bank;
    assign weight_pos = word_pos[POS_W-1:0];
    // All sources have issued, so nothing new can start once both sides are quiet.
    assign dma_done = run_enable && !halt && !dma_sent && ids_issued == token_count
        && !emb_pending && coef_issued && lm_requested == lm_pages && weight_issued
        && rd_quiet && wr_quiet && wr_issued;
    assign drain_done = draining && rd_quiet && wr_quiet;

    always_ff @(posedge clk) begin
        // Registered boundary to the descriptor reader and the coefficient RAMs.
        if (!rst_n || kill) begin
            desc_valid <= 1'b0;
            param_ready <= 1'b0;
            global_last <= 1'b0;
        end else begin
            desc_valid <= narrow_valid && narrow_flow == 3'(SETUP) && !narrow_bank[0];
            param_ready <= narrow_valid && (narrow_flow != 3'(SETUP) || (narrow_bank[0] && global_word));
            global_last <= narrow_valid && narrow_flow == 3'(SETUP) && narrow_bank[0]
                           && narrow_index == index_t'(GLOBAL_WORDS - 1);
        end
        if (narrow_valid) begin
            param_data <= narrow_data;
            param_half <= narrow_bank[0];
            param_index <= narrow_index;
            param_kind <= 2'd0;
            if (narrow_flow == 3'(HEAD)) param_kind <= 2'd3;
            if (narrow_flow == 3'(LAYER)) begin
                param_kind <= narrow_index < index_t'(COEF_WORDS) ? 2'd1 : 2'd2;
                if (narrow_index >= index_t'(COEF_WORDS))
                    param_index <= narrow_index - index_t'(COEF_WORDS);
            end
        end
        // Also on a flush, so that a late page never looks like a coefficient base.
        if (lookup_valid) page_for_layer <= coef_lookup_valid;
        lm_rounds <= SPAN_W'((32'(model.vocab) >> COL_W) / ARR_GROUPS);

        if (cmd_fire) split_addr <= start_model_addr;
        if (!rst_n || start_valid || kill) begin
            split_offset <= '0;
            split_ready <= 1'b0;
            setup_pending <= rst_n && !kill && start_load;
            setup_global <= 1'b0;
            record_held <= '0;
            emb_pending <= 1'b0;
            token_count <= start_count;
            ids_issued <= '0;
            half_state[1] <= EMPTY;
            if (!rst_n || kill || !keep_layer_zero) half_state[0] <= EMPTY;
            coef_layer <= LAYER_W'(rst_n && !kill && keep_layer_zero);
            coef_chunk <= '0;
            coef_issued <= 1'b0;
            coef_reload_zero <= 1'b0;
            coef_base_valid <= 1'b0;
            lm_requested <= '0;
            lm_written <= '0;
            lm_held <= '0;
            dma_sent <= 1'b0;
        end else begin
            split_ready <= (setup_pending || emb_pending) && !(select_req[SETUP] || select_req[EMBED]);
            if (!split_ready) begin
                split_bytes <= SPLIT_W'(page_left) < item_left ? page_left : 13'(item_left);
                split_last <= SPLIT_W'(page_left) >= item_left;
            end
            if (select_req[SETUP] || select_req[EMBED]) begin
                split_addr <= split_addr + MEM_AW'(split_bytes);
                split_offset <= split_offset + SPLIT_W'(split_bytes);
                if (split_last) begin
                    setup_pending <= 1'b0;
                    emb_pending <= 1'b0;
                end
            end
            if (desc_ok) begin
                setup_pending <= 1'b1;
                setup_global <= 1'b1;
                split_addr <= root_addr[3];
                split_offset <= '0;
            end

            if (record_free) record_held[record_free_slot] <= 1'b0;
            if (id_valid && id_ready) begin
                emb_slot <= id_t[0];
                record_held[id_t[0]] <= 1'b1;
                split_addr <= root_addr[2] + record_offset;
                ids_issued <= ids_issued + 1'b1;
                split_offset <= '0;
                emb_pending <= 1'b1;
            end

            if (page_valid && page_for_layer) begin
                coef_base <= page_addr[MEM_AW-1:12];
                coef_base_valid <= 1'b1;
            end
            if (half_free && half_state[half_free_layer[0]] == READY
                    && half_layer[half_free_layer[0]] == half_free_layer)
                half_state[half_free_layer[0]] <= EMPTY;
            if (select_req[LAYER]) begin
                if (coef_chunk == 0) begin
                    half_state[coef_layer[0]] <= LOADING;
                    half_layer[coef_layer[0]] <= coef_layer;
                end
                if (coef_chunk == $bits(coef_chunk)'(COEF_PAGES - 1)) begin
                    coef_chunk <= '0;
                    coef_base_valid <= 1'b0;
                    coef_layer <= coef_layer == model.layers - 1'b1 ? '0 : coef_layer + 1'b1;
                    if (coef_layer == model.layers - 1'b1) coef_reload_zero <= 1'b1;
                    if (coef_reload_zero) coef_issued <= 1'b1;
                end else coef_chunk <= coef_chunk + 1'b1;
            end
            if (param_valid && param_kind == 2 && param_index == index_t'(SILU_WORDS - 1))
                half_state[param_half] <= READY;

            if (select_req[HEAD]) lm_requested <= lm_requested + 1'b1;
            if (param_valid && param_kind == 3 && (&param_index[9:0]))
                lm_written <= lm_written + 1'b1;
            lm_held <= lm_held + 2'(select_req[HEAD]) - 2'(lm_free);
            if (dma_done) dma_sent <= 1'b1;
        end
    end

    tinyllm_dma_weights #(.MEM_AW(MEM_AW)) weights (
        .clk, .rst_n, .start_valid, .kill, .run_enable, .model, .lm_rounds, .token_count(start_count), .head_base(root_addr[0]),
        .lookup_valid(weight_lookup_valid), .lookup_u(weight_lookup_u),
        .lookup_ready(lookup_valid && !coef_lookup_valid),
        .page_valid(page_valid && !page_for_layer), .page_addr,
        .eligible(weight_eligible), .wait_space(weight_wait_space), .issued_all(weight_issued),
        .req_addr(weight_addr), .req_offset(weight_offset), .req_bank(weight_bank),
        .select_req(select_req[WEIGHT]), .weight_valid, .weight_lane,
        .w_split, .w_present, .w_take, .w_repeat, .w_last_use, .w_k_len, .w_rd_en, .w_rd_pos
    );

    tinyllm_dma_read #(.MEM_DW(MEM_DW), .MEM_AW(MEM_AW), .RD_OUTSTANDING(RD_OUTSTANDING),
                       .DMA_STAGE_WORDS(DMA_STAGE_WORDS)) reader (
        .clk, .rst_n, .kill, .halt, .eligible, .req_addr, .req_bytes, .req_offset, .req_bank, .req_narrow,
        .select_req, .w_full, .w_wait_space(weight_wait_space),
        .mem_rd_req_valid, .mem_rd_req_ready, .mem_rd_req_addr, .mem_rd_req_len,
        .mem_rd_valid, .mem_rd_last, .mem_rd_data, .mem_rd_err, .mem_rd_ready,
        .rd_fire, .rd_pending, .rd_fault, .rd_addr, .quiet(rd_quiet),
        .word_valid, .word_flow, .word_bank, .word_pos, .word_data(weight_data),
        .narrow_valid, .narrow_flow, .narrow_bank, .narrow_index, .narrow_data
    );

    tinyllm_dma_write #(.MEM_DW(MEM_DW), .MEM_AW(MEM_AW), .WR_OUTSTANDING(WR_OUTSTANDING)) writer (
        .clk, .rst_n, .cmd_fire, .start_valid, .start_logits, .halt, .start_logits_addr, .lm_rounds,
        .log_full, .log_full_slot, .log_occupied, .log_slot, .log_word, .log_data, .log_free, .log_free_slot,
        .mem_wr_req_valid, .mem_wr_req_ready, .mem_wr_req_addr, .mem_wr_req_len,
        .mem_wr_valid, .mem_wr_ready, .mem_wr_data, .mem_wr_last,
        .mem_wr_resp_valid, .mem_wr_resp_ready, .mem_wr_resp_err, .wr_fire, .wr_fault, .wr_addr,
        .quiet(wr_quiet), .issued_all(wr_issued)
    );
endmodule
