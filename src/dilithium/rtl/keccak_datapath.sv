//------------------------------------------------------------------------------
// Module      : keccak_datapath
// Description : Holds one resumable Keccak-f[1600] sponge state.
// Author      : Nguyen Van Hung
// Date        : 2026-10-09
//------------------------------------------------------------------------------

// This datapath intentionally owns state only while one CI operation runs.
// keccak_control loads a context state at command start and exposes state_o at
// done so the future CI wrapper can store it in its context RAM.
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

    // Byte zero is the least-significant byte of lane (x=0,y=0). This is the
    // byte order of the SHAKE MMIO byte array and FIPS 204.
    function automatic logic [1599:0] xor_input_bytes(
        input logic [1599:0] state_in,
        input logic [7:0]    start_byte,
        input logic [63:0]   input_word,
        input logic [3:0]    input_bytes
    );
        logic [1599:0] result;
        int absolute_byte;
        int lane_index;
        int lane_byte;
        begin
            result = state_in;
            for (int i = 0; i < 8; i++) begin
                if (i < input_bytes) begin
                    absolute_byte = start_byte + i;
                    lane_index = absolute_byte / 8;
                    lane_byte = absolute_byte % 8;
                    result[1599 - lane_index*64 - lane_byte*8 -: 8] =
                        result[1599 - lane_index*64 - lane_byte*8 -: 8] ^
                        input_word[8*i +: 8];
                end
            end
            return result;
        end
    endfunction

    function automatic logic [1599:0] xor_one_byte(
        input logic [1599:0] state_in,
        input logic [7:0]    byte_index,
        input logic [7:0]    value
    );
        logic [1599:0] result;
        int lane_index;
        int lane_byte;
        begin
            result = state_in;
            lane_index = byte_index / 8;
            lane_byte = byte_index % 8;
            result[1599 - lane_index*64 - lane_byte*8 -: 8] =
                result[1599 - lane_index*64 - lane_byte*8 -: 8] ^ value;
            return result;
        end
    endfunction

    function automatic logic [63:0] read_state_word(
        input logic [1599:0] state_in,
        input logic [7:0]    start_byte
    );
        logic [63:0] result;
        int absolute_byte;
        int lane_index;
        int lane_byte;
        begin
            result = '0;
            for (int i = 0; i < 8; i++) begin
                absolute_byte = start_byte + i;
                lane_index = absolute_byte / 8;
                lane_byte = absolute_byte % 8;
                result[8*i +: 8] =
                    state_in[1599 - lane_index*64 - lane_byte*8 -: 8];
            end
            return result;
        end
    endfunction

    always_comb begin
        xor_state = xor_input_bytes(state_r, byte_pos, word_i, word_bytes);
        // SHAKE domain suffix 0x1f and multi-rate final bit 0x80. XOR makes
        // the single-byte final case naturally become 0x9f.
        final_state = xor_one_byte(
            xor_one_byte(state_r, byte_pos, 8'h1f), rate_bytes - 1'b1, 8'h80
        );
        squeeze_word = read_state_word(state_r, byte_pos);
    end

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
