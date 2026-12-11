//------------------------------------------------------------------------------
// Module      : keccak_pkg
// Description : Defines Keccak parameters, types and helper functions.
// Author      : Nguyen Van Hung
// Date        : 2026-09-11
//------------------------------------------------------------------------------

package keccak_pkg;
    localparam int KECCAK_STATE       = 1600;
    localparam int KECCAK256_CAPACITY = 1088;
    localparam int KECCAK512_CAPACITY = 576;
    localparam int SHAKE128_CAPACITY  = 1344;
    localparam int SHAKE256_CAPACITY  = 1088;
    localparam int W                  = 64;
    localparam int LOG2_W             = 6;
    localparam int LOG2ROUNDNR_FINAL256 = 6;
    localparam int KECCAK256_WORDS    = KECCAK256_CAPACITY / W;
    localparam int KECCAK512_WORDS    = KECCAK512_CAPACITY / W;
    localparam int ROUNDNR256         = 24;
    localparam int ROUNDNR_FINAL      = 1;
    localparam int CTR_SHORT          = 16;
    localparam int CTR_FULL           = 64;
    localparam int CTR_SIZE           = CTR_FULL;

    // CI-facing SHAKE operations.  These values match funct3 in the SHAKE
    // instruction group; the wrapper translates funct7 before driving the
    // Keccak leaf engine.
    localparam logic [2:0] KECCAK_OP_INIT_ABSORB_128 = 3'd0;
    localparam logic [2:0] KECCAK_OP_INIT_ABSORB_256 = 3'd1;
    localparam logic [2:0] KECCAK_OP_FINALIZE        = 3'd2;
    localparam logic [2:0] KECCAK_OP_SQUEEZE         = 3'd3;
    localparam logic [2:0] KECCAK_OP_ABSORB          = 3'd4;

    // The mode encoding retains the legacy SHAKE values so existing Keccak
    // primitives and any future wrapper can share the same representation.
    localparam logic [1:0] KECCAK_MODE_SHAKE128 = 2'b10;
    localparam logic [1:0] KECCAK_MODE_SHAKE256 = 2'b11;

    // A context is owned by the wrapper.  The leaf engine receives a context
    // on command start and returns its replacement on done.
    localparam logic [1:0] KECCAK_PHASE_EMPTY   = 2'd0;
    localparam logic [1:0] KECCAK_PHASE_ABSORB  = 2'd1;
    localparam logic [1:0] KECCAK_PHASE_SQUEEZE = 2'd2;

    typedef logic [W-1:0] plane_t [0:4];
    typedef plane_t state_t [0:4];
    typedef logic [KECCAK_STATE/5-1:0] state_table_t [0:4];

    function automatic int get_keccak_capacity(input int hs);
        if (hs == 256)
            return KECCAK256_CAPACITY;
        if (hs == 512)
            return KECCAK512_CAPACITY;
        return SHAKE128_CAPACITY;
    endfunction

    function automatic logic keccak_mode_valid(input logic [1:0] mode);
        return mode == KECCAK_MODE_SHAKE128 || mode == KECCAK_MODE_SHAKE256;
    endfunction

    function automatic logic keccak_op_valid(input logic [2:0] op);
        return op == KECCAK_OP_INIT_ABSORB_128 ||
               op == KECCAK_OP_INIT_ABSORB_256 ||
               op == KECCAK_OP_FINALIZE ||
               op == KECCAK_OP_SQUEEZE ||
               op == KECCAK_OP_ABSORB;
    endfunction

    function automatic int unsigned keccak_rate_bytes(input logic [1:0] mode);
        case (mode)
            KECCAK_MODE_SHAKE128: return SHAKE128_CAPACITY / 8;
            KECCAK_MODE_SHAKE256: return SHAKE256_CAPACITY / 8;
            default:               return 0;
        endcase
    endfunction

    function automatic state_table_t str2table(input logic [KECCAK_STATE-1:0] str);
        state_table_t result;
        for (int i = 0; i < 5; i++)
            result[i] = str[KECCAK_STATE*(5-i)/5-1 -: KECCAK_STATE/5];
        return result;
    endfunction

    function automatic int divceil(input int a, input int b);
        return (a + b - 1) / b;
    endfunction
endpackage
