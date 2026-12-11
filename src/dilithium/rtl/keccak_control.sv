//------------------------------------------------------------------------------
// Module      : keccak_control
// Description : Sequences resumable SHAKE absorb, finalize and squeeze steps.
// Author      : Nguyen Van Hung
// Date        : 2026-11-13
//------------------------------------------------------------------------------

// This is a leaf-engine controller, not a CI wrapper. The wrapper owns context
// RAM and validates descriptor addresses. For every accepted operation it
// presents one saved context here and stores {state_o, mode_o, phase_o, pos_o}
// when done is asserted.
module keccak_control (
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
    output logic [1599:0] state_o,
    output logic [1:0]    mode_o,
    output logic [1:0]    phase_o,
    output logic [7:0]    pos_o
);
    import keccak_pkg::*;

    typedef enum logic [3:0] {
        IDLE,
        LOAD_CONTEXT,
        ABSORB_WORD,
        ABSORB_PERMUTE,
        FINAL_PAD,
        FINAL_PERMUTE,
        SQUEEZE_WORD,
        SQUEEZE_PERMUTE,
        DONE,
        ERROR
    } state_t;

    state_t cstate;
    logic [2:0]    op_r;
    logic [15:0]   bytes_left_r;
    logic [1599:0] state_i_r;
    logic [1:0]    mode_r;
    logic [1:0]    phase_r;
    logic [7:0]    pos_r;
    logic [4:0]    round_r;

    logic          dp_clear_state;
    logic          dp_load_state;
    logic          dp_xor_word;
    logic          dp_finalize_pad;
    logic          dp_round_step;
    logic [3:0]    consume_bytes;
    logic [7:0]    rate_bytes_r;
    logic [1599:0] dp_state;
    logic [63:0]   dp_squeeze_word;

    function automatic logic command_is_legal;
        int unsigned rate;
        begin
            rate = keccak_rate_bytes(ctx_mode_i);
            unique case (cmd_op)
                KECCAK_OP_INIT_ABSORB_128,
                KECCAK_OP_INIT_ABSORB_256:
                    command_is_legal = 1'b1;

                KECCAK_OP_ABSORB:
                    command_is_legal = keccak_mode_valid(ctx_mode_i) &&
                                       ctx_phase_i == KECCAK_PHASE_ABSORB &&
                                       ctx_pos_i < rate &&
                                       // A non-word-aligned segment is only
                                       // allowed as the final segment before
                                       // FINALIZE, never before another ABSORB.
                                       ((ctx_pos_i[2:0] == 3'd0) ||
                                        (cmd_len_bytes == 16'd0));

                KECCAK_OP_FINALIZE:
                    command_is_legal = cmd_len_bytes == 16'd0 &&
                                       keccak_mode_valid(ctx_mode_i) &&
                                       ctx_phase_i == KECCAK_PHASE_ABSORB &&
                                       ctx_pos_i < rate;

                KECCAK_OP_SQUEEZE:
                    command_is_legal = cmd_len_bytes == 16'd0 &&
                                       keccak_mode_valid(ctx_mode_i) &&
                                       ctx_phase_i == KECCAK_PHASE_SQUEEZE &&
                                       ctx_pos_i == 8'd0;

                default: command_is_legal = 1'b0;
            endcase
        end
    endfunction

    always_comb begin
        rate_bytes_r = keccak_rate_bytes(mode_r);
        consume_bytes = (bytes_left_r >= 16'd8) ? 4'd8 : bytes_left_r[3:0];

        cmd_ready = cstate == IDLE;
        in_ready = cstate == ABSORB_WORD;
        out_valid = cstate == SQUEEZE_WORD;
        out_data = dp_squeeze_word;
        done = cstate == DONE || cstate == ERROR;
        error = cstate == ERROR;

        dp_clear_state = cstate == LOAD_CONTEXT &&
                         (op_r == KECCAK_OP_INIT_ABSORB_128 ||
                          op_r == KECCAK_OP_INIT_ABSORB_256);
        dp_load_state = cstate == LOAD_CONTEXT && !dp_clear_state;
        dp_xor_word = cstate == ABSORB_WORD && in_valid && in_ready &&
                      (pos_r + consume_bytes <= rate_bytes_r);
        dp_finalize_pad = cstate == FINAL_PAD;
        dp_round_step = cstate == ABSORB_PERMUTE ||
                        cstate == FINAL_PERMUTE ||
                        cstate == SQUEEZE_PERMUTE;
    end

    keccak_datapath datapath (
        .clk,
        .rst,
        .clear_state(dp_clear_state),
        .load_state(dp_load_state),
        .state_i(state_i_r),
        .xor_word(dp_xor_word),
        .byte_pos(pos_r),
        .word_i(in_data),
        .word_bytes(consume_bytes),
        .finalize_pad(dp_finalize_pad),
        .rate_bytes(rate_bytes_r),
        .round_step(dp_round_step),
        .round_index(round_r),
        .state_o(dp_state),
        .squeeze_word(dp_squeeze_word)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            cstate <= IDLE;
            op_r <= '0;
            bytes_left_r <= '0;
            state_i_r <= '0;
            mode_r <= KECCAK_MODE_SHAKE128;
            phase_r <= KECCAK_PHASE_EMPTY;
            pos_r <= '0;
            round_r <= '0;
        end else begin
            unique case (cstate)
                IDLE: begin
                    if (cmd_valid) begin
                        if (!command_is_legal()) begin
                            cstate <= ERROR;
                        end else begin
                            op_r <= cmd_op;
                            bytes_left_r <= cmd_len_bytes;
                            state_i_r <= ctx_state_i;
                            round_r <= '0;
                            if (cmd_op == KECCAK_OP_INIT_ABSORB_128) begin
                                mode_r <= KECCAK_MODE_SHAKE128;
                                phase_r <= KECCAK_PHASE_ABSORB;
                                pos_r <= '0;
                            end else if (cmd_op == KECCAK_OP_INIT_ABSORB_256) begin
                                mode_r <= KECCAK_MODE_SHAKE256;
                                phase_r <= KECCAK_PHASE_ABSORB;
                                pos_r <= '0;
                            end else begin
                                mode_r <= ctx_mode_i;
                                phase_r <= ctx_phase_i;
                                pos_r <= ctx_pos_i;
                            end
                            cstate <= LOAD_CONTEXT;
                        end
                    end
                end

                LOAD_CONTEXT: begin
                    unique case (op_r)
                        KECCAK_OP_INIT_ABSORB_128,
                        KECCAK_OP_INIT_ABSORB_256,
                        KECCAK_OP_ABSORB:
                            cstate <= bytes_left_r == 16'd0 ? DONE : ABSORB_WORD;
                        KECCAK_OP_FINALIZE: cstate <= FINAL_PAD;
                        KECCAK_OP_SQUEEZE:  cstate <= SQUEEZE_WORD;
                        default:             cstate <= ERROR;
                    endcase
                end

                ABSORB_WORD: begin
                    if (in_valid && in_ready) begin
                        if (pos_r + consume_bytes > rate_bytes_r) begin
                            // This cannot occur for a descriptor obeying the
                            // documented 64-bit alignment rule.
                            cstate <= ERROR;
                        end else begin
                            bytes_left_r <= bytes_left_r - consume_bytes;
                            if (pos_r + consume_bytes == rate_bytes_r) begin
                                pos_r <= '0;
                                round_r <= '0;
                                cstate <= ABSORB_PERMUTE;
                            end else begin
                                pos_r <= pos_r + consume_bytes;
                                if (bytes_left_r == consume_bytes)
                                    cstate <= DONE;
                            end
                        end
                    end
                end

                ABSORB_PERMUTE: begin
                    if (round_r == ROUNDNR256 - 1) begin
                        round_r <= '0;
                        cstate <= bytes_left_r == 16'd0 ? DONE : ABSORB_WORD;
                    end else begin
                        round_r <= round_r + 1'b1;
                    end
                end

                FINAL_PAD: begin
                    pos_r <= '0;
                    round_r <= '0;
                    cstate <= FINAL_PERMUTE;
                end

                FINAL_PERMUTE: begin
                    if (round_r == ROUNDNR256 - 1) begin
                        round_r <= '0;
                        phase_r <= KECCAK_PHASE_SQUEEZE;
                        pos_r <= '0;
                        cstate <= DONE;
                    end else begin
                        round_r <= round_r + 1'b1;
                    end
                end

                SQUEEZE_WORD: begin
                    if (out_valid && out_ready) begin
                        if (pos_r + 8 >= rate_bytes_r) begin
                            pos_r <= '0;
                            round_r <= '0;
                            cstate <= SQUEEZE_PERMUTE;
                        end else begin
                            pos_r <= pos_r + 8;
                        end
                    end
                end

                SQUEEZE_PERMUTE: begin
                    if (round_r == ROUNDNR256 - 1) begin
                        round_r <= '0;
                        pos_r <= '0;
                        cstate <= DONE;
                    end else begin
                        round_r <= round_r + 1'b1;
                    end
                end

                DONE,
                ERROR: cstate <= IDLE;

                default: cstate <= ERROR;
            endcase
        end
    end

    assign state_o = dp_state;
    assign mode_o = mode_r;
    assign phase_o = phase_r;
    assign pos_o = pos_r;
endmodule
