//------------------------------------------------------------------------------
// Module      : mldsa_ci_wrapper
// Description : Blocking ML-DSA CI, MMIO and SHAKE-context wrapper.
// Author      : Nguyen Van Hung
// Date        : 2026-12-17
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

    input  logic          dil_req,
    output logic          dil_gnt,
    input  logic [6:0]    dil_group,
    input  logic [2:0]    dil_op,
    input  logic [31:0]   dil_src,
    input  logic [31:0]   dil_dst,
    output logic          dil_rvalid,
    output logic [31:0]   dil_status,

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
    localparam int unsigned POLY_ADDR_WIDTH = $clog2(POLY_MEM_WORDS);
    localparam int unsigned SHAKE_MAX_RATE_BYTES = 168;

    typedef enum logic [4:0] {
        WR_IDLE,
        WR_POLY_START,
        WR_POLY_WAIT,
        WR_SHAKE_START,
        WR_SHAKE_WAIT,
        WR_SHAKE_COMMIT,
        WR_SAMPLE_CLEAR,
        WR_SAMPLE_INIT,
        WR_SAMPLE_INIT_WAIT,
        WR_SAMPLE_FINAL,
        WR_SAMPLE_FINAL_WAIT,
        WR_SAMPLE_SQUEEZE,
        WR_SAMPLE_SQUEEZE_WAIT,
        WR_SAMPLE_PROCESS,
        WR_ROUND_RUN,
        WR_DECOMP_START,
        WR_DECOMP_RUN,
        WR_MKHINT_START,
        WR_MKHINT_RUN,
        WR_USEHINT_START,
        WR_USEHINT_RUN,
        WR_CHECK_RUN,
        WR_PACK_START,
        WR_PACK_RUN,
        WR_UNPACK_START,
        WR_UNPACK_RUN,
        WR_RESPOND
    } wrapper_state_t;

    typedef enum logic [3:0] {
        CMD_NONE,
        CMD_POLY,
        CMD_SHAKE,
        CMD_CFG,
        CMD_SAMPLE,
        CMD_ROUND,
        CMD_DECOMP,
        CMD_MKHINT,
        CMD_USEHINT,
        CMD_CHECK,
        CMD_PACK,
        CMD_UNPACK
    } command_kind_t;

    wrapper_state_t state_r;
    command_kind_t  req_kind;
    logic [31:0]    decoded_status;
    logic [31:0]    response_status;
    logic           dil_busy;

    logic                  poly0_ena, poly0_wea, poly0_enb, poly0_web;
    logic                  poly1_ena, poly1_wea, poly1_enb, poly1_web;
    logic [POLY_ADDR_WIDTH-1:0] poly0_addra, poly0_addrb;
    logic [POLY_ADDR_WIDTH-1:0] poly1_addra, poly1_addrb;
    logic [95:0] poly0_dina, poly0_dinb, poly0_douta, poly0_doutb;
    logic [95:0] poly1_dina, poly1_dinb, poly1_douta, poly1_doutb;

    logic        ext_mem_rd0_en, ext_mem_rd1_en;
    logic [7:0]  ext_mem_rd0_slot, ext_mem_rd1_slot;
    logic [5:0]  ext_mem_rd0_word, ext_mem_rd1_word;
    logic [95:0] ext_mem_rd0_data, ext_mem_rd1_data;
    logic        ext_mem_wr0_en, ext_mem_wr1_en;
    logic [7:0]  ext_mem_wr0_slot, ext_mem_wr1_slot;
    logic [5:0]  ext_mem_wr0_word, ext_mem_wr1_word;
    logic [95:0] ext_mem_wr0_data, ext_mem_wr1_data;
    logic [2:0]  ext_mem_phase;
    logic [95:0] ext_result0, ext_result1;

    logic        mmio_poly_pending, mmio_poly_write, mmio_poly_bank;
    logic        mmio_poly_issue;
    logic [POLY_ADDR_WIDTH-1:0] mmio_poly_addr;
    logic [POLY_ADDR_WIDTH-1:0] mmio_issue_addr;
    logic [1:0]  mmio_poly_lane;
    logic [31:0] mmio_poly_wdata;
    logic [3:0]  mmio_poly_wstrb;

    logic [7:0]  sample_pending_idx0, sample_pending_idx1;
    logic [23:0] sample_pending_value0, sample_pending_value1;
    logic        sample_pending_two;
    logic        sample_pending_last;

    logic [31:0]  shake_desc [0:SHAKE_DESC_NUM*2-1];
    logic [15:0] buf_rd_addr, buf_wr_addr;
    logic [63:0] buf_rd_data, buf_wr_data;
    logic [7:0] buf_wr_mask;
    logic [7:0] shake_commit_index;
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

    logic [2:0] active_ext_op;
    logic [7:0] active_src0_id, active_src1_id;
    logic [7:0] active_dst0_id, active_dst1_id;
    logic [7:0] active_desc_id;
    logic [7:0] active_vector_count;
    logic [15:0] active_nonce;
    logic [15:0] active_ext_in_addr, active_ext_in_len, active_ext_out_addr;
    logic [15:0] active_ext_bytes;
    logic [8:0] ext_word_index;
    logic [8:0] ext_input_count, ext_output_count, ext_wait_count;
    logic ext_reject;

    logic [1599:0] sample_ctx_state;
    logic [1:0] sample_ctx_mode, sample_ctx_phase;
    logic [7:0] sample_ctx_pos;
    logic [7:0] sample_xof_stage [0:SHAKE_MAX_RATE_BYTES-1];
    logic [15:0] sample_in_sent;
    logic [7:0] sample_out_written;
    logic [8:0] sample_coeff_index;
    logic [7:0] sample_byte_index;
    logic sample_nibble_high, sample_challenge_loaded;
    logic [63:0] sample_challenge_sign;
    logic [8:0] sample_challenge_i;

    logic [95:0] decomp_di, decomp_doa, decomp_dob;
    logic decomp_valid_i, decomp_ready_i, decomp_valid_o;
    logic [95:0] mkhint_poly0_i, mkhint_poly1_i;
    logic mkhint_valid_i, mkhint_ready_i, mkhint_valid_o, mkhint_reject;
    logic [63:0] mkhint_data_o;
    logic [63:0] usehint_data_i;
    logic usehint_valid_i, usehint_ready_i;
    logic [95:0] usehint_poly0_i, usehint_poly1_i, usehint_poly_o;
    logic usehint_poly_valid_i, usehint_poly_ready_i, usehint_poly_valid_o;
    logic usehint_malformed;
    logic [91:0] encoder_di;
    logic [95:0] encoder_word_i;
    logic encoder_valid_i, encoder_ready_i, encoder_valid_o;
    logic [63:0] encoder_data_o;
    logic [63:0] decoder_data_i;
    logic decoder_valid_i, decoder_ready_i, decoder_valid_o;
    logic [91:0] decoder_samples_o;
    logic norm_reject;
    logic [95:0] norm_word_i;

    logic [2:0]    poly_mode;
    logic          poly_start, poly_done;
    logic [5:0]    poly_addra1, poly_addrb1, poly_addra2, poly_addrb2;
    logic [95:0]   poly_doa1, poly_dob1, poly_doa2;
    logic          poly_web1, poly_web2;
    logic [95:0]   poly_dib1, poly_dib2;
    logic          poly_memory_active;

    logic          shake_cmd_valid, shake_cmd_ready;
    logic [2:0]    shake_cmd_op;
    logic [15:0]   shake_cmd_len;
    logic          shake_in_valid, shake_in_ready;
    logic [63:0]   shake_in_data;
    logic          shake_out_valid, shake_out_ready;
    logic [63:0]   shake_out_data;
    logic          shake_done, shake_error;
    logic [1599:0] shake_state_o;
    logic [1:0]    shake_mode_o, shake_phase_o;
    logic [7:0]    shake_pos_o;
    logic [1599:0] shake_ctx_state_i;
    logic [1:0]    shake_ctx_mode_i, shake_ctx_phase_i;
    logic [7:0]    shake_ctx_pos_i;

    logic [1:0]  req_ctx_mode, req_ctx_phase;
    logic [7:0]  req_ctx_pos;
    logic [31:0] req_desc_word0, req_desc_word1;
    logic [15:0] req_in_addr, req_in_len, req_out_addr;
    logic [7:0]  req_rate_bytes;
    logic        req_ctx_id_valid, req_desc_id_valid;
    logic        req_shake_phase_valid;
    logic [7:0]  req_ext_desc_id;
    logic        req_ext_desc_id_valid;
    logic [31:0] req_ext_desc_word0, req_ext_desc_word1;
    logic [15:0] req_ext_in_addr, req_ext_in_len, req_ext_out_addr;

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

    function automatic logic descriptor_range_valid(
        input logic [15:0] addr,
        input logic [15:0] length
    );
        int unsigned end_addr;
        begin
            end_addr = addr + length;
            return addr[2:0] == 3'd0 && end_addr <= SHAKE_BUF_BYTES;
        end
    endfunction

    function automatic logic vector_valid(
        input logic [7:0] base_id,
        input int unsigned count
    );
        return count != 0 && base_id[6:0] < POLY_SLOTS_PER_BANK &&
               base_id[6:0] + count <= POLY_SLOTS_PER_BANK;
    endfunction

    function automatic logic [POLY_ADDR_WIDTH-1:0] poly_addr(
        input logic [7:0] slot_id,
        input logic [5:0] word_index
    );
        poly_addr = slot_id[6:0] * POLY_WORDS_PER_SLOT + word_index;
    endfunction

    function automatic logic [95:0] replace_coeff(
        input logic [95:0] word_value,
        input logic [1:0]  lane,
        input logic [23:0] value
    );
        logic [95:0] next_word;
        begin
            next_word = word_value;
            next_word[24*lane +: 24] = value;
            return next_word;
        end
    endfunction

    function automatic int unsigned packing_bits(
        input logic [2:0] profile,
        input logic [2:0] mode
    );
        case (mode)
            CI_PACK_T0: packing_bits = 13;
            CI_PACK_T1: packing_bits = 10;
            CI_PACK_S1,
            CI_PACK_S2: packing_bits = profile == ML_DSA_65 ? 4 : 3;
            CI_PACK_W1: packing_bits = profile == ML_DSA_44 ? 6 : 4;
            CI_PACK_Z:  packing_bits = profile == ML_DSA_44 ? 18 : 20;
            default:    packing_bits = 0;
        endcase
    endfunction

    function automatic int unsigned packing_bytes(
        input logic [2:0] profile,
        input logic [2:0] mode
    );
        packing_bytes = 32 * packing_bits(profile, mode);
    endfunction

    function automatic logic [23:0] power2round_low(input logic [23:0] value);
        integer signed a;
        integer signed a0;
        integer signed a1;
        begin
            a = value[22:0];
            a1 = (a + 4095) >>> 13;
            a0 = a - (a1 <<< 13);
            if (a0 < 0)
                a0 = a0 + MLDSA_Q;
            power2round_low = a0[23:0];
        end
    endfunction

    function automatic logic [23:0] power2round_high(input logic [23:0] value);
        integer signed a;
        integer signed a1;
        begin
            a = value[22:0];
            a1 = (a + 4095) >>> 13;
            power2round_high = a1[23:0];
        end
    endfunction

    function automatic logic [95:0] power2round_low_word(input logic [95:0] value);
        begin
            for (int i = 0; i < 4; i++)
                power2round_low_word[24*i +: 24] = power2round_low(value[24*i +: 24]);
        end
    endfunction

    function automatic logic [95:0] power2round_high_word(input logic [95:0] value);
        begin
            for (int i = 0; i < 4; i++)
                power2round_high_word[24*i +: 24] = power2round_high(value[24*i +: 24]);
        end
    endfunction

    function automatic logic [7:0] sample_byte(input int unsigned byte_index);
        return byte_index < SHAKE_MAX_RATE_BYTES ? sample_xof_stage[byte_index] : '0;
    endfunction

    function automatic logic [3:0] sample_nibble(
        input int unsigned byte_index,
        input logic high_nibble
    );
        logic [7:0] byte_value;
        begin
            byte_value = sample_byte(byte_index);
            return high_nibble ? byte_value[7:4] : byte_value[3:0];
        end
    endfunction

    function automatic logic [19:0] sample_bits(
        input int unsigned bit_index,
        input int unsigned bit_count
    );
        logic [19:0] value;
        logic [7:0] byte_value;
        begin
            value = '0;
            for (int i = 0; i < 20; i++) begin
                byte_value = sample_byte((bit_index + i) >> 3);
                if (i < bit_count)
                    value[i] = byte_value[(bit_index + i) & 3'd7];
            end
            return value;
        end
    endfunction

    always_comb begin
        req_ctx_id_valid = dil_src[7:0] < SHAKE_CTX_NUM;
        req_desc_id_valid = dil_src[15:8] < SHAKE_DESC_NUM;
        req_ctx_mode = KECCAK_MODE_SHAKE128;
        req_ctx_phase = KECCAK_PHASE_EMPTY;
        req_ctx_pos = '0;
        req_desc_word0 = '0;
        req_desc_word1 = '0;

        if (req_ctx_id_valid) begin
            req_ctx_mode = shake_ctx_mode[dil_src[7:0]];
            req_ctx_phase = shake_ctx_phase[dil_src[7:0]];
            req_ctx_pos = shake_ctx_pos[dil_src[7:0]];
        end
        if (req_desc_id_valid) begin
            req_desc_word0 = shake_desc[{dil_src[15:8], 1'b0}];
            req_desc_word1 = shake_desc[{dil_src[15:8], 1'b1}];
        end

        req_in_addr = req_desc_word0[15:0];
        req_in_len = req_desc_word0[31:16];
        req_out_addr = req_desc_word1[15:0];
        req_rate_bytes = keccak_rate_bytes(req_ctx_mode);

        req_ext_desc_id = '0;
        unique case (dil_group)
            CI_GROUP_SAMPLE,
            CI_GROUP_UNPACK: req_ext_desc_id = dil_src[7:0];
            CI_GROUP_MKHINT,
            CI_GROUP_USEHINT: req_ext_desc_id = dil_src[23:16];
            CI_GROUP_PACK: req_ext_desc_id = dil_src[15:8];
            default: begin end
        endcase
        req_ext_desc_id_valid = req_ext_desc_id < SHAKE_DESC_NUM;
        req_ext_desc_word0 = '0;
        req_ext_desc_word1 = '0;
        if (req_ext_desc_id_valid) begin
            req_ext_desc_word0 = shake_desc[{req_ext_desc_id, 1'b0}];
            req_ext_desc_word1 = shake_desc[{req_ext_desc_id, 1'b1}];
        end
        req_ext_in_addr = req_ext_desc_word0[15:0];
        req_ext_in_len = req_ext_desc_word0[31:16];
        req_ext_out_addr = req_ext_desc_word1[15:0];

        req_shake_phase_valid = 1'b0;
        unique case (dil_op)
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
        poly_mode = ci_poly_engine_mode(dil_op);

        unique case (dil_group)
            CI_GROUP_POLY: begin
                if (ci_poly_op_valid(dil_op)) begin
                    req_kind = CMD_POLY;
                    decoded_status = CI_STATUS_OK;

                    unique case (dil_op)
                        CI_POLY_NTT,
                        CI_POLY_INTT: begin
                            if (dil_src[31:8] != '0 || dil_dst[31:8] != '0)
                                decoded_status = CI_STATUS_ERR_RSVD;
                            else if (!slot_valid(dil_src[7:0]) ||
                                     !slot_valid(dil_dst[7:0]))
                                decoded_status = CI_STATUS_ERR_ID;
                            else if (dil_src[7] != dil_dst[7])
                                decoded_status = CI_STATUS_ERR_BANK;
                            else if (dil_src[7:0] != dil_dst[7:0])
                                decoded_status = CI_STATUS_ERR_ALIAS;
                        end

                        CI_POLY_PWMACC: begin
                            if (dil_src[31:24] != '0 || dil_dst[31:8] != '0)
                                decoded_status = CI_STATUS_ERR_RSVD;
                            else if (!slot_valid(dil_src[7:0]) ||
                                     !slot_valid(dil_src[15:8]) ||
                                     !slot_valid(dil_src[23:16]) ||
                                     !slot_valid(dil_dst[7:0]))
                                decoded_status = CI_STATUS_ERR_ID;
                            else if (dil_src[7] != dil_src[23] ||
                                     dil_src[7] == dil_src[15] ||
                                     dil_src[15] != dil_dst[7])
                                decoded_status = CI_STATUS_ERR_BANK;
                        end

                        default: begin
                            if (dil_src[31:16] != '0 || dil_dst[31:8] != '0)
                                decoded_status = CI_STATUS_ERR_RSVD;
                            else if (!slot_valid(dil_src[7:0]) ||
                                     !slot_valid(dil_src[15:8]) ||
                                     !slot_valid(dil_dst[7:0]))
                                decoded_status = CI_STATUS_ERR_ID;
                            else if (dil_src[7] == dil_src[15] ||
                                     dil_src[15] != dil_dst[7])
                                decoded_status = CI_STATUS_ERR_BANK;
                        end
                    endcase
                end
            end

            CI_GROUP_SHAKE: begin
                if (ci_shake_op_valid(dil_op)) begin
                    req_kind = CMD_SHAKE;
                    if (dil_src[31:16] != '0 || dil_dst != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!req_ctx_id_valid || !req_desc_id_valid)
                        decoded_status = CI_STATUS_ERR_ID;
                    else if (!req_shake_phase_valid)
                        decoded_status = CI_STATUS_ERR_OP;
                    else if ((dil_op == CI_SHAKE_INIT_ABSORB_128 ||
                              dil_op == CI_SHAKE_INIT_ABSORB_256 ||
                              dil_op == CI_SHAKE_ABSORB) &&
                             !descriptor_input_valid(req_in_addr, req_in_len))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else if (dil_op == CI_SHAKE_SQUEEZE &&
                             !descriptor_output_valid(req_out_addr, req_rate_bytes))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_CFG: begin
                if (dil_op == CI_CFG_SETCFG) begin
                    req_kind = CMD_CFG;
                    if (!profile_valid(dil_src[2:0]))
                        decoded_status = CI_STATUS_ERR_OP;
                    else if (dil_src[31:3] != '0 || dil_dst != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_SAMPLE: begin
                if (ci_sample_op_valid(dil_op)) begin
                    req_kind = CMD_SAMPLE;
                    if (dil_dst[31:8] != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!req_ext_desc_id_valid || !slot_valid(dil_dst[7:0]))
                        decoded_status = CI_STATUS_ERR_ID;
                    else if ((dil_op == CI_SAMPLE_EXPANDA && dil_src[31:24] != '0) ||
                             ((dil_op == CI_SAMPLE_EXPANDS || dil_op == CI_SAMPLE_EXPANDMASK) &&
                              dil_src[15:8] != '0) ||
                             (dil_op == CI_SAMPLE_CHALLENGE && dil_src[31:8] != '0))
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!descriptor_input_valid(req_ext_in_addr, req_ext_in_len))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else if ((dil_op == CI_SAMPLE_EXPANDA && req_ext_in_len != 16'd32) ||
                             ((dil_op == CI_SAMPLE_EXPANDS || dil_op == CI_SAMPLE_EXPANDMASK) &&
                              req_ext_in_len != 16'd64) ||
                             (dil_op == CI_SAMPLE_CHALLENGE &&
                              req_ext_in_len != profile_ctilde_bits(sec_lvl) / 8))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_ROUND: begin
                if (dil_op == CI_ROUND_POWER2ROUND) begin
                    req_kind = CMD_ROUND;
                    if (dil_src[31:8] != '0 || dil_dst[31:16] != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!slot_valid(dil_src[7:0]) || !slot_valid(dil_dst[7:0]) ||
                             !slot_valid(dil_dst[15:8]))
                        decoded_status = CI_STATUS_ERR_ID;
                    else if (dil_dst[7:0] == dil_dst[15:8])
                        decoded_status = CI_STATUS_ERR_ALIAS;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_DECOMP: begin
                if (dil_op == CI_DECOMP_DECOMPOSE) begin
                    req_kind = CMD_DECOMP;
                    if (dil_src[31:8] != '0 || dil_dst[31:16] != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!slot_valid(dil_src[7:0]) || !slot_valid(dil_dst[7:0]) ||
                             !slot_valid(dil_dst[15:8]))
                        decoded_status = CI_STATUS_ERR_ID;
                    else if (dil_dst[7:0] == dil_dst[15:8] ||
                             dil_src[7:0] == dil_dst[7:0] ||
                             dil_src[7:0] == dil_dst[15:8])
                        decoded_status = CI_STATUS_ERR_ALIAS;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_MKHINT: begin
                if (dil_op == CI_MKHINT_MAKEHINT) begin
                    req_kind = CMD_MKHINT;
                    if (dil_src[31:24] != '0 || dil_dst != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!req_ext_desc_id_valid || !vector_valid(dil_src[7:0], profile_k(sec_lvl)) ||
                             !vector_valid(dil_src[15:8], profile_k(sec_lvl)))
                        decoded_status = CI_STATUS_ERR_ID;
                    else if (!descriptor_range_valid(req_ext_out_addr, profile_hint_bytes(sec_lvl)))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_USEHINT: begin
                if (dil_op == CI_USEHINT_USEHINT) begin
                    req_kind = CMD_USEHINT;
                    if (dil_src[31:24] != '0 || dil_dst[31:8] != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!req_ext_desc_id_valid || !vector_valid(dil_src[7:0], profile_k(sec_lvl)) ||
                             !vector_valid(dil_src[15:8], profile_k(sec_lvl)) ||
                             !vector_valid(dil_dst[7:0], profile_k(sec_lvl)))
                        decoded_status = CI_STATUS_ERR_ID;
                    else if (!descriptor_input_valid(req_ext_in_addr, req_ext_in_len) ||
                             req_ext_in_len != profile_hint_bytes(sec_lvl))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_CHECK: begin
                if (dil_op == CI_CHECK_GAMMA2 || dil_op == CI_CHECK_GAMMA1) begin
                    req_kind = CMD_CHECK;
                    if (dil_src[31:16] != '0 || dil_dst != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!vector_valid(dil_src[7:0], dil_src[15:8]))
                        decoded_status = CI_STATUS_ERR_ID;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_PACK: begin
                if (ci_pack_op_valid(dil_op)) begin
                    req_kind = CMD_PACK;
                    if (dil_src[31:16] != '0 || dil_dst != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!slot_valid(dil_src[7:0]) || !req_ext_desc_id_valid)
                        decoded_status = CI_STATUS_ERR_ID;
                    else if (!descriptor_range_valid(req_ext_out_addr, packing_bytes(sec_lvl, dil_op)))
                        decoded_status = CI_STATUS_ERR_DESC;
                    else
                        decoded_status = CI_STATUS_OK;
                end
            end

            CI_GROUP_UNPACK: begin
                if (ci_pack_op_valid(dil_op)) begin
                    req_kind = CMD_UNPACK;
                    if (dil_src[31:8] != '0 || dil_dst[31:8] != '0)
                        decoded_status = CI_STATUS_ERR_RSVD;
                    else if (!req_ext_desc_id_valid || !slot_valid(dil_dst[7:0]))
                        decoded_status = CI_STATUS_ERR_ID;
                    else if (!descriptor_input_valid(req_ext_in_addr, req_ext_in_len) ||
                             req_ext_in_len != packing_bytes(sec_lvl, dil_op))
                        decoded_status = CI_STATUS_ERR_DESC;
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
        .encode_mode(active_poly_mode == 3'd1 ? 2'd1 : 2'd2),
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

    mldsa_ci_poly_bank #(
        .DATA_WIDTH(96),
        .DEPTH(POLY_MEM_WORDS),
        .ADDR_WIDTH(POLY_ADDR_WIDTH)
    ) poly_bank0 (
        .clk,
        .ena(poly0_ena), .wea(poly0_wea), .addra(poly0_addra), .dina(poly0_dina), .douta(poly0_douta),
        .enb(poly0_enb), .web(poly0_web), .addrb(poly0_addrb), .dinb(poly0_dinb), .doutb(poly0_doutb)
    );

    mldsa_ci_poly_bank #(
        .DATA_WIDTH(96),
        .DEPTH(POLY_MEM_WORDS),
        .ADDR_WIDTH(POLY_ADDR_WIDTH)
    ) poly_bank1 (
        .clk,
        .ena(poly1_ena), .wea(poly1_wea), .addra(poly1_addra), .dina(poly1_dina), .douta(poly1_douta),
        .enb(poly1_enb), .web(poly1_web), .addrb(poly1_addrb), .dinb(poly1_dinb), .doutb(poly1_doutb)
    );

    always_comb begin : poly_bank_arbiter
        logic bank0_a_used, bank0_b_used, bank1_a_used, bank1_b_used;

        poly0_ena = 1'b0; poly0_wea = 1'b0; poly0_addra = '0; poly0_dina = '0;
        poly0_enb = 1'b0; poly0_web = 1'b0; poly0_addrb = '0; poly0_dinb = '0;
        poly1_ena = 1'b0; poly1_wea = 1'b0; poly1_addra = '0; poly1_dina = '0;
        poly1_enb = 1'b0; poly1_web = 1'b0; poly1_addrb = '0; poly1_dinb = '0;
        ext_mem_rd0_data = '0;
        ext_mem_rd1_data = '0;
        bank0_a_used = 1'b0; bank0_b_used = 1'b0;
        bank1_a_used = 1'b0; bank1_b_used = 1'b0;

        if (poly_memory_active) begin
            if (!active_bank_swap) begin
                poly0_ena = 1'b1; poly0_addra = poly_addr(active_a_id, poly_addra1);
                poly0_enb = 1'b1; poly0_web = poly_web1;
                poly0_addrb = poly_addr(active_c_id, poly_addrb1); poly0_dinb = poly_dib1;
                poly1_ena = 1'b1; poly1_addra = poly_addr(active_b_id, poly_addra2);
                poly1_enb = 1'b1; poly1_web = poly_web2;
                poly1_addrb = poly_addr(active_dst_id, poly_addrb2); poly1_dinb = poly_dib2;
            end else begin
                poly1_ena = 1'b1; poly1_addra = poly_addr(active_a_id, poly_addra1);
                poly1_enb = 1'b1; poly1_web = poly_web1;
                poly1_addrb = poly_addr(active_c_id, poly_addrb1); poly1_dinb = poly_dib1;
                poly0_ena = 1'b1; poly0_addra = poly_addr(active_b_id, poly_addra2);
                poly0_enb = 1'b1; poly0_web = poly_web2;
                poly0_addrb = poly_addr(active_dst_id, poly_addrb2); poly0_dinb = poly_dib2;
            end
        end else if (mmio_poly_pending) begin
            if (mmio_poly_bank) begin
                poly1_ena = 1'b1;
                poly1_wea = mmio_poly_write;
                poly1_addra = mmio_poly_addr;
                poly1_dina = replace_coeff(poly1_douta, mmio_poly_lane,
                    (poly1_douta[24*mmio_poly_lane +: 24] & ~{
                        {8{mmio_poly_wstrb[2]}}, {8{mmio_poly_wstrb[1]}}, {8{mmio_poly_wstrb[0]}}}) |
                    (mmio_poly_wdata[23:0] & {
                        {8{mmio_poly_wstrb[2]}}, {8{mmio_poly_wstrb[1]}}, {8{mmio_poly_wstrb[0]}}}));
            end else begin
                poly0_ena = 1'b1;
                poly0_wea = mmio_poly_write;
                poly0_addra = mmio_poly_addr;
                poly0_dina = replace_coeff(poly0_douta, mmio_poly_lane,
                    (poly0_douta[24*mmio_poly_lane +: 24] & ~{
                        {8{mmio_poly_wstrb[2]}}, {8{mmio_poly_wstrb[1]}}, {8{mmio_poly_wstrb[0]}}}) |
                    (mmio_poly_wdata[23:0] & {
                        {8{mmio_poly_wstrb[2]}}, {8{mmio_poly_wstrb[1]}}, {8{mmio_poly_wstrb[0]}}}));
            end
        end else if (mmio_poly_issue) begin
            if (mmio_req_offset[17]) begin
                poly1_ena = 1'b1;
                poly1_addra = mmio_issue_addr;
            end else begin
                poly0_ena = 1'b1;
                poly0_addra = mmio_issue_addr;
            end
        end else begin
            if (ext_mem_rd0_en) begin
                if (ext_mem_rd0_slot[7]) begin
                    poly1_ena = 1'b1; poly1_addra = poly_addr(ext_mem_rd0_slot, ext_mem_rd0_word);
                    ext_mem_rd0_data = poly1_douta; bank1_a_used = 1'b1;
                end else begin
                    poly0_ena = 1'b1; poly0_addra = poly_addr(ext_mem_rd0_slot, ext_mem_rd0_word);
                    ext_mem_rd0_data = poly0_douta; bank0_a_used = 1'b1;
                end
            end
            if (ext_mem_rd1_en) begin
                if (ext_mem_rd1_slot[7]) begin
                    if (!bank1_a_used) begin
                        poly1_ena = 1'b1; poly1_addra = poly_addr(ext_mem_rd1_slot, ext_mem_rd1_word);
                        ext_mem_rd1_data = poly1_douta; bank1_a_used = 1'b1;
                    end else begin
                        poly1_enb = 1'b1; poly1_addrb = poly_addr(ext_mem_rd1_slot, ext_mem_rd1_word);
                        ext_mem_rd1_data = poly1_doutb; bank1_b_used = 1'b1;
                    end
                end else begin
                    if (!bank0_a_used) begin
                        poly0_ena = 1'b1; poly0_addra = poly_addr(ext_mem_rd1_slot, ext_mem_rd1_word);
                        ext_mem_rd1_data = poly0_douta; bank0_a_used = 1'b1;
                    end else begin
                        poly0_enb = 1'b1; poly0_addrb = poly_addr(ext_mem_rd1_slot, ext_mem_rd1_word);
                        ext_mem_rd1_data = poly0_doutb; bank0_b_used = 1'b1;
                    end
                end
            end
            if (ext_mem_wr0_en) begin
                if (ext_mem_wr0_slot[7]) begin
                    if (!bank1_a_used) begin
                        poly1_ena = 1'b1; poly1_wea = 1'b1; poly1_addra = poly_addr(ext_mem_wr0_slot, ext_mem_wr0_word); poly1_dina = ext_mem_wr0_data; bank1_a_used = 1'b1;
                    end else begin
                        poly1_enb = 1'b1; poly1_web = 1'b1; poly1_addrb = poly_addr(ext_mem_wr0_slot, ext_mem_wr0_word); poly1_dinb = ext_mem_wr0_data; bank1_b_used = 1'b1;
                    end
                end else begin
                    if (!bank0_a_used) begin
                        poly0_ena = 1'b1; poly0_wea = 1'b1; poly0_addra = poly_addr(ext_mem_wr0_slot, ext_mem_wr0_word); poly0_dina = ext_mem_wr0_data; bank0_a_used = 1'b1;
                    end else begin
                        poly0_enb = 1'b1; poly0_web = 1'b1; poly0_addrb = poly_addr(ext_mem_wr0_slot, ext_mem_wr0_word); poly0_dinb = ext_mem_wr0_data; bank0_b_used = 1'b1;
                    end
                end
            end
            if (ext_mem_wr1_en) begin
                if (ext_mem_wr1_slot[7]) begin
                    if (!bank1_a_used) begin
                        poly1_ena = 1'b1; poly1_wea = 1'b1; poly1_addra = poly_addr(ext_mem_wr1_slot, ext_mem_wr1_word); poly1_dina = ext_mem_wr1_data;
                    end else begin
                        poly1_enb = 1'b1; poly1_web = 1'b1; poly1_addrb = poly_addr(ext_mem_wr1_slot, ext_mem_wr1_word); poly1_dinb = ext_mem_wr1_data;
                    end
                end else begin
                    if (!bank0_a_used) begin
                        poly0_ena = 1'b1; poly0_wea = 1'b1; poly0_addra = poly_addr(ext_mem_wr1_slot, ext_mem_wr1_word); poly0_dina = ext_mem_wr1_data;
                    end else begin
                        poly0_enb = 1'b1; poly0_web = 1'b1; poly0_addrb = poly_addr(ext_mem_wr1_slot, ext_mem_wr1_word); poly0_dinb = ext_mem_wr1_data;
                    end
                end
            end
        end
    end

    always_comb begin
        poly_doa1 = active_bank_swap ? poly1_douta : poly0_douta;
        poly_dob1 = active_bank_swap ? poly1_doutb : poly0_doutb;
        poly_doa2 = active_bank_swap ? poly0_douta : poly1_douta;
    end

    always_comb begin
        decomp_di = ext_mem_rd0_data;
        decomp_valid_i = state_r == WR_DECOMP_RUN && ext_mem_phase == 3'd1 &&
                         ext_input_count < POLY_WORDS_PER_SLOT;

        mkhint_poly0_i = ext_mem_rd0_data;
        mkhint_poly1_i = ext_mem_rd1_data;
        mkhint_valid_i = state_r == WR_MKHINT_RUN && ext_mem_phase == 3'd1 &&
                          ext_input_count < active_vector_count * POLY_WORDS_PER_SLOT;

        usehint_data_i = '0;
        for (int i = 0; i < 8; i++)
            if (ext_input_count * 8 + i < active_ext_in_len)
                usehint_data_i[8*i +: 8] = buf_rd_data[8*i +: 8];
        usehint_valid_i = state_r == WR_USEHINT_RUN &&
                          ext_input_count < ((active_ext_in_len + 7) >> 3);
        usehint_poly0_i = ext_mem_rd0_data;
        usehint_poly1_i = ext_mem_rd1_data;
        usehint_poly_valid_i = state_r == WR_USEHINT_RUN &&
                               ext_input_count == ((active_ext_in_len + 7) >> 3) &&
                               ext_wait_count == 0 && ext_mem_phase == 3'd1 &&
                               ext_word_index < active_vector_count * POLY_WORDS_PER_SLOT;

        encoder_di = '0;
        encoder_word_i = ext_mem_rd0_data;
        for (int i = 0; i < 4; i++)
            encoder_di[23*i +: 23] = encoder_word_i[24*i +: 23];
        encoder_valid_i = state_r == WR_PACK_RUN && ext_mem_phase == 3'd1 &&
                          ext_input_count < POLY_WORDS_PER_SLOT;

        decoder_data_i = '0;
        for (int i = 0; i < 8; i++)
            if (ext_input_count * 8 + i < active_ext_in_len)
                decoder_data_i[8*i +: 8] = buf_rd_data[8*i +: 8];
        decoder_valid_i = state_r == WR_UNPACK_RUN &&
                          ext_input_count < ((active_ext_in_len + 7) >> 3);

        norm_word_i = ext_mem_rd0_data;
    end

    always_comb begin : extension_memory_commands
        logic [95:0] decoder_word;

        ext_mem_rd0_en = 1'b0; ext_mem_rd0_slot = '0; ext_mem_rd0_word = '0;
        ext_mem_rd1_en = 1'b0; ext_mem_rd1_slot = '0; ext_mem_rd1_word = '0;
        ext_mem_wr0_en = 1'b0; ext_mem_wr0_slot = '0; ext_mem_wr0_word = '0; ext_mem_wr0_data = '0;
        ext_mem_wr1_en = 1'b0; ext_mem_wr1_slot = '0; ext_mem_wr1_word = '0; ext_mem_wr1_data = '0;
        decoder_word = '0;
        for (int i = 0; i < 4; i++)
            decoder_word[24*i +: 24] = {1'b0, decoder_samples_o[23*i +: 23]};

        unique case (state_r)
            WR_SAMPLE_CLEAR: begin
                ext_mem_wr0_en = 1'b1;
                ext_mem_wr0_slot = active_dst0_id;
                ext_mem_wr0_word = ext_word_index[5:0];
                ext_mem_wr0_data = '0;
            end

            WR_SAMPLE_PROCESS: begin
                if (ext_mem_phase == 3'd1) begin
                    ext_mem_rd0_en = 1'b1;
                    ext_mem_rd0_slot = active_dst0_id;
                    ext_mem_rd0_word = sample_pending_idx0[7:2];
                    if (sample_pending_two) begin
                        ext_mem_rd1_en = 1'b1;
                        ext_mem_rd1_slot = active_dst0_id;
                        ext_mem_rd1_word = sample_pending_idx1[7:2];
                    end
                end else if (ext_mem_phase == 3'd2) begin
                    ext_mem_wr0_en = 1'b1;
                    ext_mem_wr0_slot = active_dst0_id;
                    ext_mem_wr0_word = sample_pending_idx0[7:2];
                    if (sample_pending_two) begin
                        if (sample_pending_idx0[7:2] == sample_pending_idx1[7:2]) begin
                            ext_mem_wr0_data = replace_coeff(
                                replace_coeff(ext_mem_rd0_data, sample_pending_idx0[1:0],
                                    ext_mem_rd0_data[24*sample_pending_idx1[1:0] +: 24]),
                                sample_pending_idx1[1:0], sample_pending_value1);
                        end else begin
                            ext_mem_wr0_data = replace_coeff(ext_mem_rd0_data, sample_pending_idx0[1:0],
                                ext_mem_rd1_data[24*sample_pending_idx1[1:0] +: 24]);
                            ext_mem_wr1_en = 1'b1;
                            ext_mem_wr1_slot = active_dst0_id;
                            ext_mem_wr1_word = sample_pending_idx1[7:2];
                            ext_mem_wr1_data = replace_coeff(ext_mem_rd1_data, sample_pending_idx1[1:0],
                                sample_pending_value1);
                        end
                    end else begin
                        ext_mem_wr0_data = replace_coeff(ext_mem_rd0_data, sample_pending_idx0[1:0],
                            sample_pending_value0);
                    end
                end
            end

            WR_ROUND_RUN: begin
                if (ext_mem_phase == 3'd0) begin
                    ext_mem_rd0_en = 1'b1;
                    ext_mem_rd0_slot = active_src0_id;
                    ext_mem_rd0_word = ext_word_index[5:0];
                end else if (ext_mem_phase == 3'd2) begin
                    ext_mem_wr0_en = 1'b1;
                    ext_mem_wr0_slot = active_dst0_id;
                    ext_mem_wr0_word = ext_word_index[5:0];
                    ext_mem_wr0_data = ext_result0;
                end else if (ext_mem_phase == 3'd3) begin
                    ext_mem_wr0_en = 1'b1;
                    ext_mem_wr0_slot = active_dst1_id;
                    ext_mem_wr0_word = ext_word_index[5:0];
                    ext_mem_wr0_data = ext_result1;
                end
            end

            WR_DECOMP_RUN: begin
                if (ext_mem_phase == 3'd0) begin
                    ext_mem_rd0_en = 1'b1;
                    ext_mem_rd0_slot = active_src0_id;
                    ext_mem_rd0_word = ext_input_count[5:0];
                end else if (ext_mem_phase == 3'd3) begin
                    ext_mem_wr0_en = 1'b1;
                    ext_mem_wr0_slot = active_dst0_id;
                    ext_mem_wr0_word = ext_output_count[5:0];
                    ext_mem_wr0_data = ext_result0;
                end else if (ext_mem_phase == 3'd4) begin
                    ext_mem_wr0_en = 1'b1;
                    ext_mem_wr0_slot = active_dst1_id;
                    ext_mem_wr0_word = ext_output_count[5:0];
                    ext_mem_wr0_data = ext_result1;
                end
            end

            WR_MKHINT_RUN: begin
                if (ext_mem_phase == 3'd0 &&
                    ext_input_count < active_vector_count * POLY_WORDS_PER_SLOT) begin
                    ext_mem_rd0_en = 1'b1;
                    ext_mem_rd0_slot = active_src0_id + (ext_input_count >> 6);
                    ext_mem_rd0_word = ext_input_count[5:0];
                    ext_mem_rd1_en = 1'b1;
                    ext_mem_rd1_slot = active_src1_id + (ext_input_count >> 6);
                    ext_mem_rd1_word = ext_input_count[5:0];
                end
            end

            WR_USEHINT_RUN: begin
                if (ext_input_count == ((active_ext_in_len + 7) >> 3) &&
                    ext_wait_count == 0) begin
                    if (ext_mem_phase == 3'd0) begin
                        ext_mem_rd0_en = 1'b1;
                        ext_mem_rd0_slot = active_src0_id + (ext_word_index >> 6);
                        ext_mem_rd0_word = ext_word_index[5:0];
                        ext_mem_rd1_en = 1'b1;
                        ext_mem_rd1_slot = active_src1_id + (ext_word_index >> 6);
                        ext_mem_rd1_word = ext_word_index[5:0];
                    end else if (ext_mem_phase == 3'd2) begin
                        ext_mem_wr0_en = 1'b1;
                        ext_mem_wr0_slot = active_dst0_id + (ext_output_count >> 6);
                        ext_mem_wr0_word = ext_output_count[5:0];
                        ext_mem_wr0_data = ext_result0;
                    end
                end
            end

            WR_CHECK_RUN: begin
                if (ext_mem_phase == 3'd0) begin
                    ext_mem_rd0_en = 1'b1;
                    ext_mem_rd0_slot = active_src0_id + (ext_word_index >> 6);
                    ext_mem_rd0_word = ext_word_index[5:0];
                end
            end

            WR_PACK_RUN: begin
                if (ext_mem_phase == 3'd0 && ext_input_count < POLY_WORDS_PER_SLOT) begin
                    ext_mem_rd0_en = 1'b1;
                    ext_mem_rd0_slot = active_src0_id;
                    ext_mem_rd0_word = ext_input_count[5:0];
                end
            end

            WR_UNPACK_RUN: begin
                if (decoder_valid_o) begin
                    ext_mem_wr0_en = 1'b1;
                    ext_mem_wr0_slot = active_dst0_id;
                    ext_mem_wr0_word = ext_output_count[5:0];
                    ext_mem_wr0_data = decoder_word;
                end
            end

            default: begin end
        endcase
    end

    decomposer_unit decomp_engine (
        .rst(rst || state_r != WR_DECOMP_RUN),
        .clk,
        .sec_lvl,
        .valid_i(decomp_valid_i),
        .ready_i(decomp_ready_i),
        .di(decomp_di),
        .doa(decomp_doa),
        .dob(decomp_dob),
        .valid_o(decomp_valid_o),
        .ready_o(1'b1)
    );

    makehint mkhint_engine (
        .rst(rst || state_r != WR_MKHINT_RUN),
        .clk,
        .sec_lvl,
        .reject_hint(mkhint_reject),
        .poly0_ie(mkhint_poly0_i),
        .poly1_ie(mkhint_poly1_i),
        .poly_valid_ie(mkhint_valid_i),
        .poly_ready_i(mkhint_ready_i),
        .hint_o(mkhint_data_o),
        .hint_valid_o(mkhint_valid_o),
        .hint_ready_o(1'b1)
    );

    usehint usehint_engine (
        .rst(rst || (state_r != WR_USEHINT_START && state_r != WR_USEHINT_RUN)),
        .clk,
        .start(state_r == WR_USEHINT_START),
        .sec_lvl,
        .di(usehint_data_i),
        .valid_i(usehint_valid_i),
        .ready_i(usehint_ready_i),
        .poly0_i(usehint_poly0_i),
        .poly1_i(usehint_poly1_i),
        .poly_valid_i(usehint_poly_valid_i),
        .poly_ready_i(usehint_poly_ready_i),
        .poly_o(usehint_poly_o),
        .poly_valid_o(usehint_poly_valid_o),
        .poly_ready_o(1'b1),
        .malformed_hint(usehint_malformed)
    );

    encoder encoder_engine (
        .rst(rst || state_r != WR_PACK_RUN),
        .clk,
        .sec_lvl,
        .encode_mode(active_ext_op),
        .valid_i(encoder_valid_i),
        .ready_i(encoder_ready_i),
        .di(encoder_di),
        .dout(encoder_data_o),
        .valid_o(encoder_valid_o),
        .ready_o(1'b1)
    );

    decoder decoder_engine (
        .rst(rst || state_r != WR_UNPACK_RUN),
        .clk,
        .sec_lvl,
        .encode_modei(active_ext_op),
        .valid_i(decoder_valid_i),
        .ready_i(decoder_ready_i),
        .di(decoder_data_i),
        .samples(decoder_samples_o),
        .valid_o(decoder_valid_o),
        .ready_o(1'b1)
    );

    norm_check check_engine (
        .sec_lvl,
        .mode(active_ext_op[1:0]),
        .validi(state_r == WR_CHECK_RUN && ext_mem_phase == 3'd1),
        .di(norm_word_i),
        .rej(norm_reject)
    );

    keccak_top shake_engine (
        .clk,
        .rst,
        .cmd_valid(shake_cmd_valid),
        .cmd_ready(shake_cmd_ready),
        .cmd_op(shake_cmd_op),
        .cmd_len_bytes(shake_cmd_len),
        .ctx_state_i(shake_ctx_state_i),
        .ctx_mode_i(shake_ctx_mode_i),
        .ctx_phase_i(shake_ctx_phase_i),
        .ctx_pos_i(shake_ctx_pos_i),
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

    always_comb begin
        int unsigned byte_addr;
        int unsigned input_end;
        int unsigned sample_input_len;
        int unsigned input_index;

        shake_cmd_valid = 1'b0;
        shake_cmd_op = active_shake_op;
        shake_cmd_len = active_in_len;
        shake_ctx_state_i = shake_ctx_state[active_ctx_id];
        shake_ctx_mode_i = shake_ctx_mode[active_ctx_id];
        shake_ctx_phase_i = shake_ctx_phase[active_ctx_id];
        shake_ctx_pos_i = shake_ctx_pos[active_ctx_id];
        shake_in_valid = state_r == WR_SHAKE_WAIT && active_in_sent < active_in_len;
        shake_out_ready = state_r == WR_SHAKE_WAIT;
        shake_in_data = '0;
        input_end = active_in_addr + active_in_len;

        if (state_r == WR_SHAKE_START)
            shake_cmd_valid = 1'b1;

        if (state_r == WR_SAMPLE_INIT || state_r == WR_SAMPLE_FINAL ||
            state_r == WR_SAMPLE_SQUEEZE || state_r == WR_SAMPLE_INIT_WAIT ||
            state_r == WR_SAMPLE_FINAL_WAIT || state_r == WR_SAMPLE_SQUEEZE_WAIT) begin
            shake_ctx_state_i = sample_ctx_state;
            shake_ctx_mode_i = sample_ctx_mode;
            shake_ctx_phase_i = sample_ctx_phase;
            shake_ctx_pos_i = sample_ctx_pos;
            sample_input_len = active_ext_in_len +
                               (active_ext_op == CI_SAMPLE_CHALLENGE ? 0 : 2);
            unique case (state_r)
                WR_SAMPLE_INIT: begin
                    shake_cmd_valid = 1'b1;
                    shake_cmd_op = active_ext_op == CI_SAMPLE_EXPANDA ?
                                   KECCAK_OP_INIT_ABSORB_128 : KECCAK_OP_INIT_ABSORB_256;
                    shake_cmd_len = sample_input_len;
                end
                WR_SAMPLE_FINAL: begin
                    shake_cmd_valid = 1'b1;
                    shake_cmd_op = KECCAK_OP_FINALIZE;
                    shake_cmd_len = '0;
                end
                WR_SAMPLE_SQUEEZE: begin
                    shake_cmd_valid = 1'b1;
                    shake_cmd_op = KECCAK_OP_SQUEEZE;
                    shake_cmd_len = '0;
                end
                WR_SAMPLE_INIT_WAIT: begin
                    shake_in_valid = sample_in_sent < sample_input_len;
                    for (int i = 0; i < 8; i++) begin
                        input_index = sample_in_sent + i;
                        if (input_index < active_ext_in_len)
                            shake_in_data[8*i +: 8] = buf_rd_data[8*i +: 8];
                        else if (input_index < sample_input_len)
                            shake_in_data[8*i +: 8] = active_nonce[8*(input_index-active_ext_in_len) +: 8];
                    end
                end
                WR_SAMPLE_SQUEEZE_WAIT: shake_out_ready = 1'b1;
                default: begin end
            endcase
        end else begin
            for (int i = 0; i < 8; i++) begin
                byte_addr = active_in_addr + active_in_sent + i;
                if (byte_addr < SHAKE_BUF_BYTES && byte_addr < input_end)
                    shake_in_data[8*i +: 8] = buf_rd_data[8*i +: 8];
            end
        end
    end

    mldsa_ci_byte_buffer #(.BYTES(SHAKE_BUF_BYTES)) byte_buffer (
        .clk, .rd_addr(buf_rd_addr), .rd_data(buf_rd_data),
        .wr_addr(buf_wr_addr), .wr_data(buf_wr_data), .wr_mask(buf_wr_mask)
    );

    always_comb begin : byte_buffer_ports
        buf_rd_addr = active_in_addr + active_in_sent;
        case (state_r)
            WR_IDLE: buf_rd_addr = 16'(mmio_req_offset - 18'h01000);
            WR_SAMPLE_INIT_WAIT: buf_rd_addr = active_ext_in_addr + sample_in_sent;
            WR_USEHINT_RUN, WR_UNPACK_RUN:
                buf_rd_addr = active_ext_in_addr + ext_input_count * 8;
            default: begin end
        endcase

        buf_wr_addr = '0;
        buf_wr_data = '0;
        buf_wr_mask = '0;
        if (!rst) begin
            if (mmio_req_valid && mmio_req_ready && mmio_req_write &&
                mmio_req_window == CI_MMIO_SHAKE && mmio_req_offset >= 18'h01000 &&
                mmio_req_offset - 18'h01000 + 4 <= SHAKE_BUF_BYTES) begin
                buf_wr_addr = 16'(mmio_req_offset - 18'h01000);
                buf_wr_data = {32'd0, mmio_req_wdata};
                buf_wr_mask = {4'd0, mmio_req_wstrb};
            end else if (state_r == WR_SHAKE_COMMIT) begin
                buf_wr_addr = active_out_addr + shake_commit_index;
                for (int i = 0; i < 8; i++) begin
                    if (shake_commit_index + i < active_rate_bytes) begin
                        buf_wr_mask[i] = 1'b1;
                        buf_wr_data[8*i +: 8] = shake_out_stage[shake_commit_index + i];
                    end
                end
            end else if ((state_r == WR_PACK_RUN && encoder_valid_o) ||
                         (state_r == WR_MKHINT_RUN && mkhint_valid_o)) begin
                buf_wr_addr = active_ext_out_addr + ext_output_count * 8;
                buf_wr_data = state_r == WR_PACK_RUN ? encoder_data_o : mkhint_data_o;
                for (int i = 0; i < 8; i++)
                    buf_wr_mask[i] = ext_output_count * 8 + i < active_ext_bytes;
            end
        end
    end

    assign dil_gnt = state_r == WR_IDLE;
    assign dil_rvalid = state_r == WR_RESPOND;
    assign dil_status = response_status;
    assign dil_busy = state_r != WR_IDLE;

    assign mmio_req_ready = state_r == WR_IDLE && !dil_req && !mmio_rsp_valid && !mmio_poly_pending;
    // Window 1 addresses an NTT-domain polynomial by FIPS 204 index: the word
    // index is rotated into the internal NTT layout produced by the NTT engine.
    assign mmio_issue_addr = (mmio_req_offset[16:10] * POLY_WORDS_PER_SLOT) +
                             ((mmio_req_window == CI_MMIO_NTT) ?
                              {mmio_req_offset[5:4], mmio_req_offset[9:6]} :
                              mmio_req_offset[9:4]);
    assign mmio_poly_issue = mmio_req_valid && mmio_req_ready &&
                             (mmio_req_window == CI_MMIO_NORMAL || mmio_req_window == CI_MMIO_NTT) &&
                             mmio_req_offset[1:0] == 2'b00 &&
                             mmio_req_offset[16:10] < POLY_SLOTS_PER_BANK;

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
        int unsigned desc_word;

        if (rst) begin
            mmio_rsp_valid <= 1'b0;
            mmio_rsp_rdata <= '0;
            mmio_poly_pending <= 1'b0;
            mmio_poly_write <= 1'b0;
            mmio_poly_bank <= 1'b0;
            mmio_poly_addr <= '0;
            mmio_poly_lane <= '0;
            mmio_poly_wdata <= '0;
            mmio_poly_wstrb <= '0;
        end else begin
            if (mmio_rsp_valid && mmio_rsp_ready)
                mmio_rsp_valid <= 1'b0;

            if (mmio_poly_pending) begin
                mmio_rsp_valid <= 1'b1;
                if (mmio_poly_bank)
                    mmio_rsp_rdata <= {8'd0, poly1_douta[24*mmio_poly_lane +: 24]};
                else
                    mmio_rsp_rdata <= {8'd0, poly0_douta[24*mmio_poly_lane +: 24]};
                mmio_poly_pending <= 1'b0;
            end

            if (mmio_req_valid && mmio_req_ready) begin
                mmio_rsp_rdata <= '0;
                unique case (mmio_req_window)
                    CI_MMIO_NORMAL,
                    CI_MMIO_NTT: begin
                        if (mmio_poly_issue) begin
                            mmio_poly_pending <= 1'b1;
                            mmio_poly_write <= mmio_req_write;
                            mmio_poly_bank <= mmio_req_offset[17];
                            mmio_poly_addr <= mmio_issue_addr;
                            mmio_poly_lane <= mmio_req_offset[3:2];
                            mmio_poly_wdata <= mmio_req_wdata;
                            mmio_poly_wstrb <= mmio_req_wstrb;
                        end else begin
                            mmio_rsp_valid <= 1'b1;
                        end
                    end

                    CI_MMIO_SHAKE: begin
                        mmio_rsp_valid <= 1'b1;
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
                                mmio_rsp_rdata[8*b +: 8] <= buf_rd_data[8*b +: 8];
                            end
                        end
                    end

                    default: begin end
                endcase
            end

        end
    end

    always_ff @(posedge clk) begin : wrapper_control
        int unsigned sample_value;
        int signed sample_signed;
        if (rst) begin
            state_r <= WR_IDLE;
            shake_commit_index <= '0;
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
            active_ext_op <= '0;
            active_src0_id <= '0;
            active_src1_id <= '0;
            active_dst0_id <= '0;
            active_dst1_id <= '0;
            active_desc_id <= '0;
            active_vector_count <= '0;
            active_nonce <= '0;
            active_ext_in_addr <= '0;
            active_ext_in_len <= '0;
            active_ext_out_addr <= '0;
            active_ext_bytes <= '0;
            ext_word_index <= '0;
            ext_input_count <= '0;
            ext_output_count <= '0;
            ext_wait_count <= '0;
            ext_mem_phase <= '0;
            ext_result0 <= '0;
            ext_result1 <= '0;
            ext_reject <= 1'b0;
            sample_ctx_state <= '0;
            sample_ctx_mode <= KECCAK_MODE_SHAKE128;
            sample_ctx_phase <= KECCAK_PHASE_EMPTY;
            sample_ctx_pos <= '0;
            sample_in_sent <= '0;
            sample_out_written <= '0;
            sample_coeff_index <= '0;
            sample_byte_index <= '0;
            sample_nibble_high <= 1'b0;
            sample_challenge_loaded <= 1'b0;
            sample_challenge_sign <= '0;
            sample_challenge_i <= '0;
            sample_pending_idx0 <= '0;
            sample_pending_idx1 <= '0;
            sample_pending_value0 <= '0;
            sample_pending_value1 <= '0;
            sample_pending_two <= 1'b0;
            sample_pending_last <= 1'b0;
            for (int i = 0; i < SHAKE_CTX_NUM; i++) begin
                shake_ctx_state[i] <= '0;
                shake_ctx_mode[i] <= KECCAK_MODE_SHAKE128;
                shake_ctx_phase[i] <= KECCAK_PHASE_EMPTY;
                shake_ctx_pos[i] <= '0;
            end
            for (int i = 0; i < SHAKE_MAX_RATE_BYTES; i++)
                sample_xof_stage[i] <= '0;
        end else begin
            unique case (state_r)
                WR_IDLE: begin
                    if (dil_req) begin
                        response_status <= decoded_status;
                        if (decoded_status != CI_STATUS_OK) begin
                            state_r <= WR_RESPOND;
                        end else begin
                            unique case (req_kind)
                                CMD_CFG: begin
                                    sec_lvl <= dil_src[2:0];
                                    state_r <= WR_RESPOND;
                                end

                                CMD_POLY: begin
                                    active_poly_mode <= poly_mode;
                                    active_bank_swap <= dil_src[7];
                                    active_a_id <= dil_src[7:0];
                                    active_b_id <= dil_src[15:8];
                                    if (dil_op == CI_POLY_NTT ||
                                        dil_op == CI_POLY_INTT)
                                        active_c_id <= dil_src[7:0];
                                    else
                                        active_c_id <= dil_src[23:16];
                                    active_dst_id <= dil_dst[7:0];
                                    state_r <= WR_POLY_START;
                                end

                                CMD_SHAKE: begin
                                    active_shake_op <= dil_op;
                                    active_ctx_id <= dil_src[7:0];
                                    active_in_addr <= req_in_addr;
                                    active_in_len <= req_in_len;
                                    active_out_addr <= req_out_addr;
                                    active_in_sent <= '0;
                                    active_out_written <= '0;
                                    if (dil_op == CI_SHAKE_INIT_ABSORB_128)
                                        active_rate_bytes <= keccak_rate_bytes(KECCAK_MODE_SHAKE128);
                                    else if (dil_op == CI_SHAKE_INIT_ABSORB_256)
                                        active_rate_bytes <= keccak_rate_bytes(KECCAK_MODE_SHAKE256);
                                    else
                                        active_rate_bytes <= req_rate_bytes;
                                    state_r <= WR_SHAKE_START;
                                end

                                CMD_SAMPLE: begin
                                    active_ext_op <= dil_op;
                                    active_desc_id <= req_ext_desc_id;
                                    active_dst0_id <= dil_dst[7:0];
                                    active_ext_in_addr <= req_ext_in_addr;
                                    active_ext_in_len <= req_ext_in_len;
                                    active_nonce <= dil_op == CI_SAMPLE_EXPANDA ?
                                                    {dil_src[15:8], dil_src[23:16]} : dil_src[31:16];
                                    sample_ctx_state <= '0;
                                    sample_ctx_mode <= KECCAK_MODE_SHAKE128;
                                    sample_ctx_phase <= KECCAK_PHASE_EMPTY;
                                    sample_ctx_pos <= '0;
                                    sample_in_sent <= '0;
                                    sample_out_written <= '0;
                                    sample_coeff_index <= '0;
                                    sample_byte_index <= '0;
                                    sample_nibble_high <= 1'b0;
                                    sample_challenge_loaded <= 1'b0;
                                    sample_challenge_sign <= '0;
                                    sample_challenge_i <= MLDSA_N - profile_tau(sec_lvl);
                                    ext_word_index <= '0;
                                    ext_mem_phase <= '0;
                                    sample_pending_two <= 1'b0;
                                    sample_pending_last <= 1'b0;
                                    state_r <= dil_op == CI_SAMPLE_CHALLENGE ?
                                               WR_SAMPLE_CLEAR : WR_SAMPLE_INIT;
                                end

                                CMD_ROUND: begin
                                    active_ext_op <= dil_op;
                                    active_src0_id <= dil_src[7:0];
                                    active_dst0_id <= dil_dst[7:0];
                                    active_dst1_id <= dil_dst[15:8];
                                    ext_word_index <= '0;
                                    ext_mem_phase <= '0;
                                    state_r <= WR_ROUND_RUN;
                                end

                                CMD_DECOMP: begin
                                    active_ext_op <= dil_op;
                                    active_src0_id <= dil_src[7:0];
                                    active_dst0_id <= dil_dst[7:0];
                                    active_dst1_id <= dil_dst[15:8];
                                    ext_input_count <= '0;
                                    ext_output_count <= '0;
                                    ext_mem_phase <= '0;
                                    state_r <= WR_DECOMP_START;
                                end

                                CMD_MKHINT: begin
                                    active_ext_op <= dil_op;
                                    active_src0_id <= dil_src[7:0];
                                    active_src1_id <= dil_src[15:8];
                                    active_desc_id <= req_ext_desc_id;
                                    active_vector_count <= profile_k(sec_lvl);
                                    active_ext_out_addr <= req_ext_out_addr;
                                    active_ext_bytes <= profile_hint_bytes(sec_lvl);
                                    ext_input_count <= '0;
                                    ext_output_count <= '0;
                                    ext_mem_phase <= '0;
                                    ext_reject <= 1'b0;
                                    state_r <= WR_MKHINT_START;
                                end

                                CMD_USEHINT: begin
                                    active_ext_op <= dil_op;
                                    active_src0_id <= dil_src[7:0];
                                    active_src1_id <= dil_src[15:8];
                                    active_dst0_id <= dil_dst[7:0];
                                    active_desc_id <= req_ext_desc_id;
                                    active_vector_count <= profile_k(sec_lvl);
                                    active_ext_in_addr <= req_ext_in_addr;
                                    active_ext_in_len <= req_ext_in_len;
                                    ext_input_count <= '0;
                                    ext_output_count <= '0;
                                    ext_word_index <= '0;
                                    ext_wait_count <= '0;
                                    ext_mem_phase <= '0;
                                    ext_reject <= 1'b0;
                                    state_r <= WR_USEHINT_START;
                                end

                                CMD_CHECK: begin
                                    active_ext_op <= dil_op;
                                    active_src0_id <= dil_src[7:0];
                                    active_vector_count <= dil_src[15:8];
                                    ext_word_index <= '0;
                                    ext_mem_phase <= '0;
                                    ext_reject <= 1'b0;
                                    state_r <= WR_CHECK_RUN;
                                end

                                CMD_PACK: begin
                                    active_ext_op <= dil_op;
                                    active_src0_id <= dil_src[7:0];
                                    active_desc_id <= req_ext_desc_id;
                                    active_ext_out_addr <= req_ext_out_addr;
                                    active_ext_bytes <= packing_bytes(sec_lvl, dil_op);
                                    ext_input_count <= '0;
                                    ext_output_count <= '0;
                                    ext_mem_phase <= '0;
                                    state_r <= WR_PACK_START;
                                end

                                CMD_UNPACK: begin
                                    active_ext_op <= dil_op;
                                    active_desc_id <= req_ext_desc_id;
                                    active_dst0_id <= dil_dst[7:0];
                                    active_ext_in_addr <= req_ext_in_addr;
                                    active_ext_in_len <= req_ext_in_len;
                                    ext_input_count <= '0;
                                    ext_output_count <= '0;
                                    ext_mem_phase <= '0;
                                    state_r <= WR_UNPACK_START;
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
                        shake_commit_index <= '0;
                        state_r <= !shake_error && active_shake_op == CI_SHAKE_SQUEEZE ?
                                   WR_SHAKE_COMMIT : WR_RESPOND;
                    end
                end

                WR_SHAKE_COMMIT: begin
                    if (shake_commit_index + 8 >= active_rate_bytes) begin
                        state_r <= WR_RESPOND;
                    end else begin
                        shake_commit_index <= shake_commit_index + 8;
                    end
                end

                WR_SAMPLE_CLEAR: begin
                    if (ext_word_index == POLY_WORDS_PER_SLOT - 1) begin
                        ext_word_index <= '0;
                        state_r <= WR_SAMPLE_INIT;
                    end else begin
                        ext_word_index <= ext_word_index + 1'b1;
                    end
                end

                WR_SAMPLE_INIT: begin
                    if (shake_cmd_ready)
                        state_r <= WR_SAMPLE_INIT_WAIT;
                end

                WR_SAMPLE_INIT_WAIT: begin
                    if (shake_in_valid && shake_in_ready) begin
                        if (active_ext_in_len +
                            (active_ext_op == CI_SAMPLE_CHALLENGE ? 0 : 2) - sample_in_sent > 8)
                            sample_in_sent <= sample_in_sent + 8;
                        else
                            sample_in_sent <= active_ext_in_len +
                                              (active_ext_op == CI_SAMPLE_CHALLENGE ? 0 : 2);
                    end
                    if (shake_done) begin
                        if (shake_error) begin
                            response_status <= CI_STATUS_ERR_OP;
                            state_r <= WR_RESPOND;
                        end else begin
                            sample_ctx_state <= shake_state_o;
                            sample_ctx_mode <= shake_mode_o;
                            sample_ctx_phase <= shake_phase_o;
                            sample_ctx_pos <= shake_pos_o;
                            state_r <= WR_SAMPLE_FINAL;
                        end
                    end
                end

                WR_SAMPLE_FINAL: begin
                    if (shake_cmd_ready)
                        state_r <= WR_SAMPLE_FINAL_WAIT;
                end

                WR_SAMPLE_FINAL_WAIT: begin
                    if (shake_done) begin
                        if (shake_error) begin
                            response_status <= CI_STATUS_ERR_OP;
                            state_r <= WR_RESPOND;
                        end else begin
                            sample_ctx_state <= shake_state_o;
                            sample_ctx_mode <= shake_mode_o;
                            sample_ctx_phase <= shake_phase_o;
                            sample_ctx_pos <= shake_pos_o;
                            sample_out_written <= '0;
                            state_r <= WR_SAMPLE_SQUEEZE;
                        end
                    end
                end

                WR_SAMPLE_SQUEEZE: begin
                    if (shake_cmd_ready)
                        state_r <= WR_SAMPLE_SQUEEZE_WAIT;
                end

                WR_SAMPLE_SQUEEZE_WAIT: begin
                    if (shake_out_valid && shake_out_ready) begin
                        for (int i = 0; i < 8; i++)
                            sample_xof_stage[sample_out_written + i] <= shake_out_data[8*i +: 8];
                        sample_out_written <= sample_out_written + 8;
                    end
                    if (shake_done) begin
                        if (shake_error) begin
                            response_status <= CI_STATUS_ERR_OP;
                            state_r <= WR_RESPOND;
                        end else begin
                            sample_ctx_state <= shake_state_o;
                            sample_ctx_mode <= shake_mode_o;
                            sample_ctx_phase <= shake_phase_o;
                            sample_ctx_pos <= shake_pos_o;
                            sample_byte_index <= '0;
                            sample_nibble_high <= 1'b0;
                            sample_out_written <= '0;
                            state_r <= WR_SAMPLE_PROCESS;
                        end
                    end
                end

                WR_SAMPLE_PROCESS: begin
                    if (ext_mem_phase == 3'd1) begin
                        ext_mem_phase <= 3'd2;
                    end else if (ext_mem_phase == 3'd2) begin
                        ext_mem_phase <= '0;
                        if (sample_pending_last) begin
                            response_status <= CI_STATUS_OK;
                            state_r <= WR_RESPOND;
                        end
                    end else begin
                        unique case (active_ext_op)
                            CI_SAMPLE_EXPANDA: begin
                                if (sample_byte_index + 2 < SHAKE_MAX_RATE_BYTES) begin
                                    sample_value = sample_byte(sample_byte_index) |
                                                   (sample_byte(sample_byte_index + 1) << 8) |
                                                   ((sample_byte(sample_byte_index + 2) & 8'h7f) << 16);
                                    sample_byte_index <= sample_byte_index + 3;
                                    if (sample_value < MLDSA_Q) begin
                                        sample_pending_idx0 <= sample_coeff_index[7:0];
                                        sample_pending_value0 <= sample_value[23:0];
                                        sample_pending_two <= 1'b0;
                                        sample_pending_last <= sample_coeff_index == MLDSA_N - 1;
                                        ext_mem_phase <= 3'd1;
                                        if (sample_coeff_index != MLDSA_N - 1)
                                            sample_coeff_index <= sample_coeff_index + 1'b1;
                                    end
                                end else begin
                                    sample_out_written <= '0;
                                    state_r <= WR_SAMPLE_SQUEEZE;
                                end
                            end

                            CI_SAMPLE_EXPANDS: begin
                                if (sample_byte_index < SHAKE_MAX_RATE_BYTES) begin
                                    sample_value = sample_nibble(sample_byte_index, sample_nibble_high);
                                    if (sample_nibble_high) begin
                                        sample_nibble_high <= 1'b0;
                                        sample_byte_index <= sample_byte_index + 1'b1;
                                    end else begin
                                        sample_nibble_high <= 1'b1;
                                    end
                                    if ((profile_eta(sec_lvl) == 4 && sample_value < 9) ||
                                        (profile_eta(sec_lvl) == 2 && sample_value < 15)) begin
                                        if (profile_eta(sec_lvl) == 2)
                                            sample_value = sample_value - ((205 * sample_value) >> 10);
                                        sample_signed = profile_eta(sec_lvl) - sample_value;
                                        if (sample_signed < 0)
                                            sample_signed = sample_signed + MLDSA_Q;
                                        sample_pending_idx0 <= sample_coeff_index[7:0];
                                        sample_pending_value0 <= sample_signed[23:0];
                                        sample_pending_two <= 1'b0;
                                        sample_pending_last <= sample_coeff_index == MLDSA_N - 1;
                                        ext_mem_phase <= 3'd1;
                                        if (sample_coeff_index != MLDSA_N - 1)
                                            sample_coeff_index <= sample_coeff_index + 1'b1;
                                    end
                                end else begin
                                    sample_out_written <= '0;
                                    state_r <= WR_SAMPLE_SQUEEZE;
                                end
                            end

                            CI_SAMPLE_EXPANDMASK: begin
                                sample_value = profile_gamma1(sec_lvl) == (1 << 17) ? 18 : 20;
                                sample_signed = profile_gamma1(sec_lvl) - sample_bits(sample_coeff_index * sample_value, sample_value);
                                if (sample_signed < 0)
                                    sample_signed = sample_signed + MLDSA_Q;
                                sample_pending_idx0 <= sample_coeff_index[7:0];
                                sample_pending_value0 <= sample_signed[23:0];
                                sample_pending_two <= 1'b0;
                                sample_pending_last <= sample_coeff_index == MLDSA_N - 1;
                                ext_mem_phase <= 3'd1;
                                if (sample_coeff_index != MLDSA_N - 1)
                                    sample_coeff_index <= sample_coeff_index + 1'b1;
                            end

                            CI_SAMPLE_CHALLENGE: begin
                                if (!sample_challenge_loaded) begin
                                    for (int i = 0; i < 8; i++)
                                        sample_challenge_sign[8*i +: 8] <= sample_xof_stage[i];
                                    sample_challenge_loaded <= 1'b1;
                                    sample_byte_index <= 8;
                                end else if (sample_byte_index < 136) begin
                                    sample_value = sample_byte(sample_byte_index);
                                    sample_byte_index <= sample_byte_index + 1'b1;
                                    if (sample_value <= sample_challenge_i) begin
                                        sample_pending_idx0 <= sample_challenge_i[7:0];
                                        sample_pending_idx1 <= sample_value[7:0];
                                        sample_pending_value1 <= sample_challenge_sign[0] ? MLDSA_Q - 1 : 1;
                                        sample_pending_two <= 1'b1;
                                        sample_pending_last <= sample_challenge_i == MLDSA_N - 1;
                                        sample_challenge_sign <= sample_challenge_sign >> 1;
                                        ext_mem_phase <= 3'd1;
                                        if (sample_challenge_i != MLDSA_N - 1)
                                            sample_challenge_i <= sample_challenge_i + 1'b1;
                                    end
                                end else begin
                                    sample_out_written <= '0;
                                    state_r <= WR_SAMPLE_SQUEEZE;
                                end
                            end

                            default: begin
                                response_status <= CI_STATUS_ERR_OP;
                                state_r <= WR_RESPOND;
                            end
                        endcase
                    end
                end

                WR_ROUND_RUN: begin
                    unique case (ext_mem_phase)
                        3'd0: ext_mem_phase <= 3'd1;
                        3'd1: begin
                            ext_result0 <= power2round_low_word(ext_mem_rd0_data);
                            ext_result1 <= power2round_high_word(ext_mem_rd0_data);
                            ext_mem_phase <= 3'd2;
                        end
                        3'd2: ext_mem_phase <= 3'd3;
                        default: begin
                            ext_mem_phase <= '0;
                            if (ext_word_index == POLY_WORDS_PER_SLOT - 1) begin
                                response_status <= CI_STATUS_OK;
                                state_r <= WR_RESPOND;
                            end else begin
                                ext_word_index <= ext_word_index + 1'b1;
                            end
                        end
                    endcase
                end

                WR_DECOMP_START: begin
                    ext_mem_phase <= '0;
                    state_r <= WR_DECOMP_RUN;
                end

                WR_DECOMP_RUN: begin
                    unique case (ext_mem_phase)
                        3'd0: ext_mem_phase <= 3'd1;
                        3'd1: if (decomp_ready_i) begin
                            ext_input_count <= ext_input_count + 1'b1;
                            ext_mem_phase <= 3'd2;
                        end
                        3'd2: if (decomp_valid_o) begin
                            ext_result0 <= decomp_doa;
                            ext_result1 <= decomp_dob;
                            ext_mem_phase <= 3'd3;
                        end
                        3'd3: ext_mem_phase <= 3'd4;
                        default: begin
                            ext_mem_phase <= '0;
                            if (ext_output_count == POLY_WORDS_PER_SLOT - 1) begin
                                response_status <= CI_STATUS_OK;
                                state_r <= WR_RESPOND;
                            end else begin
                                ext_output_count <= ext_output_count + 1'b1;
                            end
                        end
                    endcase
                end

                WR_MKHINT_START: begin
                    ext_mem_phase <= '0;
                    state_r <= WR_MKHINT_RUN;
                end

                WR_MKHINT_RUN: begin
                    if (mkhint_reject) begin
                        response_status <= CI_STATUS_REJECT;
                        state_r <= WR_RESPOND;
                    end else begin
                        if (ext_mem_phase == 3'd0 &&
                            ext_input_count < active_vector_count * POLY_WORDS_PER_SLOT)
                            ext_mem_phase <= 3'd1;
                        else if (ext_mem_phase == 3'd1 && mkhint_valid_i && mkhint_ready_i) begin
                            ext_input_count <= ext_input_count + 1'b1;
                            ext_mem_phase <= '0;
                        end
                        if (mkhint_valid_o) begin
                            if (ext_output_count == ((active_ext_bytes + 7) >> 3) - 1) begin
                                response_status <= CI_STATUS_OK;
                                state_r <= WR_RESPOND;
                            end else begin
                                ext_output_count <= ext_output_count + 1'b1;
                            end
                        end
                    end
                end

                WR_USEHINT_START: begin
                    ext_mem_phase <= '0;
                    state_r <= WR_USEHINT_RUN;
                end

                WR_USEHINT_RUN: begin
                    if (usehint_malformed) begin
                        response_status <= CI_STATUS_REJECT;
                        state_r <= WR_RESPOND;
                    end else begin
                        if (usehint_valid_i && usehint_ready_i) begin
                            ext_input_count <= ext_input_count + 1'b1;
                            if (ext_input_count == ((active_ext_in_len + 7) >> 3) - 1)
                                ext_wait_count <= profile_omega(sec_lvl) + 4;
                        end
                        if (ext_input_count == ((active_ext_in_len + 7) >> 3) && ext_wait_count != 0)
                            ext_wait_count <= ext_wait_count - 1'b1;
                        if (ext_input_count == ((active_ext_in_len + 7) >> 3) &&
                            ext_wait_count == 0) begin
                            unique case (ext_mem_phase)
                                3'd0: ext_mem_phase <= 3'd1;
                                3'd1: if (usehint_poly_valid_i && usehint_poly_ready_i) begin
                                    ext_result0 <= usehint_poly_o;
                                    ext_mem_phase <= 3'd2;
                                end
                                default: begin
                                    ext_mem_phase <= '0;
                                    if (ext_output_count == active_vector_count * POLY_WORDS_PER_SLOT - 1) begin
                                        response_status <= CI_STATUS_OK;
                                        state_r <= WR_RESPOND;
                                    end else begin
                                        ext_word_index <= ext_word_index + 1'b1;
                                        ext_output_count <= ext_output_count + 1'b1;
                                    end
                                end
                            endcase
                        end
                    end
                end

                WR_CHECK_RUN: begin
                    if (ext_mem_phase == 3'd0) begin
                        ext_mem_phase <= 3'd1;
                    end else begin
                        ext_mem_phase <= '0;
                        ext_reject <= ext_reject || norm_reject;
                        if (ext_word_index == active_vector_count * POLY_WORDS_PER_SLOT - 1) begin
                            response_status <= (ext_reject || norm_reject) ? CI_STATUS_REJECT : CI_STATUS_OK;
                            state_r <= WR_RESPOND;
                        end else begin
                            ext_word_index <= ext_word_index + 1'b1;
                        end
                    end
                end

                WR_PACK_START: begin
                    ext_mem_phase <= '0;
                    state_r <= WR_PACK_RUN;
                end

                WR_PACK_RUN: begin
                    if (ext_mem_phase == 3'd0 && ext_input_count < POLY_WORDS_PER_SLOT)
                        ext_mem_phase <= 3'd1;
                    else if (ext_mem_phase == 3'd1 && encoder_valid_i && encoder_ready_i) begin
                        ext_input_count <= ext_input_count + 1'b1;
                        ext_mem_phase <= '0;
                    end
                    if (encoder_valid_o) begin
                        if (ext_output_count == (active_ext_bytes >> 3) - 1) begin
                            response_status <= CI_STATUS_OK;
                            state_r <= WR_RESPOND;
                        end else begin
                            ext_output_count <= ext_output_count + 1'b1;
                        end
                    end
                end

                WR_UNPACK_START: begin
                    ext_mem_phase <= '0;
                    state_r <= WR_UNPACK_RUN;
                end

                WR_UNPACK_RUN: begin
                    if (decoder_valid_i && decoder_ready_i)
                        ext_input_count <= ext_input_count + 1'b1;
                    if (decoder_valid_o) begin
                        if (ext_output_count == POLY_WORDS_PER_SLOT - 1) begin
                            response_status <= CI_STATUS_OK;
                            state_r <= WR_RESPOND;
                        end else begin
                            ext_output_count <= ext_output_count + 1'b1;
                        end
                    end
                end

                WR_RESPOND: state_r <= WR_IDLE;

                default: state_r <= WR_IDLE;
            endcase
        end
    end
endmodule
