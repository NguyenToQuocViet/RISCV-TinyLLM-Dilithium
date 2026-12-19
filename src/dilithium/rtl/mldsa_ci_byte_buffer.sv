//------------------------------------------------------------------------------
// Module      : mldsa_ci_byte_buffer
// Description : Eight-lane byte buffer with unaligned 64-bit access.
// Author      : Nguyen Van Hung
// Date        : 2026-12-18
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module mldsa_ci_byte_buffer #(
    parameter int unsigned BYTES = 4096
) (
    input  logic clk,
    input  logic [15:0] rd_addr,
    output logic [63:0] rd_data,
    input  logic [15:0] wr_addr,
    input  logic [63:0] wr_data,
    input  logic [7:0] wr_mask
);
    localparam int DEPTH = (BYTES + 7) / 8;
    localparam int AW = DEPTH > 1 ? $clog2(DEPTH) : 1;
    logic [7:0] lane_data [0:7];

    for (genvar lane = 0; lane < 8; lane++) begin : lanes
        (* ram_style = "distributed" *) logic [7:0] mem [0:DEPTH-1];
        logic [2:0] rd_offset, wr_offset;
        logic [16:0] rd_byte, wr_byte;
        logic [AW-1:0] rd_row, wr_row;
        assign rd_offset = 3'(lane) - rd_addr[2:0];
        assign wr_offset = 3'(lane) - wr_addr[2:0];
        assign rd_byte = {1'b0, rd_addr} + rd_offset;
        assign wr_byte = {1'b0, wr_addr} + wr_offset;
        assign rd_row = AW'(rd_byte >> 3);
        assign wr_row = AW'(wr_byte >> 3);
        assign lane_data[lane] = rd_byte < BYTES ? mem[rd_row] : 8'd0;
        always_ff @(posedge clk)
            if (wr_mask[wr_offset] && wr_byte < BYTES)
                mem[wr_row] <= wr_data[8*wr_offset +: 8];
    end

    always_comb
        for (int i = 0; i < 8; i++)
            rd_data[8*i +: 8] = lane_data[3'(rd_addr[2:0] + i)];
endmodule
