module tinyllm_attention #(
    parameter int QK_LAT = 1,
    parameter int EG_FIFO_DEPTH = 32
) (
    input logic clk, rst_n, clear,
    input logic [9:0] previous,
    input logic lut_wr_valid,
    input logic [8:0] lut_wr_index,
    input logic [31:0] lut_wr_data,
    input logic qk_reserve,
    output logic score_ready,
    input logic qk_valid,
    input tinyllm_pkg::pp_item_t sat,
    output logic qk_done,
    output logic exp_valid,
    input logic exp_ready,
    output logic [8:0][7:0] exp_data,
    output tinyllm_pkg::pv_norm_t pv_norm,
    input logic pv_free
);
    import tinyllm_pkg::*;
    localparam int SCORE_LAT = 1, EG_LAT = SCORE_LAT + 2;
    typedef struct packed {
        logic [4:0] layer;
        logic [8:0] token;
        logic [9:0] keys;
        logic [8:0][7:0] maximum;
    } row_t;

    pp_item_t qk;
    row_t row, eg_row;
    logic score_busy, row_valid, row_take, score_rd, score_free, eg_active, read_finished;
    logic [8:0] qk_key, read_key;
    logic [9:0] keys;
    logic [8:0][7:0] scores, point;
    logic score_q_valid, last_read_q, diff_valid, last_diff, eg_valid, eg_last;
    logic eg_space;
    logic [8:0][7:0] differences, e;
    logic [8:0][16:0] running_sum, next_sum, sums;
    logic den_valid, den_pending, div_issue, div_result, div_busy;
    logic [3:0] div_head, result_head;
    logic [16:0] recip;
    logic [4:0] power;

    assign score_ready = rst_n && !clear && !score_busy;
    assign qk_key = {qk.tag.index[2:0],qk.col};
    assign keys = previous + 10'(qk.tag.token) + 10'd1;
    tinyllm_pipe #(.WIDTH($bits(pp_item_t)), .LAT(QK_LAT)) qk_pipeline (
        .clk, .rst_n, .kill(clear), .in_valid(qk_valid), .in_data(sat),
        .out_valid(qk_done), .out_data(qk)
    );
    for (genvar h = 0; h < 9; ++h) begin : g_exp
        (* ram_style = "distributed" *) logic [31:0] lut [32];
        logic [7:0] difference;
        logic [31:0] lut_word;

        assign scores[h] = qk.data[h][7:0];
        assign difference = eg_row.maximum[h] - point[h];
        tinyllm_pipe #(.WIDTH(8), .LAT(1)) difference_stage (
            .clk, .rst_n, .kill(clear), .in_valid(score_q_valid), .in_data(difference),
            .out_valid(), .out_data(differences[h])
        );
        always_ff @(posedge clk) begin
            if (lut_wr_valid && lut_wr_index[8:5] == 4'(h))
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
            if (eg_valid) running_sum[h] <= next_sum[h];
            if (qk_done && 10'(qk_key) < keys &&
                (qk_key == 0 || $signed(scores[h]) > $signed(row.maximum[h])))
                row.maximum[h] <= scores[h];
        end
    end

    tinyllm_bram_sdp #(.WIDTH(72), .DEPTH(512)) score_store (
        .clk, .rst_n, .kill(clear), .wr_valid(qk_done && 10'(qk_key) < keys),
        .wr_addr(qk_key), .wr_data(scores), .rd_valid(score_rd),
        .rd_addr(read_key), .out_valid(score_q_valid), .out_data(point)
    );
    assign row_take = row_valid && !eg_active && !den_pending && !clear;
    assign score_rd = eg_active && eg_space && 10'(read_key) < eg_row.keys && !read_finished;
    assign score_free = score_rd && 10'(read_key) + 10'd1 == eg_row.keys;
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
    tinyllm_reserved_fifo #(.WIDTH(72), .DEPTH(EG_FIFO_DEPTH)) exp_fifo (
        .clk, .rst_n, .kill(clear), .reserve_valid(score_rd), .reserve_ready(eg_space),
        .result_valid(eg_valid), .result_data(e), .discard_valid(1'b0), .discard_extra(1'b0),
        .pipeline_empty(), .out_valid(exp_valid), .out_ready(exp_ready), .out_data(exp_data)
    );

    assign den_valid = eg_valid && eg_last;
    assign div_issue = !clear && den_pending && (div_head != 0 || (!div_busy && !pv_norm.ok));
    tinyllm_pv_divide divide (
        .clk, .rst_n, .clear, .in_valid(div_issue), .sum(sums[div_head]),
        .out_valid(div_result), .recip, .power
    );
    tinyllm_pipe #(.WIDTH(4), .LAT(19)) divide_tag (
        .clk, .rst_n, .kill(clear), .in_valid(div_issue), .in_data(div_head),
        .out_valid(), .out_data(result_head)
    );

    logic [4:0] sum_layer;
    logic [8:0] sum_token;
    always_ff @(posedge clk) begin
        if (!rst_n || clear) begin
            score_busy <= 0;
            row_valid <= 0;
            eg_active <= 0;
            den_pending <= 0;
            div_head <= 0;
            div_busy <= 0;
            pv_norm.ok <= 0;
        end else begin
            if (qk_reserve) score_busy <= 1;
            if (score_free) score_busy <= 0;
            if (qk_done && qk.col == 63 && 10'(qk_key) + 10'd1 >= keys) begin
                row_valid <= 1;
                row.layer <= qk.tag.layer;
                row.token <= qk.tag.token;
                row.keys <= keys;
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
                sums <= next_sum;
                sum_layer <= eg_row.layer;
                sum_token <= eg_row.token;
            end
            if (div_issue) begin
                if (div_head == 0) begin
                    div_busy <= 1;
                    pv_norm.layer <= sum_layer;
                    pv_norm.token <= sum_token;
                end
                div_head <= div_head == 8 ? 4'd0 : div_head + 1'b1;
                if (div_head == 8) den_pending <= 0;
            end
            if (pv_free) pv_norm.ok <= 0;
            if (div_result) begin
                pv_norm.recip[result_head] <= recip;
                pv_norm.power[result_head] <= power;
                if (result_head == 8) begin
                    pv_norm.ok <= 1;
                    div_busy <= 0;
                end
            end
        end
    end
endmodule
