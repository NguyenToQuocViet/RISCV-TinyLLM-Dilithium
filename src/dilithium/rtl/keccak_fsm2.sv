//------------------------------------------------------------------------------
// Module      : keccak_fsm2
// Description : Controls Keccak permutations and output generation.
// Author      : Nguyen Van Hung
// Date        : 2026-09-03
//------------------------------------------------------------------------------

module keccak_fsm2 (
    input  logic        clk,
    input  logic        rst,
    output logic        wr_state,
    output logic        sel_xor,
    output logic        sel_final,
    output logic        ld_rdctr,
    output logic        en_rdctr,
    output logic        block_ready_clr,
    output logic        msg_end_clr,
    input  logic        block_ready,
    input  logic        msg_end,
    output logic        lo,
    output logic        output_write_set,
    output logic        output_busy_set,
    input  logic        output_busy,
    input  logic [31:0] d,
    output logic [10:0] output_size,
    input  logic [1:0]  mode,
    output logic [1:0]  mode_ctrl
);
    import sha3_pkg::*;
    import keccak_pkg::*;

    localparam int ROUNDNR = 24;
    localparam int LOG2_ROUNDNR = log2(ROUNDNR);
    typedef enum logic [3:0] {
        RESET, IDLE, PROCESS_BLOCK, PROCESS_LAST_BLOCK,
        FINALIZATION_SHAKE, FINALIZATION_SHA, OUTPUT_DATA_SHAKE,
        OUTPUT_DATA_SHA, SHAKE_PROCESS, SHAKE_OUTPUT_WAIT
    } state_t;

    state_t cstate, nstate;
    logic [LOG2_ROUNDNR-1:0] pc;
    logic ziroundnr, li, ei, output_data_s;
    logic sel_xor_set, sel_xor_clr, sel_xor_wire;
    logic [31:0] cnt_output_size_r, cnt_output_size_next;
    logic [10:0] output_size_r, output_size_next;
    logic hashing_started_r, hashing_started_next;
    logic [1:0] mode_r, mode_next;
    int b;

    assign b = mode_r == 2'b11 ? SHAKE256_CAPACITY : SHAKE128_CAPACITY;
    assign ziroundnr = pc == ROUNDNR - 1;

    countern #(.N(LOG2_ROUNDNR)) process_counter (
        .clk, .rst, .load(li), .en(ei), .data_i('0), .data_o(pc)
    );
    sr_reg #(.INIT(1'b1)) xor_select_reg (
        .clk, .rst, .set(sel_xor_set), .clr(sel_xor_clr), .q(sel_xor_wire)
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            cstate <= RESET;
            cnt_output_size_r <= '0;
            output_size_r <= '0;
            mode_r <= '0;
            hashing_started_r <= 1'b0;
        end else begin
            cstate <= nstate;
            cnt_output_size_r <= cnt_output_size_next;
            output_size_r <= output_size_next;
            mode_r <= mode_next;
            hashing_started_r <= hashing_started_next;
        end
    end

    always_comb begin
        nstate = cstate;
        cnt_output_size_next = cnt_output_size_r;
        output_size_next = output_size_r;
        mode_next = mode_r;
        hashing_started_next = hashing_started_r;
        unique case (cstate)
            RESET: nstate = IDLE;
            IDLE: begin
                if (block_ready && !msg_end) begin
                    nstate = PROCESS_BLOCK;
                    if (!hashing_started_r) begin
                        cnt_output_size_next = d;
                        mode_next = mode;
                        hashing_started_next = 1'b1;
                    end
                end else if (block_ready && msg_end) begin
                    nstate = PROCESS_LAST_BLOCK;
                    if (!hashing_started_r) begin
                        cnt_output_size_next = d;
                        mode_next = mode;
                        hashing_started_next = 1'b1;
                    end
                end
            end
            PROCESS_BLOCK: begin
                if (!ziroundnr || (ziroundnr && !msg_end && block_ready))
                    nstate = PROCESS_BLOCK;
                else if (ziroundnr && msg_end)
                    nstate = PROCESS_LAST_BLOCK;
                else
                    nstate = IDLE;
            end
            PROCESS_LAST_BLOCK: begin
                if (!ziroundnr)
                    nstate = PROCESS_LAST_BLOCK;
                else if (mode_r == 2'b00 || mode_r == 2'b01)
                    nstate = FINALIZATION_SHA;
                else
                    nstate = FINALIZATION_SHAKE;
            end
            FINALIZATION_SHA: begin
                if (mode_r == 2'b00)
                    output_size_next = HASH_SIZE_256;
                else if (mode_r == 2'b01)
                    output_size_next = HASH_SIZE_512;
                if (output_busy) begin
                    hashing_started_next = 1'b0;
                    nstate = OUTPUT_DATA_SHA;
                end else if (block_ready && msg_end) begin
                    cnt_output_size_next = d;
                    mode_next = mode;
                    nstate = PROCESS_LAST_BLOCK;
                end else if (block_ready) begin
                    cnt_output_size_next = d;
                    mode_next = mode;
                    nstate = PROCESS_BLOCK;
                end else begin
                    hashing_started_next = 1'b0;
                    nstate = IDLE;
                end
            end
            OUTPUT_DATA_SHA: begin
                if (output_busy) begin
                    nstate = OUTPUT_DATA_SHA;
                end else if (block_ready && msg_end) begin
                    cnt_output_size_next = d;
                    hashing_started_next = 1'b1;
                    mode_next = mode;
                    nstate = PROCESS_LAST_BLOCK;
                end else if (block_ready) begin
                    cnt_output_size_next = d;
                    hashing_started_next = 1'b1;
                    mode_next = mode;
                    nstate = PROCESS_BLOCK;
                end else begin
                    nstate = IDLE;
                end
            end
            FINALIZATION_SHAKE: begin
                if (cnt_output_size_r > b) begin
                    nstate = SHAKE_PROCESS;
                    output_size_next = b[10:0];
                end else begin
                    output_size_next = cnt_output_size_r[10:0];
                    if (output_busy) begin
                        nstate = OUTPUT_DATA_SHAKE;
                        hashing_started_next = 1'b0;
                    end else if (block_ready && msg_end) begin
                        cnt_output_size_next = d;
                        mode_next = mode;
                        nstate = PROCESS_LAST_BLOCK;
                    end else if (block_ready) begin
                        cnt_output_size_next = d;
                        mode_next = mode;
                        nstate = PROCESS_BLOCK;
                    end else begin
                        hashing_started_next = 1'b0;
                        nstate = IDLE;
                    end
                end
            end
            OUTPUT_DATA_SHAKE: begin
                if (output_busy) begin
                    nstate = OUTPUT_DATA_SHAKE;
                end else if (block_ready && msg_end) begin
                    nstate = PROCESS_LAST_BLOCK;
                    cnt_output_size_next = d;
                    mode_next = mode;
                    hashing_started_next = 1'b1;
                end else if (block_ready) begin
                    nstate = PROCESS_BLOCK;
                    cnt_output_size_next = d;
                    mode_next = mode;
                    hashing_started_next = 1'b1;
                end else begin
                    nstate = IDLE;
                end
            end
            SHAKE_PROCESS: begin
                if (!ziroundnr) begin
                    nstate = SHAKE_PROCESS;
                end else if (output_busy) begin
                    nstate = SHAKE_OUTPUT_WAIT;
                end else begin
                    cnt_output_size_next = cnt_output_size_r - b;
                    nstate = FINALIZATION_SHAKE;
                end
            end
            SHAKE_OUTPUT_WAIT: begin
                if (!output_busy) begin
                    cnt_output_size_next = cnt_output_size_r - b;
                    nstate = FINALIZATION_SHAKE;
                end
            end
            default: nstate = RESET;
        endcase
    end

    always_comb begin
        output_size = output_size_r;
        mode_ctrl = mode_r;
        output_data_s = ((cstate == FINALIZATION_SHA || cstate == FINALIZATION_SHAKE) && !output_busy) ||
                        ((cstate == OUTPUT_DATA_SHA || cstate == OUTPUT_DATA_SHAKE) && !output_busy);
        output_write_set = output_data_s;
        output_busy_set = output_data_s;
        lo = output_data_s;
        block_ready_clr = (cstate == PROCESS_BLOCK || cstate == PROCESS_LAST_BLOCK) && pc == 4;
        ei = cstate == PROCESS_BLOCK || cstate == PROCESS_LAST_BLOCK || cstate == SHAKE_PROCESS;
        li = cstate == RESET || cstate == IDLE || ziroundnr;
        sel_xor_set = cstate == RESET ||
                      (cstate == PROCESS_LAST_BLOCK && ziroundnr) ||
                      (cstate == SHAKE_PROCESS && ziroundnr);
        sel_xor_clr = sel_xor_wire &&
                      ((cstate == IDLE && block_ready) ||
                       ((cstate == FINALIZATION_SHA || cstate == FINALIZATION_SHAKE) && !output_busy && block_ready) ||
                       ((cstate == OUTPUT_DATA_SHA || cstate == OUTPUT_DATA_SHAKE) && block_ready && !output_busy));
        sel_xor = sel_xor_wire;
        sel_final = (cstate == IDLE && block_ready) ||
                    (cstate == PROCESS_BLOCK && ziroundnr) ||
                    (cstate == FINALIZATION_SHAKE && !output_busy && block_ready && cnt_output_size_r <= b) ||
                    (cstate == FINALIZATION_SHA && !output_busy && block_ready) ||
                    ((cstate == OUTPUT_DATA_SHA || cstate == OUTPUT_DATA_SHAKE) && !output_busy && block_ready);
        ld_rdctr = (cstate == IDLE && block_ready) ||
                   (cstate == PROCESS_BLOCK && ziroundnr && block_ready) ||
                   (cstate == PROCESS_LAST_BLOCK && ziroundnr) ||
                   (cstate == SHAKE_PROCESS && ziroundnr);
        en_rdctr = (cstate == PROCESS_BLOCK || cstate == PROCESS_LAST_BLOCK || cstate == SHAKE_PROCESS) && !ziroundnr;
        wr_state = (cstate == IDLE && block_ready) ||
                   (cstate == PROCESS_BLOCK && !ziroundnr) ||
                   (cstate == PROCESS_BLOCK && ziroundnr && ((!msg_end && block_ready) || msg_end)) ||
                   (cstate == PROCESS_LAST_BLOCK) ||
                   (cstate == FINALIZATION_SHAKE && !output_busy && block_ready && cnt_output_size_r <= b) ||
                   (cstate == FINALIZATION_SHA && !output_busy && block_ready) ||
                   ((cstate == OUTPUT_DATA_SHA || cstate == OUTPUT_DATA_SHAKE) && !output_busy && block_ready) ||
                   (cstate == SHAKE_PROCESS);
        msg_end_clr = (cstate == IDLE && block_ready && msg_end) ||
                      (cstate == PROCESS_BLOCK && block_ready && msg_end && ziroundnr) ||
                      (cstate == FINALIZATION_SHA && !output_busy && block_ready && msg_end) ||
                      (cstate == FINALIZATION_SHAKE && !output_busy && block_ready && msg_end && cnt_output_size_r <= b) ||
                      ((cstate == OUTPUT_DATA_SHA || cstate == OUTPUT_DATA_SHAKE) && !output_busy && block_ready && msg_end);
    end
endmodule
