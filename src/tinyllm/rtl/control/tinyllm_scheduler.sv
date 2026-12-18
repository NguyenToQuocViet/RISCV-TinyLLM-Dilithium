module tinyllm_scheduler (
    input logic clk, rst_n, start, kill, emb_done,
    input logic [9:0] previous, count,
    input tinyllm_pkg::model_params_t model,
    output logic [4:0] run_layer,
    output tinyllm_pkg::op_t run_op,
    output logic norm_valid,
    input logic norm_ready, norm_done,
    output tinyllm_pkg::norm_desc_t norm,
    output logic copy_valid,
    input logic copy_ready,
    output logic [4:0] copy_layer,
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
    logic [4:0] layer, pair_index, pair_count;
    logic [8:0] token, last_token, first_j;
    logic [9:0] keys, count_j, key_blocks;
    logic [8:0] tiles;
    logic last_layer, final_prefill, attention, norm_step, issued, copied;
    logic norm_fire, mm_fire, copy_fire, residual_complete;
    localparam int QKV = 0, CTX = 1, PRODUCT = 2, RESIDUAL = 3;
    logic [3:0] opening, consuming, outstanding;
    logic [3:0][1:0] confirmations, seen, effective;

    assign last_layer = layer == model.layers - 5'd1;
    assign final_prefill = last_layer && count > 1;
    assign last_token = 9'(count - 10'd1);
    assign first_j = final_prefill ? last_token : 9'd0;
    assign count_j = final_prefill ? 10'd1 : count;
    assign pair_count = count_j <= 3 ? 5'(32'(model.ffn[10:6]) / 3) : model.ffn[10:6];
    assign key_blocks = ((keys - 10'd1) >> 6) + 10'd1;
    assign run_layer = (step inside {IDLE, N_FINAL, HEAD}) ? 5'd31 : layer;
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
        norm = '{kind: NORM_ATTN, layer: layer, first: 9'd0, count: count};
        if (step == N_FFN) norm = '{kind: NORM_FFN, layer: layer, first: first_j, count: count_j};
        if (step == N_FINAL) norm = '{kind: NORM_FINAL, layer: 5'd31, first: last_token, count: 10'd1};
    end

    always_comb begin
        mm = '0;
        mm.op = run_op;
        mm.layer = run_layer;
        mm.first = first_j;
        mm.count = count_j;
        mm.k_len = 11'(model.hidden);
        tiles = 9'(model.hidden[9:6]);
        attention = run_op == OP_QK || run_op == OP_PV;
        case (run_op)
            OP_Q: tiles = 9'(model.heads);
            OP_K, OP_V: begin
                mm.first = 0;
                mm.count = count;
                tiles = 9'(model.kv_heads);
            end
            OP_QK, OP_PV: begin
                mm.first = token;
                mm.count = 1;
                mm.keys = keys;
                mm.k_len = run_op == OP_QK ? 11'(model.dim) : 11'(keys);
            end
            OP_GATE, OP_UP: mm.base = pair_index;
            OP_DOWN: mm.k_len = model.ffn;
            OP_HEAD: begin
                mm.first = last_token;
                mm.count = 1;
            end
            default: ;
        endcase
        mm.split = attention || mm.count <= 3;
        for (int row = 0; row < ARR_ROWS; ++row)
            mm.row_en[row] = attention || !mm.split || 10'(row % ARR_GROUP_ROWS) < mm.count;
        case (run_op)
            OP_QK: mm.span = 9'(key_blocks);
            OP_PV, OP_GATE, OP_UP: mm.span = 1;
            OP_HEAD: mm.span = 9'(model.vocab / 16'd192);
            default: mm.span = mm.split ? tiles / 9'd3 : tiles;
        endcase
    end

    // Windows start at the accepting edge. A result on that edge is already
    // eligible, even if the scheduler has other handshakes to finish first.
    assign opening[QKV] = mm_fire && step == TRIO_FIRST;
    assign opening[CTX] = mm_fire && step == QK && token == first_j;
    assign opening[PRODUCT] = mm_fire && step == GATE && pair_index == 0;
    assign opening[RESIDUAL] = mm_fire && (step == O || step == DOWN);
    assign confirmations = {{sum_done,res_write_done}, {1'b0,product_done},
                            {1'b0,ctx_done}, {kv_done,q_done}};
    assign consuming[QKV] = (step == WAIT_QKV || (step == TRIO_THIRD && mm_fire)) && (&effective[QKV]);
    assign consuming[CTX] = (step == WAIT_CTX || (step == PV && mm_fire && token == last_token))
                            && effective[CTX][0];
    assign consuming[PRODUCT] = (step == WAIT_PRODUCT ||
        (step == UP && mm_fire && pair_index == pair_count - 5'd1)) && effective[PRODUCT][0];
    assign residual_complete = (issued || mm_fire) && (&effective[RESIDUAL]);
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
            N_ATTN: if ((issued || norm_fire) && norm_done) next_step = TRIO_FIRST;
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
            N_FFN: if ((issued || norm_fire) && norm_done) next_step = GATE;
            GATE: if (mm_fire) next_step = UP;
            UP: if (mm_fire) begin
                if (pair_index != pair_count - 5'd1) next_step = GATE;
                else next_step = consuming[PRODUCT] ? DOWN : WAIT_PRODUCT;
            end
            WAIT_PRODUCT: if (consuming[PRODUCT]) next_step = DOWN;
            DOWN: if (residual_complete) next_step = last_layer ? N_FINAL : N_ATTN;
            N_FINAL: if ((issued || norm_fire) && norm_done) next_step = HEAD;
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
                keys <= previous + 10'(first_j) + 10'd1;
            end else if (step == PV && mm_fire && token != last_token) begin
                token <= token + 9'd1;
                keys <= keys + 10'd1;
            end
            if (step == N_FFN && next_step == GATE) pair_index <= 0;
            else if (step == UP && next_step == GATE) pair_index <= pair_index + 5'd1;
            if (layer_end && !last_layer) layer <= layer + 5'd1;
        end
    end
endmodule
