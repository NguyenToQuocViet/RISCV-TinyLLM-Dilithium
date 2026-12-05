//------------------------------------------------------------------------------
// Module      : keccak_datapath
// Description : Implements Keccak state, padding and I/O datapath.
// Author      : Nguyen Van Hung
// Date        : 2026-11-17
//------------------------------------------------------------------------------

module keccak_datapath #(
    parameter int VERSION = sha3_pkg::SHA3_ROUND3
) (
    input  logic        clk,
    input  logic        rst,
    input  logic [63:0] din,
    output logic [63:0] dout,
    input  logic        en_len,
    input  logic        en_output_len,
    input  logic        en_ctr,
    input  logic        ein,
    output logic [31:0] c,
    output logic [31:0] d,
    output logic        final_segment,
    output logic [1:0]  mode,
    input  logic        sel_xor,
    input  logic        sel_final,
    input  logic        wr_state,
    input  logic        ld_rdctr,
    input  logic        en_rdctr,
    input  logic        clr_len,
    input  logic        sel_dec_size,
    input  logic [1:0]  spos,
    input  logic        last_word,
    input  logic        sel_piso,
    input  logic        wr_piso,
    input  logic [1:0]  mode_ctrl,
    input  logic [10:0] output_size,
    input  logic        last_out_word
);
    import sha3_pkg::*;
    import keccak_pkg::*;

    logic [SHAKE128_CAPACITY-1:0] from_sipo;
    logic [KECCAK_STATE-1:0] from_concat, to_xor, from_round, from_xor;
    logic [KECCAK_STATE-1:0] to_register, to_round;
    logic [SHAKE128_CAPACITY-1:0] to_piso;
    logic [4:0] rd_ctr;
    logic [63:0] rc, swap_din, din_padded, dout_wire;
    logic [31:0] c_wire, c_wire_in, d_len_wire;
    logic [7:0] sel_pad_type_lookup, sel_din_lookup;
    logic [7:0] sel_din, sel_pad_location, sel_dout;
    logic [1:0] shake_mode_wire;
    int block_size;

    always_ff @(posedge clk) begin
        if (clr_len) begin
            c_wire <= '0;
        end else if (en_len) begin
            c_wire <= din[31:0];
        end else if (en_ctr) begin
            c_wire <= c_wire_in;
        end

        if (rst) begin
            d_len_wire <= '0;
            shake_mode_wire <= '0;
        end else if (en_output_len) begin
            d_len_wire <= {3'b000, din[60:32]};
            shake_mode_wire <= din[62:61];
        end
    end

    always_comb begin
        unique case (shake_mode_wire)
            2'b00: block_size = KECCAK256_CAPACITY;
            2'b01: block_size = KECCAK512_CAPACITY;
            2'b10: block_size = SHAKE128_CAPACITY;
            default: block_size = SHAKE256_CAPACITY;
        endcase
        c_wire_in = c_wire - (sel_dec_size ? block_size : W);
        sel_pad_type_lookup = LOOKUP_SEL_LVL2_64BIT_PAD[c_wire[5:3]];
        sel_pad_location = spos[0] ? sel_pad_type_lookup : '0;
        sel_din_lookup = LOOKUP_SEL_LVL1_64BIT_PAD[c_wire[5:3]];
        sel_din = spos[1] ? '1 : sel_din_lookup;
        sel_dout = LOOKUP_SEL_LVL1_64BIT_OUT_ZEROPAD[output_size[5:3]];

        unique case (mode_ctrl)
            2'b01: from_concat = {from_sipo[KECCAK512_CAPACITY-1:0], {KECCAK_STATE-KECCAK512_CAPACITY{1'b0}}};
            2'b10: from_concat = {from_sipo, {KECCAK_STATE-SHAKE128_CAPACITY{1'b0}}};
            default: from_concat = {from_sipo[SHAKE256_CAPACITY-1:0], {KECCAK_STATE-SHAKE256_CAPACITY{1'b0}}};
        endcase

        to_xor = sel_xor ? '0 : from_round;
        from_xor = from_concat ^ to_xor;
        to_register = sel_final ? from_xor : from_round;
        to_piso = '0;
        for (int i = 0; i < SHAKE128_CAPACITY / W; i++) begin
            to_piso[SHAKE128_CAPACITY-i*W-1 -: W] =
                switch_endian_word64(to_round[KECCAK_STATE-i*W-1 -: W]);
        end
    end

    assign c = c_wire;
    assign d = d_len_wire;
    assign mode = shake_mode_wire;
    assign final_segment = VERSION == SHA3_ROUND2 ? din[0] : din[63];
    assign swap_din = {switch_endian_byte32(din_padded[31:0]),
                       switch_endian_byte32(din_padded[63:32])};

    keccak_bytepad pad_unit (
        .din_input(din), .din_output(din_padded), .sel_pad_location,
        .sel_din, .last_word, .mode(shake_mode_wire), .dout_input(dout_wire),
        .dout_output(dout), .sel_dout, .last_out_word
    );
    sipo #(.N(SHAKE128_CAPACITY), .M(W)) in_buf (
        .clk, .en(ein), .data_i(swap_din), .data_o(from_sipo)
    );
    regn #(.N(KECCAK_STATE), .INIT('0)) state_reg (
        .clk, .rst, .en(wr_state), .data_i(to_register), .data_o(to_round)
    );
    keccak_cons round_constants (.addr(rd_ctr), .rc);
    keccak_round round_function (.rin(to_round), .rc, .rout(from_round));
    countern #(.N(5), .STEP(1), .STYLE(COUNTER_STYLE_1)) round_counter (
        .clk, .rst, .load(ld_rdctr), .en(en_rdctr), .data_i('0), .data_o(rd_ctr)
    );
    piso #(.N(SHAKE128_CAPACITY), .M(W)) out_buf (
        .clk, .sel(sel_piso), .en(wr_piso), .data_i(to_piso), .data_o(dout_wire)
    );
endmodule
