module tinyllm_postprocess #(
    parameter int COEF_RD_LAT = tinyllm_pkg::COEF_RD_LAT,
    parameter int PP_OUT_DEPTH = 32
) (
    input logic clk, rst_n, clear,
    input logic copy_valid, copy_allowed,
    input logic [tinyllm_pkg::LAYER_W-1:0] copy_layer,
    output logic copy_ready,
    output logic scale_ok,
    output logic [tinyllm_pkg::LAYER_W-1:0] scale_layer,
    // Copied words: layer scales first, then the exponent tables.
    output logic scale_wr_valid, lut_wr_valid,
    output logic [tinyllm_pkg::COPY_W-1:0] copy_wr_index,
    output logic [31:0] copy_wr_data,
    // Single coefficient words for RMSNorm, returned COEF_LAT - 1 cycles later.
    input logic word_valid,
    input logic [tinyllm_pkg::LAYER_W-1:0] word_layer,
    input logic [tinyllm_pkg::SEG_W-1:0] word_segment,
    input logic [tinyllm_pkg::COL_W-1:0] word_col,
    output logic [31:0] word_q,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    // Must hold for COEF_LAT cycles after pv_free.
    input tinyllm_pkg::pv_norm_t pv_norm,
    output logic pv_free,
    input logic drn_valid,
    output logic drn_ready,
    input tinyllm_pkg::drain_t drn,
    // Admission describes the next drn item; the receiver reserves capacity
    // on branch_take and accepts its sat item at the fixed lane latency.
    input logic branch_ready,
    output logic branch_take, branch_valid,
    output logic sat_valid, sat_last,
    output tinyllm_pkg::pp_item_t sat,
    output logic prod_valid,
    output logic [tinyllm_pkg::ARR_GROUPS-1:0][18:0] prod,
    input logic branch_result_valid, branch_done,
    input logic [tinyllm_pkg::ARR_ROWS-1:0][15:0] branch_result,
    output logic result_valid,
    output logic out_valid, out_last,
    output logic out_fire, idle,
    output tinyllm_pkg::pp_item_t out
);
    import tinyllm_pkg::*;
    localparam int COEF_LAT = tinyllm_pkg::COEF_LAT + COEF_RD_LAT - tinyllm_pkg::COEF_RD_LAT;
    localparam int P = COEF_LAT + PP_LANE_LAT;
    localparam int PTR_W = $clog2(PP_OUT_DEPTH);
    // LM coefficients arrive in pages of 16 segments.
    localparam int LM_SEG_W = tinyllm_pkg::LM_PAGE_W + 4;
    typedef enum logic [1:0] {HEAD_WORDS, RESIDUAL_WORDS, TABLE_WORDS} copy_part_t;
    typedef struct packed {
        drain_tag_t tag;
        logic [ARR_ROWS-1:0] mask;
        logic [COL_W-1:0] col;
        logic last;
    } meta_t;

    logic copying, copy_read, copy_return, copy_scales, copy_word_last, copy_word_valid;
    copy_part_t copy_part;
    logic [SEG_W-1:0] copy_segment;
    logic [COL_W-1:0] copy_col;
    logic [ARR_ROWS-1:0][22:0] qk_scale;
    logic word_q_valid;

    op_t op;
    logic available, take, space, pipeline_empty, narrower, branch_slot, layer_ok;
    logic [2:0] length, previous_length;
    logic is_rope, is_residual, is_ffn, direct;
    logic pair_open, rope_busy;
    logic [4:0] rope_wait, hold;

    drain_t taken;
    logic taken_valid, taken_last, taken_lm_free, taken_stores;
    logic [LAYER_W-1:0] free_layer;
    logic [3:0] half_release, lm_release;
    logic [ARR_ROWS-1:0][29:0] lane_acc;
    logic lane_valid;
    op_t lane_op;
    logic [ARR_ROWS-1:0][15:0] lane_mul;
    logic [ARR_ROWS-1:0][3:0] lane_shift;
    meta_t sat_meta, taken_meta, out_meta;
    logic discarded;
    logic [ARR_ROWS-1:0][15:0] result;
    (* ram_style = "distributed" *) meta_t metadata [PP_OUT_DEPTH];
    logic [PTR_W-1:0] meta_wr, meta_rd;
    logic active, out_ready, out_second;
    logic out_rope, write_second, write_fire, write_valid, collect_valid;

    // Copy of the layer scales and exponent tables.
    assign active = rst_n && !clear;
    assign copy_ready = active && copy_allowed && !copying &&
                        mem.half_ok[copy_layer[0]] && mem.half_layer[copy_layer[0]] == copy_layer &&
                        (!scale_ok || scale_layer != copy_layer);
    assign copy_return = word_q_valid && copying;
    assign scale_wr_valid = copy_return && copy_scales;
    assign lut_wr_valid = copy_return && !copy_scales;
    assign copy_wr_data = word_q;
    assign copy_word_valid = copy_read || word_valid;
    always_comb
        case (copy_part)
            HEAD_WORDS: copy_word_last = copy_col == COL_W'(HEAD_SCALES-1);
            RESIDUAL_WORDS: copy_word_last = copy_col == COL_W'(5);
            default: copy_word_last = copy_segment == SEG_W'(SEG_EXP + EXP_WORDS/64) &&
                                      copy_col == COL_W'(EXP_WORDS%64 - 1);
        endcase
    always_ff @(posedge clk) begin
        if (!active) begin
            copying <= 0;
            copy_read <= 0;
            scale_ok <= 0;
        end else begin
            if (copy_valid && copy_ready) begin
                copying <= 1;
                copy_read <= 1;
                scale_ok <= 0;
                scale_layer <= copy_layer;
                copy_part <= HEAD_WORDS;
                copy_segment <= SEG_W'(SEG_HEAD_SCALE);
                copy_col <= 0;
                copy_scales <= 1;
                copy_wr_index <= 0;
            end
            if (copy_read) begin
                copy_col <= copy_col + 1'b1;
                if (&copy_col) copy_segment <= copy_segment + 1'b1;
                if (copy_word_last)
                    case (copy_part)
                        HEAD_WORDS: begin
                            copy_part <= RESIDUAL_WORDS;
                            copy_segment <= SEG_W'(SEG_SCALAR);
                            copy_col <= COL_W'(2);
                        end
                        RESIDUAL_WORDS: begin
                            copy_part <= TABLE_WORDS;
                            copy_segment <= SEG_W'(SEG_EXP);
                            copy_col <= 0;
                        end
                        default: copy_read <= 0;
                    endcase
            end
            if (copy_return) begin
                copy_wr_index <= copy_wr_index + 1'b1;
                if (copy_scales && copy_wr_index == COPY_W'(LAYER_SCALES-1)) begin
                    copy_scales <= 0;
                    copy_wr_index <= 0;
                end
                if (!copy_scales && copy_wr_index == COPY_W'(EXP_WORDS-1)) begin
                    copying <= 0;
                    scale_ok <= 1;
                end
            end
        end
        for (int m = 0; m < ARR_ROWS; ++m)
            if (scale_wr_valid && copy_wr_index == COPY_W'(m))
                qk_scale[m] <= {word_q[31:25],word_q[15:0]};
    end

    // Admission. Results leave in take order, so an item with a shorter branch
    // waits until the pipeline is empty.
    assign op = drn.tag.op;
    assign is_rope = op == OP_Q || op == OP_K;
    assign is_residual = op == OP_O || op == OP_DOWN;
    assign is_ffn = op == OP_GATE || op == OP_UP;
    assign direct = op == OP_PV || op == OP_V;
    always_comb
        if (direct) length = 0;
        else if (is_residual) length = 2;
        else if (is_ffn) length = 3;
        else if (is_rope) length = 4;
        else length = 1;
    assign narrower = length < previous_length && !pipeline_empty;
    assign layer_ok = scale_ok && scale_layer == drn.tag.layer;
    assign available = op == OP_HEAD ?
        LM_SEG_W'(drn.tag.index) * LM_SEG_W'(ARR_GROUPS) + LM_SEG_W'(ARR_GROUPS) <=
            {mem.lm_written,4'b0} :
        layer_ok && (op != OP_PV || (pv_norm.ok && pv_norm.layer == drn.tag.layer &&
                                     pv_norm.token == drn.tag.token));
    assign branch_slot = direct || (branch_ready &&
        (!is_rope || (!rope_busy && pair_open == drn.col[0])));
    assign drn_ready = active && space && available && branch_slot && !narrower && !hold[0];
    assign take = drn_valid && drn_ready;
    assign branch_take = take && !direct;
    assign pv_free = take && op == OP_PV && (&drn.col);

    always_ff @(posedge clk) begin
        if (!active) begin
            previous_length <= 0;
            hold <= 0;
            pair_open <= 0;
            rope_busy <= 0;
            rope_wait <= 0;
        end else begin
            if (take) previous_length <= length;
            // Residual and FFN results reuse their lanes, and up reads twice.
            // The sat register then holds the item until it is consumed.
            hold <= take && (is_residual || is_ffn) ? 5'b11111 : hold >> 1;
            // The next even column may overwrite the held one once all lanes have started.
            rope_wait <= rope_wait - 5'(rope_busy);
            if (rope_wait == 1) rope_busy <= 0;
            if (take && is_rope) begin
                pair_open <= !drn.col[0];
                if (drn.col[0]) begin
                    rope_busy <= 1;
                    rope_wait <= 5'(2*ARR_ROWS-2);
                end
            end
        end
    end

    // Metadata settles for one cycle after the handshake.
    always_ff @(posedge clk) begin
        taken_valid <= active && take;
        if (take) taken <= drn;
    end
    logic [PAIR_W-1:0] tiles;
    always_comb
        case (taken.tag.op)
            OP_GATE, OP_UP: tiles = PAIR_W'(mem.model.ffn >> COL_W);
            OP_Q: tiles = PAIR_W'(mem.model.heads);
            default: tiles = PAIR_W'(mem.model.hidden >> COL_W);
        endcase
    assign taken_last = taken.tag.op == OP_PV ?
        (&taken.col) && COUNT_W'(taken.tag.token) + 1'b1 == mem.start_count :
        linear_last(taken.tag,taken.col,mem.start_count,TILE_W'(tiles));
    // A request has 16 segments. A round of three segments crosses a request
    // boundary iff its final segment is up to two segments after that boundary.
    assign taken_lm_free = taken.tag.op == OP_HEAD && (&taken.col) &&
        4'(4'(taken.tag.index)*4'(ARR_GROUPS) + 4'(ARR_GROUPS)) < 4'(ARR_GROUPS);
    assign taken_stores = taken.tag.op != OP_QK && taken.tag.op != OP_HEAD &&
        (taken.col[0] || !(taken.tag.op == OP_Q || taken.tag.op == OP_K));
    assign taken_meta = '{taken.tag,taken.mask,taken.col,taken_last};
    always_ff @(posedge clk) begin
        if (!active) begin
            half_release <= 0;
            lm_release <= 0;
            meta_wr <= 0;
            meta_rd <= 0;
        end else begin
            half_release <= {half_release[2:0],taken_valid && taken.tag.op == OP_DOWN && taken_last};
            lm_release <= {lm_release[2:0],taken_valid && taken_lm_free};
            if (taken_valid && taken_stores) meta_wr <= meta_wr + 1'b1;
            if (out_fire) meta_rd <= meta_rd + 1'b1;
        end
        if (taken_valid && taken.tag.op == OP_DOWN) free_layer <= taken.tag.layer;
        if (taken_valid && taken_stores) metadata[meta_wr] <= taken_meta;
    end
    assign out_meta = metadata[meta_rd];

    tinyllm_coef_read #(.COEF_RD_LAT(COEF_RD_LAT)) coefficients (
        .clk, .rst_n, .clear, .item_valid(take), .item_tag(drn.tag), .item_col(drn.col),
        .word_valid(copy_word_valid), .word_layer(copy_read ? scale_layer : word_layer),
        .word_segment(copy_read ? copy_segment : word_segment),
        .word_col(copy_read ? copy_col : word_col), .word_q_valid, .word_q,
        .coef_rd_layer(req_layer), .coef_rd_en(req_en), .coef_rd_addr(req_addr),
        .coef_q_data(mem.coef_q_data), .lm_rd_valid(req_lm), .lm_rd_addr(req_lm_addr),
        .lm_q_data(mem.lm_q_data), .qk_scale, .lane_valid, .lane_mul, .lane_shift,
        .prod_valid, .prod
    );
    logic [LAYER_W-1:0] req_layer;
    logic [ARR_ROWS-1:0] req_en;
    logic [ARR_ROWS-1:0][COEF_ADDR_W-1:0] req_addr;
    logic req_lm;
    logic [9:0] req_lm_addr;
    tinyllm_delay #(.WIDTH($bits(op_t)), .LAT(COEF_LAT-1)) op_delay (
        .clk, .in_data(taken.tag.op), .out_data(lane_op)
    );
    tinyllm_delay #(.WIDTH(30*ARR_ROWS), .LAT(COEF_LAT-1)) acc_delay (
        .clk, .in_data(taken.data), .out_data(lane_acc)
    );
    tinyllm_pp_lanes lanes (
        .clk, .rst_n, .clear, .valid(lane_valid), .op(lane_op), .acc(lane_acc), .mul(lane_mul),
        .shift(lane_shift), .recip(pv_norm.recip), .power(pv_norm.power), .sat_valid, .sat(sat.data)
    );
    tinyllm_delay #(.WIDTH($bits(meta_t)), .LAT(P-1)) sat_tag (
        .clk, .in_data(taken_meta), .out_data(sat_meta)
    );
    assign {sat.tag,sat.mask,sat.col,sat_last} = sat_meta;

    logic sat_direct;
    assign sat_direct = sat.tag.op == OP_V || sat.tag.op == OP_PV;
    assign branch_valid = sat_valid && !sat_direct;
    assign discarded = branch_valid && !sat.col[0] && (sat.tag.op == OP_Q || sat.tag.op == OP_K);
    assign result_valid = active && (branch_result_valid || (sat_valid && sat_direct));
    assign result = branch_result_valid ? branch_result : sat.data;
    tinyllm_reserved_fifo #(.WIDTH(16*ARR_ROWS), .DEPTH(PP_OUT_DEPTH)) output_fifo (
        .clk, .rst_n, .kill(clear), .reserve_valid(take), .reserve_ready(space),
        .result_valid, .result_data(result), .discard_valid(discarded),
        .discard_extra(active && branch_done), .pipeline_empty, .out_valid, .out_ready, .out_data(out.data)
    );
    assign {out.tag,out.mask,out.col,out_last} = out_meta;

    // V and K go to the KV collector, everything else to activation memory.
    // A RoPE item holds two columns and is written in two beats.
    assign out_rope = out.tag.op == OP_Q || out.tag.op == OP_K;
    assign write_second = !out_rope || out_second;
    assign collect_valid = out_valid && (out.tag.op == OP_V || out.tag.op == OP_K);
    assign write_valid = out_valid && !(out.tag.op == OP_V || out.tag.op == OP_K);
    assign write_fire = out_valid && (out.tag.op == OP_V || out.tag.op == OP_K ? mem.collect_ready
                                                                                : mem.write_ready);
    assign out_ready = write_fire && write_second;
    assign out_fire = write_fire && write_second;
    assign idle = pipeline_empty && !out_valid;
    always_ff @(posedge clk) begin
        if (!active) out_second <= 0;
        else if (out_rope && write_fire) out_second <= !out_second;
    end

    always_comb begin
        req = '0;
        req.coef_rd_layer = req_layer;
        req.coef_rd_en = req_en;
        req.coef_rd_addr = req_addr;
        req.lm_rd_valid = req_lm;
        req.lm_rd_addr = req_lm_addr;
        // The last read of the half has reached the RAM by now.
        req.half_free = half_release[3];
        req.half_free_layer = free_layer;
        req.lm_free = lm_release[3];
        req.collect_valid = collect_valid;
        req.collect_tag = out.tag;
        req.collect_mask = out.mask;
        req.collect_dim = {out.col[COL_W-1:1],out.col[0] && write_second};
        req.write_valid = write_valid;
        case (out.tag.op)
            OP_PV: req.write_region = 3;
            OP_Q: req.write_region = 2;
            OP_GATE, OP_UP: req.write_region = 4;
            default: req.write_region = 0;
        endcase
        req.write_mask = out.mask;
        for (int m = 0; m < ARR_ROWS; ++m) begin
            req.collect_data[m] = out_second && out_rope ? out.data[m][15:8] : out.data[m][7:0];
            req.write_t[m] = out.tag.op == OP_PV ? out.tag.token : linear_token(out.tag,m);
            req.write_k[m] = out.tag.op == OP_PV ? {(CHAN_W-COL_W)'(m),out.col} :
                                                   linear_channel(out.tag,req.collect_dim,m);
            req.write_data[m] = out_rope ? 16'($signed(req.collect_data[m])) : out.data[m];
        end
    end
endmodule
