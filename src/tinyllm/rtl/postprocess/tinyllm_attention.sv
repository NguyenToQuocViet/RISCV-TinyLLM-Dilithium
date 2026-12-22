module tinyllm_attention #(
    parameter int QK_LAT = 1,
    parameter int EG_FIFO_DEPTH = 32,
    localparam int HEADS = tinyllm_pkg::MAX_HEADS
) (
    input logic clk, rst_n, clear,
    input logic [tinyllm_pkg::COUNT_W-1:0] previous,
    input logic lut_wr_valid,
    input logic [tinyllm_pkg::COPY_W-1:0] lut_wr_index,
    input logic [31:0] lut_wr_data,
    input logic qk_reserve,
    output logic score_ready,
    input logic qk_valid,
    input tinyllm_pkg::pp_item_t sat,
    output logic qk_done,
    output logic exp_valid,
    input logic exp_ready,
    output logic [HEADS-1:0][7:0] exp_data,
    output tinyllm_pkg::pv_norm_t pv_norm,
    input logic pv_free
);
    import tinyllm_pkg::*;
    localparam int SCORE_LAT = 1, EG_LAT = SCORE_LAT + 2;
    // Dividers work in parallel, each on every DIVIDERS-th head.
    localparam int DIVIDERS = 3, DIV_ROUNDS = (HEADS + DIVIDERS - 1) / DIVIDERS;
    typedef struct packed {
        logic [LAYER_W-1:0] layer;
        logic [TOKEN_W-1:0] token, last_key;
        logic [HEADS-1:0][7:0] maximum;
    } row_t;
    typedef struct packed {
        logic [LAYER_W-1:0] layer;
        logic [TOKEN_W-1:0] token, key, last_key;
        logic in_range, row_end;
        logic [HEADS-1:0][7:0] scores;
    } qk_t;

    qk_t qk_in, qk;
    row_t row, eg_row;
    logic score_busy, row_valid, row_take, score_rd, score_free, eg_active, read_finished;
    logic [TOKEN_W-1:0] read_key;
    logic [HEADS-1:0][7:0] point;
    logic score_q_valid, last_read_q, diff_valid, last_diff, eg_valid, eg_last;
    logic eg_space;
    logic [HEADS-1:0][7:0] differences, e;
    logic [HEADS-1:0][16:0] running_sum, next_sum;
    logic den_valid, den_pending, div_issue;
    logic [DIVIDERS-1:0] div_ready, div_result;
    logic [$clog2(DIV_ROUNDS)-1:0] div_round, result_round;
    logic [DIVIDERS-1:0][16:0] recip;
    logic [DIVIDERS-1:0][4:0] power;

    assign score_ready = rst_n && !clear && !score_busy;
    // Codes past the last key of the row are padding of its last 64-key block.
    always_comb begin
        qk_in.layer = sat.tag.layer;
        qk_in.token = sat.tag.token;
        qk_in.key = {sat.tag.index[TOKEN_W-COL_W-1:0],sat.col};
        qk_in.last_key = TOKEN_W'(previous + COUNT_W'(sat.tag.token));
        qk_in.in_range = qk_in.key <= qk_in.last_key;
        qk_in.row_end = (&sat.col) && qk_in.key >= qk_in.last_key;
        for (int h = 0; h < HEADS; ++h) qk_in.scores[h] = sat.data[h][7:0];
    end
    tinyllm_pipe #(.WIDTH($bits(qk_t)), .LAT(QK_LAT)) qk_pipeline (
        .clk, .rst_n, .kill(clear), .in_valid(qk_valid), .in_data(qk_in),
        .out_valid(qk_done), .out_data(qk)
    );
    for (genvar h = 0; h < HEADS; ++h) begin : g_exp
        (* ram_style = "distributed" *) logic [31:0] lut [32];
        logic [7:0] difference;
        logic [31:0] lut_word;

        assign difference = eg_row.maximum[h] - point[h];
        always_ff @(posedge clk) begin
            if (score_q_valid) differences[h] <= difference;
            if (lut_wr_valid && lut_wr_index[COPY_W-1:5] == (COPY_W-5)'(h))
                lut[lut_wr_index[4:0]] <= lut_wr_data;
            if (diff_valid) begin
                if (differences[h][7]) e[h] <= 0;
                else e[h] <= 8'(lut_word >> (8*differences[h][1:0]));
            end
        end
        assign lut_word = lut[differences[h][6:2]];
        assign next_sum[h] = running_sum[h] + 17'(e[h]);
        always_ff @(posedge clk) begin
            if (row_take) running_sum[h] <= 0;
            else if (eg_valid) running_sum[h] <= next_sum[h];
            if (qk_done && qk.in_range &&
                (qk.key == 0 || $signed(qk.scores[h]) > $signed(row.maximum[h])))
                row.maximum[h] <= qk.scores[h];
        end
    end

    tinyllm_bram_sdp #(.WIDTH(8*HEADS), .DEPTH(L_MAX)) score_store (
        .clk, .rst_n, .kill(clear), .wr_valid(qk_done && qk.in_range),
        .wr_addr(qk.key), .wr_data(qk.scores), .rd_valid(score_rd),
        .rd_addr(read_key), .out_valid(score_q_valid), .out_data(point)
    );
    // The sums stay in place until every divider has loaded its last head.
    assign row_take = row_valid && !eg_active && !den_pending && !clear;
    assign score_rd = eg_active && eg_space && !read_finished;
    assign score_free = score_rd && read_key == eg_row.last_key;
    tinyllm_pipe #(.WIDTH(1), .LAT(SCORE_LAT)) score_read_tag (
        .clk, .rst_n, .kill(clear), .in_valid(score_rd), .in_data(score_free),
        .out_valid(), .out_data(last_read_q)
    );
    tinyllm_pipe #(.WIDTH(1), .LAT(1)) difference_tag (
        .clk, .rst_n, .kill(clear), .in_valid(score_q_valid), .in_data(last_read_q),
        .out_valid(diff_valid), .out_data(last_diff)
    );
    tinyllm_pipe #(.WIDTH(1), .LAT(EG_LAT-SCORE_LAT-1)) exp_tag (
        .clk, .rst_n, .kill(clear), .in_valid(diff_valid), .in_data(last_diff),
        .out_valid(eg_valid), .out_data(eg_last)
    );
    tinyllm_reserved_fifo #(.WIDTH(8*HEADS), .DEPTH(EG_FIFO_DEPTH)) exp_fifo (
        .clk, .rst_n, .kill(clear), .reserve_valid(score_rd), .reserve_ready(eg_space),
        .result_valid(eg_valid), .result_data(e), .discard_valid(1'b0), .discard_extra(1'b0),
        .pipeline_empty(), .out_valid(exp_valid), .out_ready(exp_ready), .out_data(exp_data)
    );

    assign den_valid = eg_valid && eg_last;
    assign div_issue = !clear && den_pending && (&div_ready) && (div_round != 0 || !pv_norm.ok);
    for (genvar d = 0; d < DIVIDERS; ++d) begin : g_divide
        logic [16:0] sum;
        always_comb begin
            sum = running_sum[d];
            for (int i = 1; i < DIV_ROUNDS; ++i)
                if (int'(div_round) == i && i*DIVIDERS+d < HEADS) sum = running_sum[i*DIVIDERS+d];
        end
        tinyllm_pv_divide divide (
            .clk, .rst_n, .clear, .in_valid(div_issue), .ready(div_ready[d]), .sum,
            .out_valid(div_result[d]), .recip(recip[d]), .power(power[d])
        );
    end

    always_ff @(posedge clk) begin
        if (!rst_n || clear) begin
            score_busy <= 0;
            row_valid <= 0;
            eg_active <= 0;
            den_pending <= 0;
            div_round <= 0;
            result_round <= 0;
            pv_norm.ok <= 0;
        end else begin
            if (qk_reserve) score_busy <= 1;
            if (score_free) score_busy <= 0;
            if (qk_done && qk.row_end) begin
                row_valid <= 1;
                row.layer <= qk.layer;
                row.token <= qk.token;
                row.last_key <= qk.last_key;
            end
            if (row_take) begin
                row_valid <= 0;
                eg_row <= row;
                eg_active <= 1;
                read_key <= 0;
                read_finished <= 0;
            end
            if (score_rd) read_key <= read_key + 1'b1;
            if (score_free) read_finished <= 1;
            if (den_valid) begin
                eg_active <= 0;
                den_pending <= 1;
            end
            if (div_issue) begin
                if (div_round == 0) begin
                    pv_norm.layer <= eg_row.layer;
                    pv_norm.token <= eg_row.token;
                end
                if (int'(div_round) == DIV_ROUNDS-1) begin
                    div_round <= 0;
                    den_pending <= 0;
                end else div_round <= div_round + 1'b1;
            end
            if (pv_free) pv_norm.ok <= 0;
            if (div_result[0]) begin
                if (int'(result_round) == DIV_ROUNDS-1) begin
                    result_round <= 0;
                    pv_norm.ok <= 1;
                end else result_round <= result_round + 1'b1;
            end
        end
        for (int h = 0; h < HEADS; ++h)
            if (div_result[0] && int'(result_round) == h / DIVIDERS) begin
                pv_norm.recip[h] <= recip[h%DIVIDERS];
                pv_norm.power[h] <= power[h%DIVIDERS];
            end
    end
endmodule
