module tinyllm_weight_buffer #(
    parameter int W_LAT = 1
) (
    input logic clk, rst_n, kill,
    input logic weight_valid,
    input logic [1:0] weight_lane,
    input logic [9:0] weight_pos,
    input logic [511:0] weight_data,
    input logic w_split,
    input logic [2:0] w_rd_en,
    input logic [2:0][9:0] w_rd_pos,
    output logic [2:0] w_g_valid,
    output logic [2:0][511:0] w_g_data
);
    logic [2:0] valid;
    logic [2:0][511:0] data;
    logic split_at_read;
    for (genvar lane = 0; lane < 3; ++lane) begin : g_lane
        logic [13:0] chunk_valid;
        for (genvar chunk = 0; chunk < 14; ++chunk) begin : g_chunk
            tinyllm_bram_sdp #(.WIDTH(36), .DEPTH(1024), .LAT(W_LAT)) ram (
                .clk, .rst_n, .kill, .wr_valid(weight_valid && weight_lane == 2'(lane)),
                .wr_addr(weight_pos), .wr_data(weight_data[36*chunk+:36]),
                .rd_valid(w_rd_en[lane]), .rd_addr(w_rd_pos[lane]),
                .out_valid(chunk_valid[chunk]), .out_data(data[lane][36*chunk+:36])
            );
        end
        tinyllm_weight_tail #(.LAT(W_LAT)) tail (
            .clk, .rst_n, .kill, .wr_valid(weight_valid && weight_lane == 2'(lane)),
            .wr_addr(weight_pos), .wr_data(weight_data[511:504]),
            .rd_valid(w_rd_en[lane]), .rd_addr(w_rd_pos[lane]),
            .out_valid(), .out_data(data[lane][511:504])
        );
        assign valid[lane] = chunk_valid[0];
    end
    tinyllm_pipe #(.LAT(W_LAT)) mode (
        .clk, .rst_n, .kill, .in_valid(|w_rd_en), .in_data(w_split),
        .out_valid(), .out_data(split_at_read)
    );
    always_comb begin
        w_g_data = data;
        w_g_valid = valid;
        if (!split_at_read) begin
            w_g_valid = {2'b0,|valid};
            w_g_data = '0;
            for (int lane = 0; lane < 3; ++lane)
                if (valid[lane]) w_g_data[0] |= data[lane];
        end
    end
endmodule
