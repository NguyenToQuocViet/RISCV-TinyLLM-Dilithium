//------------------------------------------------------------------------------
// Module      : tb_keccak_round
// Description : Tests one Keccak-f round.
// Author      : Nguyen Van Hung
// Date        : 2026-10-31
//------------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_keccak_round;
    logic [1599:0] rin;
    logic [63:0] rc;
    logic [1599:0] rout;
    logic [4:0] round_index;
    logic [63:0] round_constant;

    keccak_round dut (.*);
    keccak_cons constants (.addr(round_index), .rc(round_constant));

    initial begin
        rin = '0;
        rc = 64'h0000_0000_0000_0001;
        #1;
        if (rout[1599 -: 64] !== rc || rout[1535:0] !== '0)
            $fatal(1, "Keccak iota mapping failed for an all-zero state");
        rin = '0;
        for (int i = 0; i < 24; i++) begin
            round_index = 5'(i);
            #1; rc = round_constant;
            #1; rin = rout;
        end
        if (rin[1599 -: 64] !== 64'hf1258f7940e1dde7)
            $fatal(1, "Keccak-f zero-state permutation mismatch: %h", rin[1599 -: 64]);
        $display("PASS: tb_keccak_round");
        $finish;
    end
endmodule
