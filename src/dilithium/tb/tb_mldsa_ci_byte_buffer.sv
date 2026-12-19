//------------------------------------------------------------------------------
// Module      : tb_mldsa_ci_byte_buffer
// Description : Checks unaligned reads, masked writes and buffer bounds.
// Author      : Nguyen Van Hung
// Date        : 2026-12-18
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_mldsa_ci_byte_buffer;
    localparam int BYTES = 4093;
    logic clk = 0;
    logic [15:0] rd_addr = 0, wr_addr = 0;
    logic [63:0] rd_data, wr_data = 0;
    logic [7:0] wr_mask = 0;
    byte unsigned expected [0:BYTES-1];
    mldsa_ci_byte_buffer #(.BYTES(BYTES)) dut (.*);
    always #5 clk = ~clk;

    task automatic write_bytes(input int addr, input logic [63:0] data,
                               input logic [7:0] mask);
        @(negedge clk);
        wr_addr = 16'(addr); wr_data = data; wr_mask = mask;
        @(posedge clk);
        for (int i = 0; i < 8; i++)
            if (mask[i] && addr + i < BYTES) expected[addr+i] = data[8*i +: 8];
        @(negedge clk);
        wr_mask = 0;
    endtask

    task automatic check_bytes(input int addr);
        rd_addr = 16'(addr);
        #1;
        for (int i = 0; i < 8; i++)
            if (rd_data[8*i +: 8] !== (addr+i < BYTES ? expected[addr+i] : 8'd0))
                $fatal(1, "buffer mismatch address %0d lane %0d", addr, i);
    endtask

    initial begin
        for (int a = 0; a < BYTES; a += 8)
            write_bytes(a, 64'h8877665544332211 ^ a, 8'hff);
        for (int a = 0; a < BYTES; a++) check_bytes(a);
        for (int k = 0; k < 256; k++) begin
            write_bytes(8+k, 64'hfedcba9876543210 ^ k, 8'(k));
            check_bytes(k); check_bytes(8+k); check_bytes(16+k);
        end
        write_bytes(BYTES-4, 64'h12345678abcdef01, 8'hff);
        check_bytes(BYTES-8); check_bytes(BYTES-4); check_bytes(BYTES);
        $display("PASS: tb_mldsa_ci_byte_buffer");
        $finish;
    end
endmodule
