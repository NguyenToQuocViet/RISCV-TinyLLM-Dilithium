// Rescales the embedding records into residual codes and sums their squares per token.
module tinyllm_embedding #(
    localparam int EMB_LAT = 5,
    parameter int EMB_FIFO_DEPTH = EMB_LAT + 2
) (
    input logic clk, rst_n, clear,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output tinyllm_pkg::total_t total,
    input logic sum_done,
    output logic busy
);
    import tinyllm_pkg::*;
    // Largest total of one token: every code is -128.
    localparam int SUM_W = $clog2(MAX_HIDDEN*2**14 + 1);
    typedef struct packed {logic token_start, token_end, last;} flags_t;
    logic issue, space, reading, x_valid, y_valid, write_fire, last_write;
    logic writes_done, sums_done, last_token, last_channel;
    logic [TOKEN_W-1:0] token, y_token;
    logic [HIDDEN_W-1:0] channel, y_channel;
    flags_t x_flags, square_1, square_2;
    logic valid_1, valid_2;
    logic [7:0] y;

    assign last_channel = channel == HIDDEN_W'(MAX_HIDDEN-1);
    assign last_token = COUNT_W'(token) + 1'b1 == mem.start_count;
    assign issue = busy && reading && space && mem.record_ready[token[0]];
    tinyllm_pipe #(.WIDTH($bits(flags_t)), .LAT(EMB_LAT)) item_flags (
        .clk, .rst_n, .kill(clear), .in_valid(issue),
        .in_data({channel == 0,last_channel,last_channel && last_token}),
        .out_valid(x_valid), .out_data(x_flags)
    );

    // Requantization with a shift of 15 to 18. The bias is half of the shift.
    logic code_valid;
    logic [1:0] shift, shift_1, shift_2, shift_3;
    logic signed [7:0] code_1, x, x_1;
    logic [15:0] mul_1;
    logic [17:14] half_2;
    logic signed [24:0] code_mul;
    (* use_dsp = "yes" *) logic signed [24:0] scaled;
    logic signed [9:0] rounded;
    logic tie;
    logic signed [15:0] squared;
    (* use_dsp = "yes" *) logic [SUM_W-1:0] running_sum;
    assign code_valid = mem.record_q_valid;
    assign shift = 2'(bounded_shift(8'($signed(mem.record_q_scale[31:25])), 15, 18) - 8'sd15);
    always_ff @(posedge clk) begin
        if (code_valid) begin
            code_1 <= $signed(mem.record_q_data);
            mul_1 <= mem.record_q_scale[15:0];
            shift_1 <= shift;
        end
        code_mul <= code_1 * $signed({1'b0,mul_1});
        for (int s = 0; s < 4; ++s) half_2[14+s] <= shift_1 == 2'(s);
        shift_2 <= shift_1;
        scaled <= code_mul + $signed({7'b0,half_2,14'b0});
        shift_3 <= shift_2;
    end
    always_comb begin
        rounded = 10'(scaled >>> (5'd15 + 5'(shift_3)));
        tie = scaled[14:0] == 0 && (shift_3 == 0 || !scaled[15]) && (!shift_3[1] || !scaled[16]) &&
              (shift_3 != 3 || !scaled[17]);
        if (tie) rounded[0] = 0;
    end
    always_ff @(posedge clk)
        x <= rounded[9:7] == {3{rounded[9]}} ? rounded[7:0] : {rounded[9],{7{!rounded[9]}}};

    logic total_valid, total_last;
    logic [SUM_BANKS-1:0] total_bank;
    logic [SUM_ROW_W-1:0] total_row;
    // The sum of a token is complete two cycles after its last square enters the multiplier.
    always_ff @(posedge clk) begin
        valid_1 <= rst_n && !clear && x_valid;
        valid_2 <= rst_n && !clear && valid_1;
        if (x_valid) {x_1,square_1} <= {x,x_flags};
        if (valid_1) begin
            squared <= x_1 * x_1;
            square_2 <= square_1;
        end
        if (valid_2) running_sum <= $signed(square_2.token_start ? SUM_W'(0) : running_sum) + SUM_W'(squared);
        total_valid <= rst_n && !clear && valid_2 && square_2.token_end;
        total_last <= square_2.last;
        if (busy) begin
            if (total_valid) begin
                total_bank <= {total_bank[SUM_BANKS-2:0],total_bank[SUM_BANKS-1]};
                if (total_bank[SUM_BANKS-1]) total_row <= total_row + 1'b1;
            end
        end else begin
            total_bank <= SUM_BANKS'(1);
            total_row <= '0;
        end
    end
    assign total = '{total_valid,total_last,total_bank,total_row,32'(running_sum)};

    tinyllm_reserved_fifo #(.WIDTH(8), .DEPTH(EMB_FIFO_DEPTH)) output_fifo (
        .clk, .rst_n, .kill(clear), .reserve_valid(issue), .reserve_ready(space),
        .result_valid(x_valid), .result_data(x),
        .discard_valid(1'b0), .discard_extra(1'b0), .pipeline_empty(),
        .out_valid(y_valid), .out_ready(mem.write_ready), .out_data(y)
    );
    assign write_fire = y_valid && mem.write_ready;
    assign last_write = write_fire && y_channel == HIDDEN_W'(MAX_HIDDEN-1) &&
                        COUNT_W'(y_token) + 1'b1 == mem.start_count;
    always_comb begin
        req = '0;
        req.emb_ready = rst_n && !clear && mem.model_ok && !busy;
        req.emb_done = busy && !clear && (writes_done || last_write) && (sums_done || sum_done);
        req.record_rd_valid = issue;
        req.record_rd_slot = token[0];
        req.record_rd_index = channel;
        req.write_valid = y_valid;
        req.write_mask[0] = 1;
        for (int m = 0; m < ARR_ROWS; ++m) begin
            req.write_t[m] = y_token;
            req.write_k[m] = CHAN_W'(y_channel);
            req.write_data[m] = 16'($signed(y));
        end
    end

    always_ff @(posedge clk) begin
        if (!rst_n || clear) begin
            busy <= 0;
            reading <= 0;
            writes_done <= 0;
            sums_done <= 0;
        end else if (mem.emb_valid && req.emb_ready) begin
            busy <= 1;
            reading <= 1;
            writes_done <= 0;
            sums_done <= 0;
        end else begin
            if (issue && last_channel && last_token) reading <= 0;
            if (last_write) writes_done <= 1;
            if (sum_done) sums_done <= 1;
            if (req.emb_done) busy <= 0;
        end
        if (!busy) begin
            token <= '0;
            channel <= '0;
            y_token <= '0;
            y_channel <= '0;
        end else begin
            if (issue) begin
                channel <= last_channel ? '0 : channel + 1'b1;
                if (last_channel) token <= token + 1'b1;
            end
            if (write_fire) begin
                y_channel <= y_channel == HIDDEN_W'(MAX_HIDDEN-1) ? '0 : y_channel + 1'b1;
                if (y_channel == HIDDEN_W'(MAX_HIDDEN-1)) y_token <= y_token + 1'b1;
            end
        end
    end
endmodule
