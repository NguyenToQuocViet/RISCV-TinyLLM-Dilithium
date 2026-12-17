//------------------------------------------------------------------------------
// Module      : keccak_top
// Description : Resumable SHAKE leaf engine for CI contexts.
// Author      : Nguyen Van Hung
// Date        : 2026-12-10
//------------------------------------------------------------------------------

module keccak_top (
    input  logic          clk,
    input  logic          rst,

    input  logic          cmd_valid,
    output logic          cmd_ready,
    input  logic [2:0]    cmd_op,
    input  logic [15:0]   cmd_len_bytes,
    input  logic [1599:0] ctx_state_i,
    input  logic [1:0]    ctx_mode_i,
    input  logic [1:0]    ctx_phase_i,
    input  logic [7:0]    ctx_pos_i,

    input  logic          in_valid,
    output logic          in_ready,
    input  logic [63:0]   in_data,
    output logic          out_valid,
    input  logic          out_ready,
    output logic [63:0]   out_data,

    output logic          done,
    output logic          error,
    output logic [1599:0] ctx_state_o,
    output logic [1:0]    ctx_mode_o,
    output logic [1:0]    ctx_phase_o,
    output logic [7:0]    ctx_pos_o
);
    keccak_control control (
        .clk,
        .rst,
        .cmd_valid,
        .cmd_ready,
        .cmd_op,
        .cmd_len_bytes,
        .ctx_state_i,
        .ctx_mode_i,
        .ctx_phase_i,
        .ctx_pos_i,
        .in_valid,
        .in_ready,
        .in_data,
        .out_valid,
        .out_ready,
        .out_data,
        .done,
        .error,
        .state_o(ctx_state_o),
        .mode_o(ctx_mode_o),
        .phase_o(ctx_phase_o),
        .pos_o(ctx_pos_o)
    );
endmodule
