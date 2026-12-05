//------------------------------------------------------------------------------
// Module      : tb_gen_c
// Description : Tests challenge generation.
// Author      : Nguyen Van Hung
// Date        : 2026-11-17
//------------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_gen_c;
    import mldsa_params_pkg::*;

    logic clk = 1'b0;
    logic start, rst, mode, valid_i, ready_i, valid_o, ready_o, ch_read, done_sampler;
    logic [2:0] sec_lvl;
    logic [63:0] seed_i, ch, din, dout;
    logic [91:0] samples;
    logic rst_k, src_ready, src_read, dst_write, dst_ready;

    gen_c dut (.*);
    always #5 clk = ~clk;

    task automatic check_ctilde_length(
        input logic [2:0] profile,
        input int unsigned words,
        input int unsigned bits
    );
        rst = 1'b1; start = 1'b0; mode = 1'b1; sec_lvl = profile; valid_i = 1'b0;
        seed_i = '0; ready_o = 1'b1; ch_read = 1'b0; dout = '0; src_read = 1'b0; dst_write = 1'b0;
        @(posedge clk); #1;
        rst = 1'b0;
        start = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;
        for (int i = 0; i < words; i++) begin
            valid_i = 1'b1;
            seed_i = 64'hC0 + i;
            #1;
            if (!ready_i) $fatal(1, "gen-C did not accept c-tilde word %0d", i);
            @(posedge clk); #1;
        end
        valid_i = 1'b0;
        if (src_ready || din !== {32'he0008000, bits})
            $fatal(1, "gen-C c-tilde length failed for profile %0d", profile);
    endtask

    initial begin
        check_ctilde_length(ML_DSA_44, 4, 256);
        check_ctilde_length(ML_DSA_65, 6, 384);
        check_ctilde_length(ML_DSA_87, 8, 512);
        $display("PASS: tb_gen_c");
        $finish;
    end
endmodule
