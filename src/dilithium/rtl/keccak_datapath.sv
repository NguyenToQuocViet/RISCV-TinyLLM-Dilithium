//------------------------------------------------------------------------------
// Module      : keccak_datapath
// Description : Holds one resumable Keccak-f[1600] sponge state.
// Author      : Nguyen Van Hung
// Date        : 2026-12-08
//------------------------------------------------------------------------------

module keccak_datapath (
    input  logic          clk,
    input  logic          rst,
    input  logic          clear_state,
    input  logic          load_state,
    input  logic [1599:0] state_i,
    input  logic          xor_word,
    input  logic [7:0]    byte_pos,
    input  logic [63:0]   word_i,
    input  logic [3:0]    word_bytes,
    input  logic          finalize_pad,
    input  logic [7:0]    rate_bytes,
    input  logic          round_step,
    input  logic [4:0]    round_index,
    output logic [1599:0] state_o,
    output logic [63:0]   squeeze_word
);
    import keccak_pkg::*;

    logic [1599:0] state_r;
    logic [1599:0] xor_state;
    logic [1599:0] final_state;
    logic [1599:0] round_state;
    logic [63:0]   round_constant;

    logic [1599:0] linear_state;
    logic [63:0] aligned_input;
    logic [8:0] input_end;
    assign input_end = {1'b0, byte_pos} + word_bytes;

    for (genvar b = 0; b < 8; b++) begin : input_bytes
        wire [2:0] source_byte = 3'(b) - byte_pos[2:0];
        assign aligned_input[8*b +: 8] = word_i[8*source_byte +: 8];
    end

    for (genvar b = 0; b < 200; b++) begin : state_bytes
        localparam int BIT_POS = 1536 - (b/8)*64 + (b%8)*8;
        wire absorb_byte = b >= byte_pos && b < input_end;
        wire [7:0] pad_byte = (b == byte_pos ? 8'h1f : 8'd0) ^
                              (b+1 == rate_bytes ? 8'h80 : 8'd0);
        assign linear_state[8*b +: 8] = state_r[BIT_POS +: 8];
        assign xor_state[BIT_POS +: 8] = state_r[BIT_POS +: 8] ^
            (absorb_byte ? aligned_input[8*(b%8) +: 8] : 8'd0);
        assign final_state[BIT_POS +: 8] = state_r[BIT_POS +: 8] ^ pad_byte;
    end

    assign squeeze_word = linear_state[8*byte_pos +: 64];

    keccak_cons round_constants (.addr(round_index), .rc(round_constant));
    keccak_round round_function (.rin(state_r), .rc(round_constant), .rout(round_state));

    always_ff @(posedge clk) begin
        if (rst) begin
            state_r <= '0;
        end else if (clear_state) begin
            state_r <= '0;
        end else if (load_state) begin
            state_r <= state_i;
        end else if (xor_word) begin
            state_r <= xor_state;
        end else if (finalize_pad) begin
            state_r <= final_state;
        end else if (round_step) begin
            state_r <= round_state;
        end
    end

    assign state_o = state_r;
endmodule
