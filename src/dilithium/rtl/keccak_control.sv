//------------------------------------------------------------------------------
// Module      : keccak_control
// Description : Controls Keccak absorb, permutation and squeeze phases.
// Author      : Nguyen Van Hung
// Date        : 2026-11-06
//------------------------------------------------------------------------------

module keccak_control (
    input  logic        clk,
    input  logic        rst,
    input  logic        src_ready,
    output logic        src_read,
    input  logic        dst_ready,
    output logic        dst_write,
    output logic        clr_len,
    output logic        sel_dec_size,
    output logic        last_word,
    output logic [1:0]  spos,
    output logic        ein,
    output logic        en_ctr,
    output logic        en_len,
    output logic        en_output_len,
    output logic        sel_xor,
    output logic        sel_final,
    output logic        ld_rdctr,
    output logic        en_rdctr,
    output logic        wr_state,
    input  logic        final_segment,
    output logic        sel_out,
    output logic        wr_piso,
    input  logic [31:0] c,
    input  logic [31:0] d,
    input  logic [1:0]  mode,
    output logic [1:0]  mode_ctrl,
    output logic [10:0] output_size,
    output logic        last_out_word
);
    logic block_ready_set, msg_end_set, load_next_block;
    logic block_ready_clr, msg_end_clr, block_ready, msg_end;
    logic output_write_set, output_busy_set, output_busy, output_write;
    logic output_write_clr, output_busy_clr;
    logic ein_wire, en_ctr_wire, en_len_wire, en_output_len_wire;
    logic wr_piso_wire, src_read_wire, dst_write_wire;
    logic sel_out_wire, sel_out_wire2, sel_xor_wire, wr_state_wire;
    logic sel_final_wire, ld_rdctr_wire, en_rdctr_wire, eo_wire;
    logic [10:0] output_size_wire;

    keccak_fsm1 fsm1 (
        .clk, .rst, .final_segment, .c, .en_ctr(en_ctr_wire), .en_len(en_len_wire),
        .en_output_len(en_output_len_wire), .ein(ein_wire), .load_next_block,
        .block_ready_set, .msg_end_set, .src_ready, .src_read(src_read_wire), .mode,
        .clr_len, .sel_dec_size, .last_word, .spos
    );
    keccak_fsm2 fsm2 (
        .clk, .rst, .wr_state(wr_state_wire), .block_ready_clr, .msg_end_clr,
        .block_ready, .msg_end, .output_write_set, .output_busy_set, .output_busy,
        .sel_xor(sel_xor_wire), .lo(sel_out_wire), .sel_final(sel_final_wire),
        .ld_rdctr(ld_rdctr_wire), .en_rdctr(en_rdctr_wire), .d,
        .output_size(output_size_wire), .mode, .mode_ctrl
    );
    sha3_fsm3 fsm3 (
        .clk, .rst, .eo(eo_wire), .output_write, .output_write_clr,
        .output_busy_clr, .dst_ready, .dst_write(dst_write_wire), .output_size(output_size_wire),
        .last_out_word
    );
    sr_reg block_ready_reg (.clk, .rst, .set(block_ready_set), .clr(block_ready_clr), .q(block_ready));
    sr_reg msg_end_reg (.clk, .rst, .set(msg_end_set), .clr(msg_end_clr), .q(msg_end));
    sr_reg output_write_reg (.clk, .rst, .set(output_write_set), .clr(output_write_clr), .q(output_write));
    sr_reg output_busy_reg (.clk, .rst, .set(output_busy_set), .clr(output_busy_clr), .q(output_busy));

    assign load_next_block = !block_ready || block_ready_clr;
    assign ein = ein_wire;
    assign en_len = en_len_wire;
    assign en_output_len = en_output_len_wire;
    assign en_ctr = en_ctr_wire;
    assign src_read = src_read_wire;
    assign dst_write = dst_write_wire;
    assign wr_piso = eo_wire || sel_out_wire2;
    assign sel_out = sel_out_wire2;
    assign output_size = output_size_wire;

    always_ff @(posedge clk) begin
        wr_state <= wr_state_wire;
        sel_xor <= sel_xor_wire;
        sel_final <= sel_final_wire;
        ld_rdctr <= ld_rdctr_wire;
        en_rdctr <= en_rdctr_wire;
        sel_out_wire2 <= sel_out_wire;
    end
endmodule
