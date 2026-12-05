//------------------------------------------------------------------------------
// Module      : keccak_fsm1
// Description : Controls Keccak input block absorption.
// Author      : Nguyen Van Hung
// Date        : 2026-11-25
//------------------------------------------------------------------------------

module keccak_fsm1 (
    input  logic        clk,
    input  logic        rst,
    input  logic [31:0] c,
    input  logic        load_next_block,
    input  logic        final_segment,
    output logic        ein,
    output logic        en_ctr,
    output logic        en_len,
    output logic        en_output_len,
    output logic        clr_len,
    output logic        sel_dec_size,
    output logic        last_word,
    output logic [1:0]  spos,
    output logic        block_ready_set,
    output logic        msg_end_set,
    input  logic        src_ready,
    output logic        src_read,
    input  logic [1:0]  mode
);
    import sha3_pkg::*;
    import keccak_pkg::*;

    localparam int MWSEG = SHAKE128_CAPACITY / W;
    localparam int LOG2_MWSEG = log2(MWSEG);

    typedef enum logic [2:0] {
        RESET, WAIT_FOR_HEADER1, LOAD_BLOCK, WAIT_FOR_LOAD1, WAIT_FOR_LOAD2
    } state_t;

    state_t cstate, nstate;
    logic [LOG2_MWSEG-1:0] wc;
    logic zjfin, lj, ej, f, lf, ef, zc0;
    logic set_start_pad, clr_start_pad, start_pad;
    logic set_full_block, clr_full_block, full_block;
    logic zc_more_than_block, comp_lb_e0;
    int mw, mw_seg_2;

    always_comb begin
        unique case (mode)
            2'b00: begin mw = KECCAK256_CAPACITY; mw_seg_2 = KECCAK256_CAPACITY / W; end
            2'b01: begin mw = KECCAK512_CAPACITY; mw_seg_2 = KECCAK512_CAPACITY / W; end
            2'b10: begin mw = SHAKE128_CAPACITY;  mw_seg_2 = SHAKE128_CAPACITY / W; end
            default: begin mw = SHAKE256_CAPACITY; mw_seg_2 = SHAKE256_CAPACITY / W; end
        endcase
        comp_lb_e0 = mode == 2'b01 ? (c[9:6] == '0) : (c[10:6] == '0);
    end

    assign zc0 = c == '0;
    assign zc_more_than_block = c >= mw;
    assign zjfin = wc == mw_seg_2 - 1;

    countern #(.N(LOG2_MWSEG)) word_counter (
        .clk, .rst(1'b0), .load(lj), .en(ej), .data_i('0), .data_o(wc)
    );
    sr_reg final_segment_reg (.clk, .rst, .set(ef), .clr(lf), .q(f));
    sr_reg full_block_reg (.clk, .rst, .set(set_full_block), .clr(clr_full_block), .q(full_block));
    sr_reg start_pad_reg (.clk, .rst, .set(set_start_pad), .clr(clr_start_pad), .q(start_pad));

    always_ff @(posedge clk) begin
        if (rst)
            cstate <= RESET;
        else
            cstate <= nstate;
    end

    always_comb begin
        nstate = cstate;
        unique case (cstate)
            RESET: nstate = WAIT_FOR_HEADER1;
            WAIT_FOR_HEADER1: nstate = src_ready ? WAIT_FOR_HEADER1 : WAIT_FOR_LOAD1;
            WAIT_FOR_LOAD1: nstate = load_next_block ? LOAD_BLOCK : WAIT_FOR_LOAD1;
            LOAD_BLOCK: begin
                if ((src_ready && (!f || !zc0 || full_block)) || !zjfin)
                    nstate = LOAD_BLOCK;
                else if (zjfin && !full_block && f)
                    nstate = WAIT_FOR_LOAD2;
                else if (!src_ready && zjfin && !f && zc0)
                    nstate = WAIT_FOR_HEADER1;
                else
                    nstate = WAIT_FOR_LOAD1;
            end
            WAIT_FOR_LOAD2: nstate = load_next_block ? WAIT_FOR_HEADER1 : WAIT_FOR_LOAD2;
            default: nstate = RESET;
        endcase
    end

    always_comb begin
        src_read = (cstate == WAIT_FOR_HEADER1 && !src_ready) ||
                   (cstate == LOAD_BLOCK && !src_ready && (!zc0 || full_block));
        ej = cstate == LOAD_BLOCK &&
             ((!src_ready && (!zc0 || !f || full_block)) || (zc0 && f && !full_block));
        ein = ej;
        block_ready_set = cstate == LOAD_BLOCK && zjfin &&
                          ((!src_ready && (!zc0 || !f || full_block)) || (zc0 && f && !full_block));
        msg_end_set = cstate == LOAD_BLOCK && zjfin && !full_block && f;
        lf = cstate == RESET || (cstate == WAIT_FOR_LOAD2 && load_next_block);
        ef = cstate == WAIT_FOR_HEADER1 && final_segment;
        en_len = !src_ready && cstate == WAIT_FOR_HEADER1;
        en_output_len = en_len;
        en_ctr = (cstate == WAIT_FOR_LOAD1 && load_next_block && zc_more_than_block) ||
                 (cstate == LOAD_BLOCK && !full_block && !src_ready && !zc0);
        lj = cstate == RESET || cstate == WAIT_FOR_LOAD1 || cstate == WAIT_FOR_LOAD2;
        set_full_block = cstate == WAIT_FOR_LOAD1 && zc_more_than_block;
        clr_full_block = cstate == LOAD_BLOCK && zjfin && ej;
        spos = (cstate == LOAD_BLOCK && !full_block && f && comp_lb_e0) ?
               (start_pad ? 2'b01 : 2'b00) : 2'b11;
        set_start_pad = cstate == WAIT_FOR_HEADER1 && final_segment;
        clr_start_pad = cstate == LOAD_BLOCK && !full_block && f && comp_lb_e0 && start_pad && ej;
        last_word = cstate == LOAD_BLOCK && zjfin && !full_block && f;
        sel_dec_size = set_full_block;
        clr_len = cstate == LOAD_BLOCK && !full_block && f && comp_lb_e0 && !src_ready && ej;
    end
endmodule
