//------------------------------------------------------------------------------
// Module      : tb_mldsa_ci_poly_bank
// Description : Tests both RAM ports and read-before-write behavior.
// Author      : Nguyen Van Hung
// Date        : 2026-12-18
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_mldsa_ci_poly_bank;
    localparam int DEPTH = 4096;
    logic clk = 0, ena = 0, enb = 0, wea = 0, web = 0;
    logic [11:0] addra = 0, addrb = 0;
    logic [95:0] dina = 0, dinb = 0, douta, doutb;
    logic [95:0] reference_mem [0:DEPTH-1];
    logic [95:0] expected_a, expected_b;
    mldsa_ci_poly_bank dut (.*);
    always #5 clk = ~clk;

    initial begin
        for (int i = 0; i < DEPTH; i += 2) begin
            @(negedge clk);
            ena = 1; enb = 1; wea = 1; web = 1;
            addra = i; addrb = i+1;
            dina = {32'(i), 32'h13579bdf, 32'h02468ace};
            dinb = {32'(i+1), 32'h89abcdef, 32'h76543210};
            reference_mem[i] = dina; reference_mem[i+1] = dinb;
        end
        @(negedge clk);
        wea = 0; web = 0;
        for (int i = 0; i < DEPTH; i += 2) begin
            addra = i; addrb = i+1;
            @(posedge clk); #1;
            if (douta !== reference_mem[i] || doutb !== reference_mem[i+1])
                $fatal(1, "RAM read mismatch at %0d", i);
            @(negedge clk);
        end
        for (int i = 0; i < 1000; i++) begin
            addra = $urandom_range(0, DEPTH-1);
            addrb = addra ^ 12'h801;
            wea = $urandom_range(0, 1); web = $urandom_range(0, 1);
            dina = {$urandom, $urandom, $urandom};
            dinb = {$urandom, $urandom, $urandom};
            expected_a = reference_mem[addra]; expected_b = reference_mem[addrb];
            @(posedge clk); #1;
            if (douta !== expected_a || doutb !== expected_b)
                $fatal(1, "RAM read-before-write mismatch at iteration %0d", i);
            if (wea) reference_mem[addra] = dina;
            if (web) reference_mem[addrb] = dinb;
            @(negedge clk);
        end
        ena = 0; enb = 0;
        expected_a = douta; expected_b = doutb;
        repeat (3) @(posedge clk);
        #1;
        if (douta !== expected_a || doutb !== expected_b)
            $fatal(1, "disabled RAM ports did not hold output");
        $display("PASS: tb_mldsa_ci_poly_bank");
        $finish;
    end
endmodule
