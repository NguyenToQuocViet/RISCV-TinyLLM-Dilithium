module tinyllm_embedding #(
    parameter int EMB_LAT = 4,
    parameter int EMB_FIFO_DEPTH = EMB_LAT + 2
) (
    input logic clk, rst_n, clear,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output tinyllm_pkg::square_t square,
    input logic sum_done,
    output logic busy
);
    import tinyllm_pkg::*;
    logic issue, space, reading, x_valid, y_valid, last_write;
    logic writes_done, sums_done;
    logic [8:0] token, x_token, y_token;
    logic [9:0] channel, x_channel, y_channel;
    logic [23:0] running_sum, next_sum;
    logic [14:0] squared;
    logic signed [23:0] converted;
    logic signed [7:0] x, y;

    assign issue = busy && reading && space && mem.record_ready[token[0]];
    tinyllm_requant_datapath #(.Q_W(8), .S_MIN(15), .S_MAX(18), .LAT(EMB_LAT-1)) convert (
        .clk, .rst_n, .kill(clear), .in_valid(mem.record_q_valid),
        .q($signed(mem.record_q_data)), .mul(mem.record_q_scale[15:0]),
        .shift_offset(2'(bounded_shift(8'($signed(mem.record_q_scale[31:25])), 15, 18) - 8'sd15)),
        .out_valid(x_valid), .out_data(converted)
    );
    tinyllm_sat #(.IN_W(24), .OUT_W(8)) clip (
        .clk, .rst_n, .kill(clear), .in_valid(x_valid), .in_data(converted),
        .out_valid(), .out_data(x)
    );
    tinyllm_pipe #(.WIDTH(19), .LAT(EMB_LAT)) coordinates (
        .clk, .rst_n, .kill(clear), .in_valid(issue), .in_data({token,channel}),
        .out_valid(), .out_data({x_token,x_channel})
    );
    tinyllm_reserved_fifo #(.WIDTH(27), .DEPTH(EMB_FIFO_DEPTH)) output_fifo (
        .clk, .rst_n, .kill(clear), .reserve_valid(issue), .reserve_ready(space),
        .result_valid(x_valid), .result_data({x_token,x_channel,x}),
        .discard_valid(1'b0), .discard_extra(1'b0), .pipeline_empty(),
        .out_valid(y_valid), .out_ready(mem.write_ready), .out_data({y_token,y_channel,y})
    );

    assign squared = 15'(x * x);
    assign next_sum = (x_channel == 0 ? 24'd0 : running_sum) + 24'(squared);
    always_comb begin
        square = '0;
        square.valid = x_valid && x_channel == 575;
        square.replace = 1;
        square.last = 10'(x_token) + 10'd1 == mem.start_count;
        square.mask[0] = 1;
        square.token[0] = x_token;
        square.data[0] = 32'(next_sum);
    end

    assign last_write = y_valid && mem.write_ready && y_channel == 575 &&
                        10'(y_token) + 10'd1 == mem.start_count;
    always_comb begin
        req = '0;
        req.emb_ready = rst_n && !clear && mem.model_ok && !busy;
        req.emb_done = busy && !clear && (writes_done || last_write) && (sums_done || sum_done);
        req.record_rd_valid = issue;
        req.record_rd_slot = token[0];
        req.record_rd_index = channel;
        req.write_valid = y_valid;
        req.write_mask[0] = 1;
        req.write_t[0] = y_token;
        req.write_k[0] = 11'(y_channel);
        req.write_data[0] = 16'(y);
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
            token <= 0;
            channel <= 0;
            writes_done <= 0;
            sums_done <= 0;
        end else begin
            if (issue) begin
                if (channel == 575) begin
                    token <= token + 1'b1;
                    channel <= 0;
                    if (10'(token) + 10'd1 == mem.start_count) reading <= 0;
                end else channel <= channel + 1'b1;
            end
            if (x_valid) running_sum <= next_sum;
            if (last_write) writes_done <= 1;
            if (sum_done) sums_done <= 1;
            if (req.emb_done) busy <= 0;
        end
    end
endmodule
