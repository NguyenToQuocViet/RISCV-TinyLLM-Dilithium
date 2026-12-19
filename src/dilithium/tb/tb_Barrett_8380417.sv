//------------------------------------------------------------------------------
// Module      : tb_Barrett_8380417
// Description : Tests Barrett reduction against exact division by q using
//               directed and random 46-bit products.
// Author      : Nguyen Van Hung
// Date        : 2026-10-28
//------------------------------------------------------------------------------
`timescale 1ns/1ps
module tb_Barrett_8380417;
    localparam longint unsigned Q = 64'd8380417;
    logic clock = 1'b0;
    logic reset;
    logic io_in_ready, io_in_valid;
    logic [45:0] io_in_bits;
    logic io_out_ready, io_out_valid;
    logic [22:0] io_out_bits_remainder;
    logic [23:0] io_out_bits_quotient;
    longint unsigned expected_q [$];
    longint unsigned expected_r [$];
    int unsigned errors = 0;
    int unsigned checked = 0;

    Barrett dut (.*);
    always #5 clock = ~clock;

    always @(posedge clock) begin
        if (io_out_valid && io_out_ready) begin
            longint unsigned eq, er;
            eq = expected_q.pop_front();
            er = expected_r.pop_front();
            checked++;
            if (io_out_bits_remainder !== er[22:0] || io_out_bits_quotient !== eq[23:0]) begin
                errors++;
                if (errors < 10)
                    $display("MISMATCH got q=%0d r=%0d expected q=%0d r=%0d", io_out_bits_quotient, io_out_bits_remainder, eq, er);
            end
        end
    end

    task automatic push(input longint unsigned v);
        begin
            io_in_bits = v[45:0];
            io_in_valid = 1'b1;
            expected_q.push_back(v / Q);
            expected_r.push_back(v % Q);
            @(posedge clock);
            #1;
        end
    endtask

    initial begin
        reset = 1'b1;
        io_in_valid = 1'b0;
        io_in_bits = '0;
        io_out_ready = 1'b1;
        repeat (2) @(posedge clock);
        #1 reset = 1'b0;
        if (io_in_ready !== 1'b1)
            $fatal(1, "input was not ready after reset");

        push(46'd41902092);
        push(0);
        push(Q - 1);
        push(Q);
        push(Q + 1);
        push((Q - 1) * (Q - 1));
        push(2 * Q - 1);
        push(64'h3fff_ffff_ffff);
        for (int i = 0; i < 20000; i++) begin
            longint unsigned a, b;
            a = $urandom_range(0, 8380416);
            b = $urandom_range(0, 8380416);
            push(a * b);
        end
        io_in_valid = 1'b0;
        repeat (10) @(posedge clock);
        if (expected_q.size() != 0)
            errors++;
        if (errors == 0)
            $display("PASS: tb_Barrett_8380417 (%0d vectors)", checked);
        else
            $display("FAIL: tb_Barrett_8380417, %0d errors", errors);
        $finish;
    end
endmodule
