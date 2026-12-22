// Three 512-bit lanes of prefetched weights. Both ports are registered once, so a read
// issued after a write still sees it. Further latency delays the read address only.
module tinyllm_weight_buffer #(
    parameter int W_LAT = tinyllm_pkg::W_LAT,
    localparam int LANES = tinyllm_pkg::ARR_GROUPS, WORD = 8*tinyllm_pkg::ARR_COLS,
    localparam int DEPTH = tinyllm_pkg::PREFETCH_BYTES / (LANES * WORD / 8),
    localparam int AW = $clog2(DEPTH), LW = $clog2(LANES)
) (
    input logic clk, rst_n, kill,
    input logic weight_valid,
    input logic [LW-1:0] weight_lane,
    input logic [AW-1:0] weight_pos,
    input logic [WORD-1:0] weight_data,
    input logic w_split,
    input logic [LANES-1:0] w_rd_en,
    input logic [LANES-1:0][AW-1:0] w_rd_pos,
    output logic [LANES-1:0] w_g_valid,
    output logic [LANES-1:0][WORD-1:0] w_g_data
);
    localparam int RAM_LAT = W_LAT > 2 ? 2 : W_LAT;
    localparam int CHUNKS = WORD / 36;
    logic [LANES-1:0] wr_valid, valid;
    logic [AW-1:0] wr_pos;
    logic [WORD-1:0] wr_data;
    logic [LANES-1:0][WORD-1:0] data;
    logic split_at_read;
    if (W_LAT > RAM_LAT) begin : g_write_register
        always_ff @(posedge clk) begin
            wr_valid <= !rst_n || kill ? '0 : LANES'(weight_valid) << weight_lane;
            if (weight_valid) begin
                wr_pos <= weight_pos;
                wr_data <= weight_data;
            end
        end
    end else begin : g_write_direct
        assign wr_valid = LANES'(weight_valid) << weight_lane;
        assign wr_pos = weight_pos;
        assign wr_data = weight_data;
    end
    for (genvar lane = 0; lane < LANES; ++lane) begin : g_lane
        logic [CHUNKS-1:0] chunk_valid;
        logic rd_en;
        logic [AW-1:0] rd_pos;
        tinyllm_pipe #(.WIDTH(AW), .LAT(W_LAT-RAM_LAT)) request (
            .clk, .rst_n, .kill, .in_valid(w_rd_en[lane]), .in_data(w_rd_pos[lane]),
            .out_valid(rd_en), .out_data(rd_pos)
        );
        for (genvar chunk = 0; chunk < CHUNKS; ++chunk) begin : g_chunk
            tinyllm_bram_sdp #(.WIDTH(36), .DEPTH(DEPTH), .LAT(RAM_LAT)) ram (
                .clk, .rst_n, .kill, .wr_valid(wr_valid[lane]),
                .wr_addr(wr_pos), .wr_data(wr_data[36*chunk+:36]),
                .rd_valid(rd_en), .rd_addr(rd_pos),
                .out_valid(chunk_valid[chunk]), .out_data(data[lane][36*chunk+:36])
            );
        end
        tinyllm_weight_tail #(.LAT(RAM_LAT)) tail (
            .clk, .rst_n, .kill, .wr_valid(wr_valid[lane]),
            .wr_addr(wr_pos), .wr_data(wr_data[WORD-1:36*CHUNKS]),
            .rd_valid(rd_en), .rd_addr(rd_pos),
            .out_valid(), .out_data(data[lane][WORD-1:36*CHUNKS])
        );
        assign valid[lane] = chunk_valid[0];
    end
    tinyllm_pipe #(.LAT(W_LAT)) mode (
        .clk, .rst_n, .kill, .in_valid(|w_rd_en), .in_data(w_split),
        .out_valid(), .out_data(split_at_read)
    );
    // Common mode reads one lane per cycle and always delivers it to group 0.
    always_comb begin
        w_g_data = data;
        w_g_valid = valid;
        if (!split_at_read) begin
            w_g_valid = LANES'(|valid);
            for (int lane = 1; lane < LANES; ++lane)
                if (valid[lane]) w_g_data[0] = data[lane];
        end
    end
endmodule
