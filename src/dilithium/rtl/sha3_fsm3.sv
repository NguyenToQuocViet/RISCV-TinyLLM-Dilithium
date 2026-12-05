//------------------------------------------------------------------------------
// Module      : sha3_fsm3
// Description : Controls Keccak output-word streaming.
// Author      : Nguyen Van Hung
// Date        : 2026-11-06
//------------------------------------------------------------------------------

module sha3_fsm3 #(
    parameter int W = 64
) (
    input  logic        clk,
    input  logic        rst,
    output logic        eo,
    input  logic        output_write,
    output logic        output_write_clr,
    output logic        output_busy_clr,
    input  logic        dst_ready,
    output logic        dst_write,
    input  logic [10:0] output_size,
    output logic        last_out_word
);
    import sha3_pkg::*;

    typedef enum logic {IDLE, WRITE_DATA} state_t;
    state_t cstate, nstate;
    logic [10:0] kc;
    logic ek, lk, zkfin;
    logic [10:0] hseg;

    assign hseg = divceil(output_size, W);
    assign zkfin = kc == hseg - 1'b1;

    countern #(.N(11)) output_counter (
        .clk, .rst(1'b0), .load(lk), .en(ek), .data_i('0), .data_o(kc)
    );

    always_ff @(posedge clk) begin
        if (rst)
            cstate <= IDLE;
        else
            cstate <= nstate;
    end

    always_comb begin
        nstate = cstate;
        unique case (cstate)
            IDLE: if (output_write) nstate = WRITE_DATA;
            WRITE_DATA: if (!dst_ready && zkfin) nstate = IDLE;
            default: nstate = IDLE;
        endcase
        dst_write = cstate == WRITE_DATA && !dst_ready;
        output_write_clr = cstate == IDLE && output_write;
        output_busy_clr = cstate == WRITE_DATA && !dst_ready && zkfin;
        ek = cstate == WRITE_DATA && !dst_ready && !zkfin;
        lk = (cstate == WRITE_DATA && !dst_ready && zkfin) ||
             (cstate == IDLE && output_write);
        eo = cstate == WRITE_DATA && !dst_ready;
        last_out_word = zkfin;
    end
endmodule
