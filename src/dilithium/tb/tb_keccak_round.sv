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

    keccak_round dut (.*);

    initial begin
        rin = '0;
        rc = 64'h0000_0000_0000_0001;
        #1;
        if (rout[1599 -: 64] !== rc || rout[1535:0] !== '0)
            $fatal(1, "Keccak iota mapping failed for an all-zero state");
        $display("PASS: tb_keccak_round");
        $finish;
    end
endmodule
