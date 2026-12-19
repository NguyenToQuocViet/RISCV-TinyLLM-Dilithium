//------------------------------------------------------------------------------
// Module      : tb_usehint_validation
// Description : Checks canonical hint indices and cumulative counts.
// Author      : Nguyen Van Hung
// Date        : 2026-12-18
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_usehint_validation;
    import mldsa_params_pkg::*;
    logic clk = 0, rst = 1, start = 0, valid_i = 0, ready_i;
    logic poly_valid_i = 0, poly_ready_i, poly_valid_o, poly_ready_o = 1;
    logic malformed_hint;
    logic [2:0] sec_lvl = ML_DSA_44;
    logic [63:0] di = 0;
    logic [95:0] poly0_i = 0, poly1_i = 0, poly_o;
    byte unsigned bytes_in [0:87];
    usehint dut (.*);
    always #5 clk = ~clk;

    task automatic check_case(input logic [2:0] profile, input int scenario);
        int omega, k, length;
        @(negedge clk);
        rst = 1; start = 0; valid_i = 0; sec_lvl = profile;
        omega = profile_omega(profile); k = profile_k(profile); length = omega+k;
        foreach (bytes_in[i]) bytes_in[i] = 0;
        bytes_in[0] = 1; bytes_in[1] = 3; bytes_in[2] = 1;
        for (int p = 0; p < k; p++) bytes_in[omega+p] = p == 0 ? 2 : 3;
        case (scenario)
            1: bytes_in[1] = 1;
            2: bytes_in[1] = 0;
            3: bytes_in[omega+1] = 1;
            4: bytes_in[omega+k-1] = omega+1;
            5: begin
                bytes_in[omega] = 0;
                bytes_in[omega+1] = 2;
            end
            6: foreach (bytes_in[i]) bytes_in[i] = 0;
            default: begin end
        endcase
        @(negedge clk); rst = 0; start = 1;
        @(negedge clk); start = 0;
        for (int n = 0; n < (length+7)/8; n++) begin
            valid_i = 1; di = 0;
            for (int b = 0; b < 8; b++)
                if (8*n+b < length) di[63-8*b -: 8] = bytes_in[8*n+b];
            #1;
            if (!ready_i) $fatal(1, "hint input not ready");
            @(negedge clk);
        end
        valid_i = 0;
        repeat (2) @(negedge clk);
        if (malformed_hint !== (scenario >= 1 && scenario <= 4))
            $fatal(1, "hint validation profile=%0d case=%0d", profile, scenario);
    endtask

    initial begin
        for (int scenario = 0; scenario < 7; scenario++) begin
            check_case(ML_DSA_44, scenario);
            check_case(ML_DSA_65, scenario);
            check_case(ML_DSA_87, scenario);
        end
        $display("PASS: tb_usehint_validation");
        $finish;
    end
endmodule
