module tinyllm_scheduler #(
    localparam int LAYER_W = tinyllm_pkg::LAYER_W, COUNT_W = tinyllm_pkg::COUNT_W
) (
    input logic clk, rst_n, start, kill, emb_done,
    input logic [COUNT_W-1:0] previous, count,
    input tinyllm_pkg::model_params_t model,
    output logic [LAYER_W-1:0] run_layer,
    output tinyllm_pkg::op_t run_op,
    output logic norm_valid,
    input logic norm_ready, norm_done,
    output tinyllm_pkg::norm_desc_t norm,
    output logic copy_valid,
    input logic copy_ready,
    output logic [LAYER_W-1:0] copy_layer,
    output logic mm_valid,
    input logic mm_ready,
    output tinyllm_pkg::mm_desc_t mm,
    input logic q_done, kv_done, ctx_done, product_done, res_write_done, sum_done,
    output logic attn_end, layer_end
);
    import tinyllm_pkg::*;
    typedef enum logic [4:0] {
        IDLE, N_ATTN, TRIO_FIRST, TRIO_SECOND, TRIO_THIRD, WAIT_QKV, QK, PV,
        WAIT_CTX, O, N_FFN, GATE, UP, WAIT_PRODUCT, DOWN, N_FINAL, HEAD
    } step_t;
    step_t step, next_step;
    localparam logic [LAYER_W-1:0] NO_LAYER = '1;
    localparam int BLOCK_W = $clog2((L_MAX + ARR_COLS - 1)/ARR_COLS + 1);
    logic [LAYER_W-1:0] layer;
    logic [PAIR_W-1:0] pair_index, pair_count;
    logic [TOKEN_W-1:0] token, last_token, first_j;
    logic [COUNT_W-1:0] keys, count_j;
    logic [BLOCK_W-1:0] key_blocks;
    logic [PAIR_W-1:0] tiles, hidden_tiles, ffn_tiles;
    logic [SPAN_W-1:0] head_span;
    logic last_layer, several, few, final_prefill, attention, norm_step, issued, copied;
    logic norm_fire, mm_fire, copy_fire, norm_complete, residual_complete;
    localparam int QKV = 0, CTX = 1, PRODUCT = 2, RESIDUAL = 3;
    logic [3:0] opening, consuming, outstanding;
    logic [3:0][1:0] confirmations, seen, effective;

    // These values depend only on the command and the layer. They settle while
    // the embedding or the first normalization of the layer runs.
    assign final_prefill = last_layer && several;
    assign first_j = final_prefill ? last_token : '0;
    assign count_j = final_prefill ? COUNT_W'(1) : count;
    assign hidden_tiles = PAIR_W'(model.hidden >> COL_W);
    assign ffn_tiles = PAIR_W'(model.ffn >> COL_W);
    assign key_blocks = BLOCK_W'((keys - 1'b1) >> COL_W) + 1'b1;
    always_ff @(posedge clk) begin
        last_layer <= layer == model.layers - 1'b1;
        several <= count > 1;
        few <= count <= COUNT_W'(ARR_GROUP_ROWS);
        last_token <= TOKEN_W'(count - 1'b1);
        pair_count <= few || final_prefill ? ffn_tiles / PAIR_W'(ARR_GROUPS) : ffn_tiles;
        head_span <= SPAN_W'((32'(model.vocab) >> COL_W) / ARR_GROUPS);
    end
    assign run_layer = (step inside {IDLE, N_FINAL, HEAD}) ? NO_LAYER : layer;
    assign copy_layer = layer;
    assign norm_step = step == N_ATTN || step == N_FFN || step == N_FINAL;
    assign norm_valid = norm_step && !issued;
    assign copy_valid = step == TRIO_FIRST && !copied;
    assign mm_valid = !issued && (step inside {
        TRIO_FIRST, TRIO_SECOND, TRIO_THIRD, QK, PV, O, GATE, UP, DOWN, HEAD
    });
    assign norm_fire = norm_valid && norm_ready;
    assign mm_fire = mm_valid && mm_ready;
    assign copy_fire = copy_valid && copy_ready;

    always_comb begin
        case (step)
            TRIO_FIRST: run_op = final_prefill ? OP_K : OP_Q;
            TRIO_SECOND: run_op = final_prefill ? OP_V : OP_K;
            TRIO_THIRD, WAIT_QKV: run_op = final_prefill ? OP_Q : OP_V;
            QK: run_op = OP_QK;
            PV, WAIT_CTX: run_op = OP_PV;
            O: run_op = OP_O;
            N_FFN: run_op = OP_NORM_FFN;
            GATE: run_op = OP_GATE;
            UP, WAIT_PRODUCT: run_op = OP_UP;
            DOWN: run_op = OP_DOWN;
            HEAD: run_op = OP_HEAD;
            default: run_op = OP_NORM_ATTN;
        endcase
    end

    always_comb begin
        norm = '{kind: NORM_ATTN, layer: layer, first: '0, count: count};
        if (step == N_FFN) norm = '{kind: NORM_FFN, layer: layer, first: first_j, count: count_j};
        if (step == N_FINAL) norm = '{kind: NORM_FINAL, layer: NO_LAYER, first: last_token, count: COUNT_W'(1)};
    end

    always_comb begin
        mm = '0;
        mm.op = run_op;
        mm.layer = run_layer;
        mm.first = first_j;
        mm.count = count_j;
        mm.k_len = KLEN_W'(model.hidden);
        tiles = hidden_tiles;
        attention = run_op == OP_QK || run_op == OP_PV;
        case (run_op)
            OP_Q: tiles = PAIR_W'(model.heads);
            OP_K, OP_V: begin
                mm.first = 0;
                mm.count = count;
                tiles = PAIR_W'(model.kv_heads);
            end
            OP_QK, OP_PV: begin
                mm.first = token;
                mm.count = 1;
                mm.keys = keys;
                mm.k_len = run_op == OP_QK ? KLEN_W'(model.dim) : KLEN_W'(keys);
            end
            OP_GATE, OP_UP: mm.base = pair_index;
            OP_DOWN: mm.k_len = model.ffn;
            OP_HEAD: begin
                mm.first = last_token;
                mm.count = 1;
            end
            default: ;
        endcase
        mm.split = attention || run_op == OP_HEAD || few || (final_prefill && run_op != OP_K && run_op != OP_V);
        for (int row = 0; row < ARR_ROWS; ++row)
            mm.row_en[row] = attention || !mm.split || COUNT_W'(row % ARR_GROUP_ROWS) < mm.count;
        case (run_op)
            OP_QK: mm.span = SPAN_W'(key_blocks);
            OP_PV, OP_GATE, OP_UP: mm.span = 1;
            OP_HEAD: mm.span = head_span;
            default: mm.span = SPAN_W'(mm.split ? 32'(tiles) / ARR_GROUPS : 32'(tiles));
        endcase
    end

    // Completions are registered once: they come from deep in the postprocessor and
    // decide the next step here. A result is eligible from its accepting edge on, even
    // if the scheduler has other handshakes to finish first.
    always_ff @(posedge clk) begin
        if (!rst_n || start || kill) begin
            norm_complete <= 1'b0;
            confirmations <= '0;
        end else begin
            norm_complete <= norm_done;
            confirmations <= {{sum_done,res_write_done}, {1'b0,product_done},
                              {1'b0,ctx_done}, {kv_done,q_done}};
        end
    end
    assign opening[QKV] = mm_fire && step == TRIO_FIRST;
    assign opening[CTX] = mm_fire && step == QK && token == first_j;
    assign opening[PRODUCT] = mm_fire && step == GATE && pair_index == 0;
    assign opening[RESIDUAL] = mm_fire && (step == O || step == DOWN);
    assign consuming[QKV] = (step == WAIT_QKV || (step == TRIO_THIRD && mm_fire)) && (&effective[QKV]);
    assign consuming[CTX] = (step == WAIT_CTX || (step == PV && mm_fire && token == last_token))
                            && effective[CTX][0];
    assign consuming[PRODUCT] = (step == WAIT_PRODUCT ||
        (step == UP && mm_fire && pair_index == pair_count - 1'b1)) && effective[PRODUCT][0];
    assign residual_complete = issued && (&effective[RESIDUAL]);
    assign consuming[RESIDUAL] = (step == O || step == DOWN) && residual_complete;
    assign attn_end = rst_n && !kill && step == O && residual_complete;
    assign layer_end = rst_n && !kill && step == DOWN && residual_complete;

    for (genvar group_id = 0; group_id < 4; ++group_id) begin : g_completion
        assign effective[group_id] = (opening[group_id] ? 2'b00 : seen[group_id]) |
                                      confirmations[group_id];
        always_ff @(posedge clk) begin
            if (!rst_n || start || kill || consuming[group_id]) begin
                seen[group_id] <= 0;
                outstanding[group_id] <= 0;
            end else if (opening[group_id] || outstanding[group_id]) begin
                seen[group_id] <= effective[group_id];
                outstanding[group_id] <= 1;
            end
        end
    end

    always_comb begin
        next_step = step;
        case (step)
            IDLE: if (emb_done) next_step = N_ATTN;
            N_ATTN: if (issued && norm_complete) next_step = TRIO_FIRST;
            TRIO_FIRST: if ((issued || mm_fire) && (copied || copy_fire)) next_step = TRIO_SECOND;
            TRIO_SECOND: if (mm_fire) next_step = TRIO_THIRD;
            TRIO_THIRD: if (mm_fire) next_step = consuming[QKV] ? QK : WAIT_QKV;
            WAIT_QKV: if (consuming[QKV]) next_step = QK;
            QK: if (mm_fire) next_step = PV;
            PV: if (mm_fire) begin
                if (token != last_token) next_step = QK;
                else next_step = consuming[CTX] ? O : WAIT_CTX;
            end
            WAIT_CTX: if (consuming[CTX]) next_step = O;
            O: if (residual_complete) next_step = N_FFN;
            N_FFN: if (issued && norm_complete) next_step = GATE;
            GATE: if (mm_fire) next_step = UP;
            UP: if (mm_fire) begin
                if (pair_index != pair_count - 1'b1) next_step = GATE;
                else next_step = consuming[PRODUCT] ? DOWN : WAIT_PRODUCT;
            end
            WAIT_PRODUCT: if (consuming[PRODUCT]) next_step = DOWN;
            DOWN: if (residual_complete) next_step = last_layer ? N_FINAL : N_ATTN;
            N_FINAL: if (issued && norm_complete) next_step = HEAD;
            HEAD: if (mm_fire) next_step = IDLE;
            default: next_step = IDLE;
        endcase
    end

    always_ff @(posedge clk) begin
        if (!rst_n || start || kill) begin
            step <= IDLE;
            layer <= 0;
            token <= 0;
            keys <= 0;
            pair_index <= 0;
            issued <= 0;
            copied <= 0;
        end else begin
            step <= next_step;
            if (step != next_step) begin
                issued <= 0;
                copied <= 0;
            end else begin
                if (norm_fire || mm_fire) issued <= 1;
                if (copy_fire) copied <= 1;
            end
            if (step == TRIO_THIRD && mm_fire) begin
                token <= first_j;
                keys <= previous + COUNT_W'(first_j) + 1'b1;
            end else if (step == PV && mm_fire && token != last_token) begin
                token <= token + 1'b1;
                keys <= keys + 1'b1;
            end
            if (step == N_FFN && next_step == GATE) pair_index <= 0;
            else if (step == UP && next_step == GATE) pair_index <= pair_index + 1'b1;
            if (layer_end && !last_layer) layer <= layer + 1'b1;
        end
    end
endmodule
