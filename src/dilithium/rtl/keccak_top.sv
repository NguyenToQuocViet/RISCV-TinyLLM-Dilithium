//------------------------------------------------------------------------------
// Module      : keccak_top
// Description : Streaming Keccak SHA3 and SHAKE engine.
// Author      : Nguyen Van Hung
// Date        : 2026-10-02
//------------------------------------------------------------------------------

module keccak_top #(
    parameter int HS = sha3_pkg::HASH_SIZE_256
) (
    input  logic        rst,
    input  logic        clk,
    input  logic        src_ready,
    output logic        src_read,
    input  logic        dst_ready,
    output logic        dst_write,
    input  logic [63:0] din,
    output logic [63:0] dout
);
    import sha3_pkg::*;

    logic ein, final_segment, sel_xor, sel_final, wr_state, en_ctr;
    logic [31:0] c, d;
    logic en_len, en_output_len, ld_rdctr, en_rdctr, sel_piso, wr_piso;
    logic [1:0] spos, mode, mode_ctrl;
    logic sel_dec_size, clr_len, last_word, last_out_word;
    logic [10:0] output_size;

    keccak_control control_gen (
        .clk, .rst, .ein, .en_ctr, .en_len, .en_output_len, .sel_xor,
        .sel_final, .ld_rdctr, .en_rdctr, .wr_state, .sel_out(sel_piso),
        .final_segment, .wr_piso, .src_ready, .src_read, .dst_ready, .dst_write,
        .c, .d, .mode, .mode_ctrl, .clr_len, .sel_dec_size, .last_word, .spos,
        .output_size, .last_out_word
    );
    keccak_datapath #(.VERSION(SHA3_ROUND3)) datapath_gen (
        .clk, .rst, .din, .dout, .en_len, .en_output_len, .en_ctr, .ein, .c, .d,
        .sel_xor, .sel_final, .wr_state, .ld_rdctr, .en_rdctr, .sel_piso,
        .wr_piso, .final_segment, .mode, .mode_ctrl, .clr_len, .sel_dec_size,
        .last_word, .spos, .output_size, .last_out_word
    );
endmodule
