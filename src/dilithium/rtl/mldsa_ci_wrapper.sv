//------------------------------------------------------------------------------
// Module      : mldsa_ci_wrapper
// Description : Blocking ML-DSA CI, MMIO and SHAKE-context wrapper.
// Author      : Nguyen Van Hung
// Date        : 2026-12-13
//------------------------------------------------------------------------------
`timescale 1ns/1ps

module mldsa_ci_wrapper #(
    parameter int unsigned POLY_SLOTS_PER_BANK = 64,
    parameter int unsigned SHAKE_BUF_BYTES     = 4096,
    parameter int unsigned SHAKE_DESC_NUM      = 256,
    parameter int unsigned SHAKE_CTX_NUM       = 2,
    parameter string       ZETAS_INIT_FILE     = "zetas.txt"
) (
    input  logic          clk,
    input  logic          rst,

    input  logic          dil_req_valid,
    input  logic [2:0]    dil_req_funct3,
    input  logic [6:0]    dil_req_funct7,
    input  logic [31:0]   dil_req_rs1,
    input  logic [31:0]   dil_req_rs2,
    output logic          dil_rsp_ready,
    output logic [31:0]   dil_rsp_result,
    output logic          dil_busy,

    input  logic          mmio_req_valid,
    output logic          mmio_req_ready,
    input  logic          mmio_req_write,
    input  logic [1:0]    mmio_req_window,
    input  logic [17:0]   mmio_req_offset,
    input  logic [31:0]   mmio_req_wdata,
    input  logic [3:0]    mmio_req_wstrb,
    output logic          mmio_rsp_valid,
    input  logic          mmio_rsp_ready,
    output logic [31:0]   mmio_rsp_rdata,

    output logic [2:0]    sec_lvl
);
    import keccak_pkg::*;
    import mldsa_ci_pkg::*;
    import mldsa_params_pkg::*;

    localparam int unsigned POLY_WORDS_PER_SLOT = 64;
    localparam int unsigned POLY_MEM_WORDS = POLY_SLOTS_PER_BANK * POLY_WORDS_PER_SLOT;
    localparam int unsigned SHAKE_MAX_RATE_BYTES = 168;

    typedef enum logic [2:0] {
        WR_IDLE,
        WR_POLY_START,
        WR_POLY_WAIT,
        WR_SHAKE_START,
        WR_SHAKE_WAIT,
        WR_RESPOND
    } wrapper_state_t;

    typedef enum logic [1:0] {
        CMD_NONE,
        CMD_POLY,
        CMD_SHAKE,
        CMD_CFG
    } command_kind_t;

    wrapper_state_t state_r;
    command_kind_t  req_kind;
    logic [31:0]    decoded_status;
    logic [31:0]    response_status;

    logic [95:0] poly_bank0 [0:POLY_MEM_WORDS-1];
    logic [95:0] poly_bank1 [0:POLY_MEM_WORDS-1];
    logic [95:0] phy0_doa, phy0_dob, phy1_doa, phy1_dob;

    logic [31:0]  shake_desc [0:SHAKE_DESC_NUM*2-1];
    logic [7:0]   shake_buf [0:SHAKE_BUF_BYTES-1];
    logic [1599:0] shake_ctx_state [0:SHAKE_CTX_NUM-1];
    logic [1:0]    shake_ctx_mode  [0:SHAKE_CTX_NUM-1];
    logic [1:0]    shake_ctx_phase [0:SHAKE_CTX_NUM-1];
    logic [7:0]    shake_ctx_pos   [0:SHAKE_CTX_NUM-1];
    logic [7:0]    shake_out_stage [0:SHAKE_MAX_RATE_BYTES-1];

    logic [2:0] active_poly_mode;
    logic       active_bank_swap;
    logic [7:0] active_a_id, active_b_id, active_c_id, active_dst_id;

    logic [2:0]  active_shake_op;
    logic [7:0]  active_ctx_id;
    logic [15:0] active_in_addr, active_in_len, active_out_addr;
    logic [15:0] active_in_sent;
    logic [7:0]  active_rate_bytes;
    logic [7:0]  active_out_written;

    logic [2:0]    poly_mode;
    logic          poly_start, poly_done;
    logic [5:0]    poly_addra1, poly_addrb1, poly_addra2, poly_addrb2;
    logic [95:0]   poly_doa1, poly_dob1, poly_doa2;
    logic          poly_web1, poly_web2;
    logic [95:0]   poly_dib1, poly_dib2;
    logic          poly_memory_active;

    logic          shake_cmd_valid, shake_cmd_ready;
    logic          shake_in_valid, shake_in_ready;
    logic [63:0]   shake_in_data;
    logic          shake_out_valid, shake_out_ready;
    logic [63:0]   shake_out_data;
    logic          shake_done, shake_error;
    logic [1599:0] shake_state_o;
    logic [1:0]    shake_mode_o, shake_phase_o;
    logic [7:0]    shake_pos_o;

    logic [1:0]  req_ctx_mode, req_ctx_phase;
    logic [7:0]  req_ctx_pos;
    logic [31:0] req_desc_word0, req_desc_word1;
    logic [15:0] req_in_addr, req_in_len, req_out_addr;
    logic [7:0]  req_rate_bytes;
    logic        req_ctx_id_valid, req_desc_id_valid;
    logic        req_shake_phase_valid;

    function automatic logic slot_valid(input logic [7:0] slot_id);
        return slot_id[6:0] < POLY_SLOTS_PER_BANK;
    endfunction

    function automatic logic descriptor_input_valid(
        input logic [15:0] addr,
        input logic [15:0] length
    );
        int unsigned end_addr;
        begin
            end_addr = addr + length;
            return addr[2:0] == 3'd0 && end_addr <= SHAKE_BUF_BYTES;
        end
    endfunction

    function automatic logic descriptor_output_valid(
        input logic [15:0] addr,
        input logic [7:0]  rate
    );
        int unsigned end_addr;
        begin
            end_addr = addr + rate;
            return addr[2:0] == 3'd0 && end_addr <= SHAKE_BUF_BYTES;
        end
    endfunction

    always_comb begin
        req_ctx_id_valid = dil_req_rs1[7:0] < SHAKE_CTX_NUM;
        req_desc_id_valid = dil_req_rs1[15:8] < SHAKE_DESC_NUM;
        req_ctx_mode = KECCAK_MODE_SHAKE128;
        req_ctx_phase = KECCAK_PHASE_EMPTY;
        req_ctx_pos = '0;
        req_desc_word0 = '0;
        req_desc_word1 = '0;

        if (req_ctx_id_valid) begin
            req_ctx_mode = shake_ctx_mode[dil_req_rs1[7:0]];
            req_ctx_phase = shake_ctx_phase[dil_req_rs1[7:0]];
            req_ctx_pos = shake_ctx_pos[dil_req_rs1[7:0]];
        end
        if (req_desc_id_valid) begin
            req_desc_word0 = shake_desc[{dil_req_rs1[15:8], 1'b0}];
            req_desc_word1 = shake_desc[{dil_req_rs1[15:8], 1'b1}];
        end

        req_in_addr = req_desc_word0[15:0];
        req_in_len = req_desc_word0[31:16];
        req_out_addr = req_desc_word1[15:0];
        req_rate_bytes = keccak_rate_bytes(req_ctx_mode);

        req_shake_phase_valid = 1'b0;
        unique case (dil_req_funct3)
            CI_SHAKE_INIT_ABSORB_128,
            CI_SHAKE_INIT_ABSORB_256:
                req_shake_phase_valid = 1'b1;
            CI_SHAKE_ABSORB:
                req_shake_phase_valid = keccak_mode_valid(req_ctx_mode) &&
                                        req_ctx_phase == KECCAK_PHASE_ABSORB &&
                                        req_ctx_pos < req_rate_bytes &&
                                        req_ctx_pos[2:0] == 3'd0;
            CI_SHAKE_FINALIZE:
                req_shake_phase_valid = keccak_mode_valid(req_ctx_mode) &&
                                        req_ctx_phase == KECCAK_PHASE_ABSORB &&
                                        req_ctx_pos < req_rate_bytes;
            CI_SHAKE_SQUEEZE:
                req_shake_phase_valid = keccak_mode_valid(req_ctx_mode) &&
                                        req_ctx_phase == KECCAK_PHASE_SQUEEZE &&
                                        req_ctx_pos == 8'd0;
            default: req_shake_phase_valid = 1'b0;
        endcase
    end

    always_comb begin
        req_kind = CMD_NONE;
        decoded_status = CI_STATUS_ERR_OP;
        poly_mode = ci_poly_engine_mode(dil_req_funct3);

        unique case (dil_req_funct7)
            CI_GROUP_POLY: begin
                if (ci_poly_op_valid(dil_req_funct3)) begin
                    req_kind = CMD_POLY;
                    decoded_status = CI_STATUS_OK;

                    unique case (dil_req_funct3)
                        CI_POLY_NTT,
                        CI_POLY_INTT: begin
                            if (dil_req_rs1[31:8] != '0 || dil_req_rs2[31:8] != '0)
                                decoded_status = CI_STATUS_ERR_RSVD;
                            else if (!slot_valid(dil_req_rs1[7:0]) ||
                                     !slot_valid(dil_req_rs2[7:0]))
                                decoded_status = CI_STATUS_ERR_ID;
                            else if (dil_req_rs1[7] != dil_req_rs2[7])
                                decoded_status = CI_STATUS_ERR_BANK;
                            else if (dil_req_rs1[7:0] != dil_req_rs2[7:0])
                                decoded_status = CI_STATUS_ERR_ALIAS;
                        end

                        CI_POLY_PWMACC: begin
                            if (dil_req_rs1[31:24] != '0 || dil_req_rs2[31:8] != '0)
                                decoded_status = CI_STATUS_ERR_RSVD;
                            else if (!slot_valid(dil_req_rs1[7:0]) ||
                                     !slot_valid(dil_req_rs1[15:8]) ||
                                     !slot_valid(dil_req_rs1[23:16]) ||
                                     !slot_valid(dil_req_rs2[7:0]))
                                decoded_status = CI_STATUS_ERR_ID;
                            else if (dil_req_rs1[7] != dil_req_rs1[23] ||
                                     dil_req_rs1[7] == dil_req_rs1[15] ||
                                     dil_req_rs1[15] != dil_req_rs2[7])
                                decoded_status = CI_STATUS_ERR_BANK;
                        end

                        default: begin
                            if (dil_req_rs1[31:16] != '0 || dil_req_rs2[31:8] != '0)
                                decoded_status = CI_STATUS_ERR_RSVD;
                            else if (!slot_valid(dil_req_rs1[7:0]) ||
                                     !slot_valid(dil_req_rs1[15:8]) ||
                                     !slot_valid(dil_req_rs2[7:0]))
                                decoded_status = CI_STATUS_ERR_ID;
                            else if (dil_req_rs1[7] == dil_req_rs1[15] ||
                                     dil_req_rs1[15] != dil_req_rs2[7])
                                decoded_status = CI_STATUS_ERR_BANK;
                        end
                    endcase
                end
            end

            CI_GROUP_SHAKE: begin
                if (ci_shake_op_valid(dil_req_funct3)) begin
                    req_kind = CMD_SHAKE;
                    if (dil_req_rs1[31:16] != '0 || dil_req_rs2 != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!req_ctx_id_valid || !req_desc_id_valid)
                        decoded_status = CI_STATUS_ERR_ID;
                    else if (!req_shake_phase_valid)
                        decoded_status = CI_STATUS_ERR_OP;
                    else if ((dil_req_funct3 == CI_SHAKE_INIT_ABSORB_128 ||
                              dil_req_funct3 == CI_SHAKE_INIT_ABSORB_256 ||
                              dil_req_funct3 == CI_SHAKE_ABSORB) &&
                             !descriptor_input_valid(req_in_addr, req_in_len))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else if (dil_req_funct3 == CI_SHAKE_SQUEEZE &&
                             !descriptor_output_valid(req_out_addr, req_rate_bytes))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_CFG: begin
                if (dil_req_funct3 == CI_CFG_SETCFG) begin
                    req_kind = CMD_CFG;
                    if (!profile_valid(dil_req_rs1[2:0]))
                        decoded_status = CI_STATUS_ERR_OP;
                    else if (dil_req_rs1[31:3] != '0 || dil_req_rs2 != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            default: begin end
        endcase
    end

    assign poly_memory_active = state_r == WR_POLY_START || state_r == WR_POLY_WAIT;
    assign poly_start = state_r == WR_POLY_START;

    operation_module #(.ZETAS_INIT_FILE(ZETAS_INIT_FILE)) poly_engine (
        .clk,
        .rst,
        .start(poly_start),
        .mode(active_poly_mode),
        .encode_mode(2'd2),
        .done(poly_done),
        .addra1(poly_addra1),
        .addrb1(poly_addrb1),
        .doa1(poly_doa1),
        .dob1(poly_dob1),
        .web1(poly_web1),
        .dib1(poly_dib1),
        .addra2(poly_addra2),
        .addrb2(poly_addrb2),
        .doa2(poly_doa2),
        .web2(poly_web2),
        .dib2(poly_dib2)
    );

    always_comb begin
        poly_doa1 = active_bank_swap ? phy1_doa : phy0_doa;
        poly_dob1 = active_bank_swap ? phy1_dob : phy0_dob;
        poly_doa2 = active_bank_swap ? phy0_doa : phy1_doa;
    end

    keccak_top shake_engine (
        .clk,
        .rst,
        .cmd_valid(shake_cmd_valid),
        .cmd_ready(shake_cmd_ready),
        .cmd_op(active_shake_op),
        .cmd_len_bytes(active_in_len),
        .ctx_state_i(shake_ctx_state[active_ctx_id]),
        .ctx_mode_i(shake_ctx_mode[active_ctx_id]),
        .ctx_phase_i(shake_ctx_phase[active_ctx_id]),
        .ctx_pos_i(shake_ctx_pos[active_ctx_id]),
        .in_valid(shake_in_valid),
        .in_ready(shake_in_ready),
        .in_data(shake_in_data),
        .out_valid(shake_out_valid),
        .out_ready(shake_out_ready),
        .out_data(shake_out_data),
        .done(shake_done),
        .error(shake_error),
        .ctx_state_o(shake_state_o),
        .ctx_mode_o(shake_mode_o),
        .ctx_phase_o(shake_phase_o),
        .ctx_pos_o(shake_pos_o)
    );

    assign shake_cmd_valid = state_r == WR_SHAKE_START;
    assign shake_in_valid = state_r == WR_SHAKE_WAIT && active_in_sent < active_in_len;
    assign shake_out_ready = state_r == WR_SHAKE_WAIT;

    always_comb begin
        int unsigned byte_addr;
        int unsigned input_end;
        shake_in_data = '0;
        input_end = active_in_addr + active_in_len;
        for (int i = 0; i < 8; i++) begin
            byte_addr = active_in_addr + active_in_sent + i;
            if (byte_addr < SHAKE_BUF_BYTES &&
                byte_addr < input_end)
                shake_in_data[8*i +: 8] = shake_buf[byte_addr];
        end
    end

    assign dil_rsp_ready = state_r == WR_RESPOND;
    assign dil_rsp_result = response_status;
    assign dil_busy = state_r != WR_IDLE;

    assign mmio_req_ready = state_r == WR_IDLE && !dil_req_valid && !mmio_rsp_valid;

    initial begin
        if (POLY_SLOTS_PER_BANK == 0 || POLY_SLOTS_PER_BANK > 128)
            $error("POLY_SLOTS_PER_BANK must be in 1..128");
        if (SHAKE_BUF_BYTES == 0 || SHAKE_BUF_BYTES > 65536)
            $error("SHAKE_BUF_BYTES must be in 1..65536");
        if (SHAKE_DESC_NUM == 0 || SHAKE_DESC_NUM > 256)
            $error("SHAKE_DESC_NUM must be in 1..256");
        if (SHAKE_CTX_NUM < 2 || SHAKE_CTX_NUM > 256)
            $error("SHAKE_CTX_NUM must be in 2..256");
    end

    always_ff @(posedge clk) begin
        int unsigned mmio_id;
        int unsigned mmio_slot;
        int unsigned mmio_coeff;
        int unsigned mmio_word;
        int unsigned desc_word;
        logic [95:0] mmio_old_word;
        logic [23:0] mmio_old_coeff;
        logic [23:0] mmio_new_coeff;

        if (!rst && poly_memory_active) begin
            if (!active_bank_swap) begin
                phy0_doa <= poly_bank0[active_a_id[6:0] * POLY_WORDS_PER_SLOT + poly_addra1];
                phy0_dob <= poly_bank0[active_c_id[6:0] * POLY_WORDS_PER_SLOT + poly_addrb1];
                phy1_doa <= poly_bank1[active_b_id[6:0] * POLY_WORDS_PER_SLOT + poly_addra2];
                phy1_dob <= poly_bank1[active_dst_id[6:0] * POLY_WORDS_PER_SLOT + poly_addrb2];
                if (poly_web1)
                    poly_bank0[active_c_id[6:0] * POLY_WORDS_PER_SLOT + poly_addrb1] <= poly_dib1;
                if (poly_web2)
                    poly_bank1[active_dst_id[6:0] * POLY_WORDS_PER_SLOT + poly_addrb2] <= poly_dib2;
            end else begin
                phy1_doa <= poly_bank1[active_a_id[6:0] * POLY_WORDS_PER_SLOT + poly_addra1];
                phy1_dob <= poly_bank1[active_c_id[6:0] * POLY_WORDS_PER_SLOT + poly_addrb1];
                phy0_doa <= poly_bank0[active_b_id[6:0] * POLY_WORDS_PER_SLOT + poly_addra2];
                phy0_dob <= poly_bank0[active_dst_id[6:0] * POLY_WORDS_PER_SLOT + poly_addrb2];
                if (poly_web1)
                    poly_bank1[active_c_id[6:0] * POLY_WORDS_PER_SLOT + poly_addrb1] <= poly_dib1;
                if (poly_web2)
                    poly_bank0[active_dst_id[6:0] * POLY_WORDS_PER_SLOT + poly_addrb2] <= poly_dib2;
            end
        end

        if (rst) begin
            mmio_rsp_valid <= 1'b0;
            mmio_rsp_rdata <= '0;
        end else begin
            if (mmio_rsp_valid && mmio_rsp_ready)
                mmio_rsp_valid <= 1'b0;

            if (mmio_req_valid && mmio_req_ready) begin
                mmio_rsp_valid <= 1'b1;
                mmio_rsp_rdata <= '0;
                unique case (mmio_req_window)
                    CI_MMIO_NORMAL,
                    CI_MMIO_NTT: begin
                        mmio_id = mmio_req_offset[17:10];
                        mmio_slot = mmio_req_offset[16:10];
                        mmio_coeff = mmio_req_offset[9:2];
                        mmio_word = mmio_slot * POLY_WORDS_PER_SLOT + (mmio_coeff >> 2);
                        if (mmio_req_offset[1:0] == 2'b00 &&
                            mmio_slot < POLY_SLOTS_PER_BANK) begin
                            if (mmio_id[7])
                                mmio_old_word = poly_bank1[mmio_word];
                            else
                                mmio_old_word = poly_bank0[mmio_word];
                            mmio_old_coeff = mmio_old_word[(mmio_coeff[1:0] * 24) +: 24];
                            mmio_rsp_rdata <= {8'd0, mmio_old_coeff};

                            if (mmio_req_write) begin
                                mmio_new_coeff = mmio_old_coeff;
                                for (int b = 0; b < 3; b++)
                                    if (mmio_req_wstrb[b])
                                        mmio_new_coeff[8*b +: 8] = mmio_req_wdata[8*b +: 8];
                                mmio_old_word[(mmio_coeff[1:0] * 24) +: 24] = mmio_new_coeff;
                                if (mmio_id[7])
                                    poly_bank1[mmio_word] <= mmio_old_word;
                                else
                                    poly_bank0[mmio_word] <= mmio_old_word;
                            end
                        end
                    end

                    CI_MMIO_SHAKE: begin
                        if (mmio_req_offset < 18'h00800 && mmio_req_offset[1:0] == 2'b00) begin
                            desc_word = mmio_req_offset[10:2];
                            if (desc_word < SHAKE_DESC_NUM * 2) begin
                                mmio_rsp_rdata <= shake_desc[desc_word];
                                if (mmio_req_write) begin
                                    for (int b = 0; b < 4; b++)
                                        if (mmio_req_wstrb[b])
                                            shake_desc[desc_word][8*b +: 8] <= mmio_req_wdata[8*b +: 8];
                                end
                            end
                        end else if (mmio_req_offset >= 18'h01000 &&
                                     mmio_req_offset - 18'h01000 + 4 <= SHAKE_BUF_BYTES) begin
                            for (int b = 0; b < 4; b++) begin
                                mmio_rsp_rdata[8*b +: 8] <= shake_buf[mmio_req_offset - 18'h01000 + b];
                                if (mmio_req_write && mmio_req_wstrb[b])
                                    shake_buf[mmio_req_offset - 18'h01000 + b] <= mmio_req_wdata[8*b +: 8];
                            end
                        end
                    end

                    default: begin end
                endcase
            end

            if (state_r == WR_SHAKE_WAIT && shake_done && !shake_error &&
                active_shake_op == CI_SHAKE_SQUEEZE) begin
                for (int i = 0; i < SHAKE_MAX_RATE_BYTES; i++)
                    if (i < active_rate_bytes)
                        shake_buf[active_out_addr + i] <= shake_out_stage[i];
            end
        end
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            state_r <= WR_IDLE;
            response_status <= CI_STATUS_OK;
            sec_lvl <= ML_DSA_44;
            active_poly_mode <= '0;
            active_bank_swap <= 1'b0;
            active_a_id <= '0;
            active_b_id <= '0;
            active_c_id <= '0;
            active_dst_id <= '0;
            active_shake_op <= '0;
            active_ctx_id <= '0;
            active_in_addr <= '0;
            active_in_len <= '0;
            active_out_addr <= '0;
            active_in_sent <= '0;
            active_rate_bytes <= '0;
            active_out_written <= '0;
            for (int i = 0; i < SHAKE_CTX_NUM; i++) begin
                shake_ctx_state[i] <= '0;
                shake_ctx_mode[i] <= KECCAK_MODE_SHAKE128;
                shake_ctx_phase[i] <= KECCAK_PHASE_EMPTY;
                shake_ctx_pos[i] <= '0;
            end
        end else begin
            unique case (state_r)
                WR_IDLE: begin
                    if (dil_req_valid) begin
                        response_status <= decoded_status;
                        if (decoded_status != CI_STATUS_OK) begin
                            state_r <= WR_RESPOND;
                        end else begin
                            unique case (req_kind)
                                CMD_CFG: begin
                                    sec_lvl <= dil_req_rs1[2:0];
                                    state_r <= WR_RESPOND;
                                end

                                CMD_POLY: begin
                                    active_poly_mode <= poly_mode;
                                    active_bank_swap <= dil_req_rs1[7];
                                    active_a_id <= dil_req_rs1[7:0];
                                    active_b_id <= dil_req_rs1[15:8];
                                    if (dil_req_funct3 == CI_POLY_NTT ||
                                        dil_req_funct3 == CI_POLY_INTT)
                                        active_c_id <= dil_req_rs1[7:0];
                                    else
                                        active_c_id <= dil_req_rs1[23:16];
                                    active_dst_id <= dil_req_rs2[7:0];
                                    state_r <= WR_POLY_START;
                                end

                                CMD_SHAKE: begin
                                    active_shake_op <= dil_req_funct3;
                                    active_ctx_id <= dil_req_rs1[7:0];
                                    active_in_addr <= req_in_addr;
                                    active_in_len <= req_in_len;
                                    active_out_addr <= req_out_addr;
                                    active_in_sent <= '0;
                                    active_out_written <= '0;
                                    if (dil_req_funct3 == CI_SHAKE_INIT_ABSORB_128)
                                        active_rate_bytes <= keccak_rate_bytes(KECCAK_MODE_SHAKE128);
                                    else if (dil_req_funct3 == CI_SHAKE_INIT_ABSORB_256)
                                        active_rate_bytes <= keccak_rate_bytes(KECCAK_MODE_SHAKE256);
                                    else
                                        active_rate_bytes <= req_rate_bytes;
                                    state_r <= WR_SHAKE_START;
                                end

                                default: begin
                                    response_status <= CI_STATUS_ERR_OP;
                                    state_r <= WR_RESPOND;
                                end
                            endcase
                        end
                    end
                end

                WR_POLY_START: state_r <= WR_POLY_WAIT;

                WR_POLY_WAIT: begin
                    if (poly_done) begin
                        response_status <= CI_STATUS_OK;
                        state_r <= WR_RESPOND;
                    end
                end

                WR_SHAKE_START: begin
                    if (shake_cmd_ready)
                        state_r <= WR_SHAKE_WAIT;
                end

                WR_SHAKE_WAIT: begin
                    if (shake_in_valid && shake_in_ready) begin
                        if (active_in_len - active_in_sent > 16'd8)
                            active_in_sent <= active_in_sent + 16'd8;
                        else
                            active_in_sent <= active_in_len;
                    end

                    if (shake_out_valid && shake_out_ready) begin
                        for (int i = 0; i < 8; i++)
                            shake_out_stage[active_out_written + i] <= shake_out_data[8*i +: 8];
                        active_out_written <= active_out_written + 8'd8;
                    end

                    if (shake_done) begin
                        if (shake_error) begin
                            response_status <= CI_STATUS_ERR_OP;
                        end else begin
                            shake_ctx_state[active_ctx_id] <= shake_state_o;
                            shake_ctx_mode[active_ctx_id] <= shake_mode_o;
                            shake_ctx_phase[active_ctx_id] <= shake_phase_o;
                            shake_ctx_pos[active_ctx_id] <= shake_pos_o;
                            response_status <= CI_STATUS_OK;
                        end
                        state_r <= WR_RESPOND;
                    end
                end

                WR_RESPOND: state_r <= WR_IDLE;

                default: state_r <= WR_IDLE;
            endcase
        end
    end
endmodule
