module tinyllm_dma #(
    parameter int MEM_DW = 512, MEM_AW = 31, RD_OUTSTANDING = 8, WR_OUTSTANDING = 2,
    parameter int DMA_STAGE_WORDS = 64,
    localparam int MEM_LEN_W = $clog2(32768/MEM_DW)
) (
    input logic clk, rst_n, kill, draining,
    input logic start_valid, start_load, start_logits, run_enable,
    input logic [9:0] start_count,
    input logic [MEM_AW-1:0] start_model_addr, start_logits_addr,
    input tinyllm_pkg::model_params_t model,
    input logic desc_ok,
    input logic [3:0][MEM_AW-1:0] root_addr,
    output logic desc_valid,
    output logic [31:0] desc_data,
    output logic lookup_valid,
    output logic [7:0] lookup_u,
    input logic page_valid,
    input logic [MEM_AW-1:0] page_addr,
    input logic id_valid,
    output logic id_ready,
    input logic [8:0] id_t,
    input logic [15:0] id_token,
    output logic record_valid, record_slot,
    output logic [3:0] record_word,
    output logic [511:0] record_data,
    input logic record_free, record_free_slot,
    output logic param_valid, param_half,
    output logic [1:0] param_kind,
    output logic [15:0] param_index,
    output logic [31:0] param_data,
    output logic [1:0] half_ok,
    output logic [1:0][4:0] half_layer,
    input logic half_free,
    input logic [4:0] half_free_layer,
    output logic [5:0] lm_written,
    input logic lm_free,
    input logic log_full, log_full_slot,
    output logic [1:0] log_occupied,
    output logic log_slot,
    output logic [1:0] log_word,
    input logic [511:0] log_data,
    output logic log_free, log_free_slot,
    output logic weight_valid,
    output logic [1:0] weight_lane,
    output logic [9:0] weight_pos,
    output logic [511:0] weight_data,
    output logic w_split,
    output logic [2:0] w_present,
    input logic w_take, w_repeat, w_last_use,
    input logic [10:0] w_k_len,
    output logic [2:0] w_rd_en,
    output logic [2:0][9:0] w_rd_pos,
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
    localparam int SETUP=0, EMBED=1, LAYER=2, HEAD=3, WEIGHT=4;
    typedef enum logic [1:0] {EMPTY, LOADING, READY} half_state_t;
    half_state_t half_state[2];

    logic [4:0] eligible, select_req, req_narrow;
    logic [4:0][MEM_AW-1:0] req_addr;
    logic [4:0][12:0] req_bytes;
    logic [4:0][17:0] req_offset;
    logic [4:0][1:0] req_bank;
    logic weight_eligible, weight_wait_space, weight_issued;
    logic [MEM_AW-1:0] weight_addr;
    logic [17:0] weight_offset;
    logic [1:0] weight_bank;
    logic word_valid, narrow_valid;
    logic [2:0] word_flow, narrow_flow;
    logic [1:0] word_bank, narrow_bank;
    logic [11:0] word_pos;
    logic [15:0] narrow_index;

    logic [MEM_AW-1:0] table_addr, emb_addr, coef_base;
    logic [12:0] table_offset, table_page_left, emb_page_left;
    logic [9:0] emb_offset, ids_issued, token_count;
    logic [1:0] global_request, record_held;
    logic table_in_progress, global_in_progress, emb_pending, emb_slot;
    logic [4:0] coef_layer;
    logic [3:0] coef_chunk;
    logic coef_issued, coef_reload_zero, coef_lookup_valid, coef_base_valid, page_for_layer;
    logic weight_lookup_valid;
    logic [7:0] weight_lookup_u;
    logic [5:0] lm_requested, lm_freed;
    logic rd_quiet, wr_quiet, wr_issued, dma_sent;
    logic keep_layer_zero;
    logic [5:0] lm_pages;
    logic [8:0] lm_rounds;

    // One coefficient per vocabulary entry, 1024 per page. One logit per byte.
    assign lm_pages = model.vocab[15:10];
    assign lm_rounds = 9'(model.vocab / 16'd192);

    assign table_page_left = 13'd4096 - {1'b0,table_addr[11:0]};
    assign emb_page_left = 13'd4096 - {1'b0,emb_addr[11:0]};
    assign id_ready = run_enable && !emb_pending && !record_held[id_t[0]] && ids_issued < token_count;
    assign coef_lookup_valid = run_enable && !coef_issued && !coef_base_valid
                             && !(page_valid && page_for_layer);
    assign lookup_valid = rst_n && !kill && (coef_lookup_valid || weight_lookup_valid);
    assign lookup_u = coef_lookup_valid ? {coef_layer,3'd7} : weight_lookup_u;
    assign keep_layer_zero = !start_load && half_state[0] == READY && half_layer[0] == 0;
    for (genvar h = 0; h < 2; ++h) begin : g_half
        assign half_ok[h] = half_state[h] == READY;
    end

    always_comb begin
        req_addr[SETUP] = table_in_progress ? table_addr :
            root_addr[3] + MEM_AW'({global_request,12'b0});
        req_bytes[SETUP] = 13'd4096;
        if (table_in_progress)
            req_bytes[SETUP] = table_page_left < 13'd4096-table_offset
                             ? table_page_left : 13'd4096-table_offset;
        req_offset[SETUP] = table_in_progress ? 18'(table_offset) : {4'b0,global_request,12'b0};
        req_bank[SETUP] = {1'b0,!table_in_progress};
        eligible[SETUP] = table_in_progress || global_in_progress;

        req_addr[EMBED] = emb_addr;
        req_bytes[EMBED] = emb_page_left < 13'd640-13'(emb_offset)
                         ? emb_page_left : 13'd640-13'(emb_offset);
        req_offset[EMBED] = 18'(emb_offset);
        req_bank[EMBED] = {1'b0,emb_slot};
        eligible[EMBED] = run_enable && emb_pending;

        req_addr[LAYER] = coef_base + MEM_AW'({coef_chunk,12'b0});
        req_bytes[LAYER] = 4096;
        req_offset[LAYER] = {2'b0,coef_chunk,12'b0};
        req_bank[LAYER] = {1'b0,coef_layer[0]};
        eligible[LAYER] = run_enable && coef_base_valid && !coef_issued &&
                         (coef_chunk != 0 || half_state[coef_layer[0]] == EMPTY);

        req_addr[HEAD] = root_addr[1] + MEM_AW'({lm_requested,12'b0});
        req_bytes[HEAD] = 4096;
        req_offset[HEAD] = {lm_requested,12'b0};
        req_bank[HEAD] = 0;
        eligible[HEAD] = run_enable && lm_requested < lm_pages && {1'b0,lm_requested} < 7'(lm_freed)+7'd3;

        req_addr[WEIGHT] = weight_addr;
        req_bytes[WEIGHT] = 4096;
        req_offset[WEIGHT] = weight_offset;
        req_bank[WEIGHT] = weight_bank;
        eligible[WEIGHT] = weight_eligible;
        req_narrow = 5'b01101;
    end

    assign desc_valid = narrow_valid && narrow_flow == 3'(SETUP) && !narrow_bank[0];
    assign desc_data = param_data;
    assign global_done = narrow_valid && narrow_flow == 3'(SETUP) && narrow_bank[0]
                         && narrow_index == 3071 && !kill;
    assign param_half = narrow_bank[0];
    always_comb begin
        param_kind = '0;
        param_index = narrow_index;
        param_valid = narrow_valid && !kill;
        case (narrow_flow)
            3'(SETUP): param_valid = param_valid && narrow_bank[0] &&
                (narrow_index < 32 || (narrow_index >= 64 && narrow_index < 321)
                || (narrow_index >= 384 && narrow_index < 1601)
                || (narrow_index >= 1664 && narrow_index < 2242));
            3'(LAYER): begin
                param_kind = narrow_index < 9216 ? 2'd1 : 2'd2;
                if (param_kind == 2) param_index = narrow_index - 16'd9216;
            end
            3'(HEAD): param_kind = 3;
            default: param_valid = 1'b0;
        endcase
    end
    assign record_valid = word_valid && word_flow == 3'(EMBED);
    assign record_slot = word_bank[0];
    assign record_word = word_pos[3:0];
    assign record_data = weight_data;
    assign weight_valid = word_valid && word_flow == 3'(WEIGHT);
    assign weight_lane = word_bank;
    assign weight_pos = word_pos[9:0];
    assign dma_done = run_enable && !kill && !dma_sent && ids_issued == token_count
        && !emb_pending && coef_issued && lm_requested == lm_pages && weight_issued
        && rd_quiet && wr_quiet && wr_issued;
    assign drain_done = draining && rd_quiet && wr_quiet;

    always_ff @(posedge clk) begin
        if (!rst_n || start_valid || kill) begin
            table_addr <= start_model_addr;
            table_offset <= '0;
            table_in_progress <= rst_n && start_valid && start_load;
            global_in_progress <= 1'b0;
            global_request <= '0;
            record_held <= '0;
            emb_pending <= 1'b0;
            token_count <= start_count;
            ids_issued <= '0;
            half_state[1] <= EMPTY;
            if (!rst_n || kill || !keep_layer_zero) half_state[0] <= EMPTY;
            coef_layer <= rst_n && !kill && keep_layer_zero ? 5'd1 : 5'd0;
            coef_chunk <= '0;
            coef_issued <= 1'b0;
            coef_reload_zero <= 1'b0;
            coef_base_valid <= 1'b0;
            lm_requested <= '0;
            lm_written <= '0;
            lm_freed <= '0;
            dma_sent <= 1'b0;
        end else begin
            if (select_req[SETUP]) begin
                if (table_in_progress) begin
                    table_addr <= table_addr + MEM_AW'(req_bytes[SETUP]);
                    table_offset <= table_offset + req_bytes[SETUP];
                    if (table_offset + req_bytes[SETUP] == 4096) table_in_progress <= 1'b0;
                end else begin
                    global_request <= global_request + 1'b1;
                    if (global_request == 2) global_in_progress <= 1'b0;
                end
            end
            if (desc_ok) global_in_progress <= 1'b1;

            if (record_free) record_held[record_free_slot] <= 1'b0;
            if (id_valid && id_ready) begin
                emb_slot <= id_t[0];
                record_held[id_t[0]] <= 1'b1;
                emb_addr <= root_addr[2] + (MEM_AW'(id_token) << 9) + (MEM_AW'(id_token) << 7);
                ids_issued <= ids_issued + 1'b1;
                emb_offset <= '0;
                emb_pending <= 1'b1;
            end
            if (select_req[EMBED]) begin
                emb_addr <= emb_addr + MEM_AW'(req_bytes[EMBED]);
                emb_offset <= emb_offset + 10'(req_bytes[EMBED]);
                if (emb_offset + 10'(req_bytes[EMBED]) == 640) emb_pending <= 1'b0;
            end

            if (lookup_valid) page_for_layer <= coef_lookup_valid;
            if (page_valid && page_for_layer) begin
                coef_base <= page_addr;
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
                if (coef_chunk == 10) begin
                    coef_chunk <= '0;
                    coef_base_valid <= 1'b0;
                    coef_layer <= coef_layer == model.layers - 5'd1 ? 5'd0 : coef_layer + 1'b1;
                    if (coef_layer == model.layers - 5'd1) coef_reload_zero <= 1'b1;
                    if (coef_reload_zero) coef_issued <= 1'b1;
                end else coef_chunk <= coef_chunk + 1'b1;
            end
            if (param_valid && param_kind == 2 && param_index == 2047)
                half_state[param_half] <= READY;

            if (select_req[HEAD]) lm_requested <= lm_requested + 1'b1;
            if (param_valid && param_kind == 3 && param_index[9:0] == 1023)
                lm_written <= lm_written + 1'b1;
            if (lm_free) lm_freed <= lm_freed + 1'b1;
            if (dma_done) dma_sent <= 1'b1;
        end
    end

    tinyllm_dma_weights #(.MEM_AW(MEM_AW)) weights (
        .clk, .rst_n, .start_valid, .kill, .run_enable, .model, .token_count(start_count), .head_base(root_addr[0]),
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
        .clk, .rst_n, .kill, .draining, .eligible, .req_addr, .req_bytes, .req_offset, .req_bank, .req_narrow,
        .select_req, .w_full, .w_wait_space(weight_wait_space),
        .mem_rd_req_valid, .mem_rd_req_ready, .mem_rd_req_addr, .mem_rd_req_len,
        .mem_rd_valid, .mem_rd_last, .mem_rd_data, .mem_rd_err, .mem_rd_ready,
        .rd_fire, .rd_pending, .rd_fault, .rd_addr, .quiet_after(rd_quiet),
        .word_valid, .word_flow, .word_bank, .word_pos, .word_data(weight_data),
        .narrow_valid, .narrow_flow, .narrow_bank, .narrow_index, .narrow_data(param_data)
    );

    tinyllm_dma_write #(.MEM_DW(MEM_DW), .MEM_AW(MEM_AW), .WR_OUTSTANDING(WR_OUTSTANDING)) writer (
        .clk, .rst_n, .start_valid, .start_logits, .kill, .draining, .start_logits_addr, .lm_rounds,
        .log_full, .log_full_slot, .log_occupied, .log_slot, .log_word, .log_data, .log_free, .log_free_slot,
        .mem_wr_req_valid, .mem_wr_req_ready, .mem_wr_req_addr, .mem_wr_req_len,
        .mem_wr_valid, .mem_wr_ready, .mem_wr_data, .mem_wr_last,
        .mem_wr_resp_valid, .mem_wr_resp_ready, .mem_wr_resp_err, .wr_fire, .wr_fault, .wr_addr,
        .quiet_after(wr_quiet), .issued_all(wr_issued)
    );
endmodule
