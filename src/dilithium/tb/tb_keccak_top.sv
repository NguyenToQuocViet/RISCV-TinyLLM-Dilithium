//------------------------------------------------------------------------------
// Module      : tb_keccak_top
// Description : Tests resumable SHAKE CI leaf operations.
// Author      : Nguyen Van Hung
// Date        : 2026-11-19
//------------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_keccak_top;
    import keccak_pkg::*;

    logic          clk = 1'b0;
    logic          rst = 1'b1;
    logic          cmd_valid;
    logic          cmd_ready;
    logic [2:0]    cmd_op;
    logic [15:0]   cmd_len_bytes;
    logic [1599:0] ctx_state_i;
    logic [1:0]    ctx_mode_i;
    logic [1:0]    ctx_phase_i;
    logic [7:0]    ctx_pos_i;
    logic          in_valid;
    logic          in_ready;
    logic [63:0]   in_data;
    logic          out_valid;
    logic          out_ready;
    logic [63:0]   out_data;
    logic          done;
    logic          error;
    logic [1599:0] ctx_state_o;
    logic [1:0]    ctx_mode_o;
    logic [1:0]    ctx_phase_o;
    logic [7:0]    ctx_pos_o;

    logic [1599:0] saved_state;
    logic [1:0]    saved_mode;
    logic [1:0]    saved_phase;
    logic [7:0]    saved_pos;
    logic [63:0]   first_squeeze_word;
    logic          saw_first_word;

    always #5 clk = ~clk;

    keccak_top dut (.*);

    task automatic issue(
        input logic [2:0]    op,
        input logic [15:0]   len,
        input logic [1599:0] state_in,
        input logic [1:0]    mode_in,
        input logic [1:0]    phase_in,
        input logic [7:0]    pos_in
    );
        begin
            while (!cmd_ready) @(posedge clk);
            @(negedge clk);
            cmd_op = op;
            cmd_len_bytes = len;
            ctx_state_i = state_in;
            ctx_mode_i = mode_in;
            ctx_phase_i = phase_in;
            ctx_pos_i = pos_in;
            cmd_valid = 1'b1;
            @(negedge clk);
            cmd_valid = 1'b0;
        end
    endtask

    task automatic collect_context;
        begin
            while (!done) @(posedge clk);
            if (error)
                $fatal(1, "Keccak command unexpectedly failed");
            saved_state = ctx_state_o;
            saved_mode = ctx_mode_o;
            saved_phase = ctx_phase_o;
            saved_pos = ctx_pos_o;
            @(posedge clk);
        end
    endtask

    always_ff @(posedge clk) begin
        if (out_valid && out_ready && !saw_first_word) begin
            first_squeeze_word <= out_data;
            saw_first_word <= 1'b1;
        end
    end

    initial begin
        cmd_valid = 1'b0;
        cmd_op = '0;
        cmd_len_bytes = '0;
        ctx_state_i = '0;
        ctx_mode_i = KECCAK_MODE_SHAKE128;
        ctx_phase_i = KECCAK_PHASE_EMPTY;
        ctx_pos_i = '0;
        in_valid = 1'b0;
        in_data = '0;
        out_ready = 1'b1;
        saved_state = '0;
        saved_mode = KECCAK_MODE_SHAKE128;
        saved_phase = KECCAK_PHASE_EMPTY;
        saved_pos = '0;
        first_squeeze_word = '0;
        saw_first_word = 1'b0;

        repeat (2) @(posedge clk);
        rst = 1'b0;

        // SHAKE128("") first eight bytes are 7f 9c 2b a4 e8 8f 82 7d.
        issue(KECCAK_OP_INIT_ABSORB_128, 16'd0, '0,
              KECCAK_MODE_SHAKE128, KECCAK_PHASE_EMPTY, 8'd0);
        collect_context();
        if (saved_phase != KECCAK_PHASE_ABSORB || saved_pos != 8'd0)
            $fatal(1, "INIT_ABSORB did not create an absorb context");

        issue(KECCAK_OP_FINALIZE, 16'd0, saved_state, saved_mode, saved_phase, saved_pos);
        collect_context();
        if (saved_phase != KECCAK_PHASE_SQUEEZE || saved_pos != 8'd0)
            $fatal(1, "FINALIZE did not create a squeeze context");

        issue(KECCAK_OP_SQUEEZE, 16'd0, saved_state, saved_mode, saved_phase, saved_pos);
        collect_context();
        if (!saw_first_word || first_squeeze_word !== 64'h7d82_8fe8_a42b_9c7f)
            $fatal(1, "SHAKE128 empty-string output byte order/value mismatch");

        // ABSORB after FINALIZE is an out-of-order command and must fail
        // without a context write by the future wrapper.
        issue(KECCAK_OP_ABSORB, 16'd8, saved_state, saved_mode, saved_phase, saved_pos);
        while (!done) @(posedge clk);
        if (!error)
            $fatal(1, "out-of-order ABSORB was accepted");

        $display("PASS: tb_keccak_top");
        $finish;
    end
endmodule
