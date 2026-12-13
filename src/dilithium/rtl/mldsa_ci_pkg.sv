//------------------------------------------------------------------------------
// Module      : mldsa_ci_pkg
// Description : ML-DSA custom-instruction encodings and status codes.
// Author      : Nguyen Van Hung
// Date        : 2026-12-13
//------------------------------------------------------------------------------

package mldsa_ci_pkg;
    localparam logic [6:0] CI_GROUP_POLY  = 7'b0000000;
    localparam logic [6:0] CI_GROUP_SHAKE = 7'b0000001;
    localparam logic [6:0] CI_GROUP_CFG   = 7'b0000010;

    localparam logic [2:0] CI_POLY_NTT    = 3'd0;
    localparam logic [2:0] CI_POLY_INTT   = 3'd1;
    localparam logic [2:0] CI_POLY_PWM    = 3'd2;
    localparam logic [2:0] CI_POLY_PWMACC = 3'd3;
    localparam logic [2:0] CI_POLY_ADD    = 3'd4;
    localparam logic [2:0] CI_POLY_SUB    = 3'd5;

    localparam logic [2:0] CI_SHAKE_INIT_ABSORB_128 = 3'd0;
    localparam logic [2:0] CI_SHAKE_INIT_ABSORB_256 = 3'd1;
    localparam logic [2:0] CI_SHAKE_FINALIZE        = 3'd2;
    localparam logic [2:0] CI_SHAKE_SQUEEZE         = 3'd3;
    localparam logic [2:0] CI_SHAKE_ABSORB          = 3'd4;

    localparam logic [2:0] CI_CFG_SETCFG = 3'd0;

    localparam logic [31:0] CI_STATUS_OK       = 32'd0;
    localparam logic [31:0] CI_STATUS_ERR_OP   = 32'd1;
    localparam logic [31:0] CI_STATUS_ERR_RSVD = 32'd2;
    localparam logic [31:0] CI_STATUS_ERR_ID   = 32'd3;
    localparam logic [31:0] CI_STATUS_ERR_BANK = 32'd4;
    localparam logic [31:0] CI_STATUS_ERR_ALIAS= 32'd5;
    localparam logic [31:0] CI_STATUS_ERR_DESC = 32'd6;

    localparam logic [1:0] CI_MMIO_NORMAL = 2'd0;
    localparam logic [1:0] CI_MMIO_NTT    = 2'd1;
    localparam logic [1:0] CI_MMIO_SHAKE  = 2'd2;

    function automatic logic ci_poly_op_valid(input logic [2:0] funct3);
        return funct3 <= CI_POLY_SUB;
    endfunction

    function automatic logic [2:0] ci_poly_engine_mode(input logic [2:0] funct3);
        unique case (funct3)
            CI_POLY_NTT:    return 3'd0;
            CI_POLY_INTT:   return 3'd1;
            CI_POLY_PWM:    return 3'd5;
            CI_POLY_PWMACC: return 3'd2;
            CI_POLY_ADD:    return 3'd3;
            CI_POLY_SUB:    return 3'd4;
            default:         return 3'd0;
        endcase
    endfunction

    function automatic logic ci_shake_op_valid(input logic [2:0] funct3);
        return funct3 <= CI_SHAKE_ABSORB;
    endfunction
endpackage
