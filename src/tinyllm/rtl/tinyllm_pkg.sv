package tinyllm_pkg;
    // Largest model held by this build. Runtime sizes come from model_params_t.
    localparam int MAX_LAYERS = 30;
    localparam int MAX_HIDDEN = 576;
    localparam int MAX_FFN = 1536;
    localparam int MAX_HEADS = 9;
    localparam int MAX_KV_HEADS = 3;
    localparam int HEAD_DIM = 64;
    localparam int MAX_VOCAB = 49152;
    localparam int L_MAX = 512;

    localparam int ARR_GROUPS = 3;
    localparam int ARR_GROUP_ROWS = 3;
    localparam int ARR_ROWS = ARR_GROUPS * ARR_GROUP_ROWS;
    localparam int ARR_COLS = HEAD_DIM;
    localparam int PREFETCH_BYTES = 192 * 1024;
    localparam int DMA_STAGE_WORDS = 64;
    localparam int A_TREE_LAT = 1;
    // Read latencies of the on-chip memories, from the request to the returned data.
    // The activation memory adds five request and three return stages to its RAM.
    localparam int URAM_LAT = 4;
    localparam int A_LAT = URAM_LAT + 8, B_LAT = A_LAT;
    localparam int W_LAT = A_LAT, KV_LAT = A_LAT;
    localparam int COEF_RD_LAT = 2;
    // From a drain handshake to the lane inputs, and through the lanes.
    localparam int COEF_LAT = COEF_RD_LAT + 6;
    localparam int PP_LANE_LAT = 11;
    localparam int DRN_FIFO_DEPTH = 128;
    localparam int MEM_DW = 512;
    localparam int MEM_AW = 31;
    localparam int RD_OUTSTANDING = 8;
    localparam int WR_OUTSTANDING = 2;

    // Widths derived from the capacities above. The all-ones layer value means "no layer".
    localparam int LAYER_W = $clog2(MAX_LAYERS + 2);
    localparam int TOKEN_W = $clog2(L_MAX);
    localparam int COUNT_W = $clog2(L_MAX + 1);
    localparam int HIDDEN_W = $clog2(MAX_HIDDEN);
    localparam int CHAN_W = $clog2(MAX_FFN);
    localparam int KLEN_W = $clog2((MAX_FFN > L_MAX ? MAX_FFN : L_MAX) + 1);
    localparam int ID_W = $clog2(MAX_VOCAB);
    localparam int ROW_W = $clog2(ARR_ROWS);
    localparam int COL_W = $clog2(ARR_COLS);
    localparam int HEAD_ROUNDS = MAX_VOCAB / (ARR_GROUPS * ARR_COLS);
    localparam int FFN_TILES = MAX_FFN / ARR_COLS;
    localparam int MAX_TILES = HEAD_ROUNDS > FFN_TILES ? HEAD_ROUNDS : FFN_TILES;
    localparam int TILE_W = $clog2(MAX_TILES);
    localparam int SPAN_W = $clog2(MAX_TILES + 1);
    localparam int PAIR_W = $clog2(FFN_TILES + 1);
    localparam int KV_ADDR_W = LAYER_W + 1 + TOKEN_W;
    localparam int PERF_W = $clog2(32 + 16*MAX_LAYERS);

    // Activation memory, in 64-bit words of one bank. Two linear regions come first. The
    // FFN product then shares its space with Q (one byte per code) and the context.
    localparam int ACT_BLOCKS = (L_MAX + ARR_ROWS - 1) / ARR_ROWS;
    localparam int ACT_WORDS = ACT_BLOCKS * (MAX_HIDDEN/2 +
        (MAX_FFN/4 > 3*MAX_HIDDEN/8 ? MAX_FFN/4 : 3*MAX_HIDDEN/8));
    localparam int ACT_BANKS = (ACT_WORDS + 4095) / 4096;
    localparam int ACT_ADDR_W = 12 + $clog2(ACT_BANKS);

    // DDR image layout of format version 1, sized for the capacities above.
    // Words are 32 bits. Every item starts on a page and fills whole pages.
    function automatic int align(input int size, unit);
        return (size + unit - 1) / unit * unit;
    endfunction
    localparam int PAGE_BYTES = 4096;
    localparam int PAGE_WORDS = PAGE_BYTES / 4;
    localparam int EMB_BYTES = align(MAX_HIDDEN + 4, 64);
    localparam int RECORD_WORD_W = $clog2(MAX_HIDDEN/64 + 1);
    localparam int COEF_WORDS = align(6*MAX_HIDDEN + 2*MAX_KV_HEADS*HEAD_DIM + 3*MAX_FFN + 64
        + align(2*MAX_HEADS + MAX_KV_HEADS, 64) + align(32*MAX_HEADS, 64), PAGE_WORDS);
    // First 64-word segment of each table in a layer coefficient record.
    localparam int HIDDEN_TILES = MAX_HIDDEN / ARR_COLS;
    localparam int SEG_Q = 0;
    localparam int SEG_K = SEG_Q + MAX_HEADS*HEAD_DIM / ARR_COLS;
    localparam int SEG_V = SEG_K + MAX_KV_HEADS*HEAD_DIM / ARR_COLS;
    localparam int SEG_O = SEG_V + MAX_KV_HEADS*HEAD_DIM / ARR_COLS;
    localparam int SEG_GATE = SEG_O + HIDDEN_TILES;
    localparam int SEG_UP = SEG_GATE + FFN_TILES;
    localparam int SEG_DOWN = SEG_UP + FFN_TILES;
    localparam int SEG_PV = SEG_DOWN + HIDDEN_TILES;
    localparam int SEG_HEAD_SCALE = SEG_PV + MAX_HEADS*HEAD_DIM / ARR_COLS;
    localparam int SEG_EXP = SEG_HEAD_SCALE + align(2*MAX_HEADS + MAX_KV_HEADS, 64) / 64;
    localparam int SEG_GAMMA_ATTN = SEG_EXP + align(32*MAX_HEADS, 64) / 64;
    localparam int SEG_GAMMA_FFN = SEG_GAMMA_ATTN + HIDDEN_TILES;
    localparam int SEG_SCALAR = SEG_GAMMA_FFN + HIDDEN_TILES;
    localparam int SEG_PRODUCT = SEG_SCALAR + 1;
    localparam int SEG_COUNT = SEG_PRODUCT + FFN_TILES;
    localparam int SEG_W = $clog2(SEG_COUNT);
    // Rows of 64 words in one coefficient bank, including the padding of the record,
    // and the address of a word: layer half, row, column.
    localparam int COEF_ROW_W = $clog2((COEF_WORDS/ARR_COLS + ARR_ROWS - 1) / ARR_ROWS);
    localparam int COEF_ADDR_W = 1 + COEF_ROW_W + COL_W;
    // Words the postprocessor copies per layer: head scales, residual scales, exp tables.
    localparam int HEAD_SCALES = 2*MAX_HEADS + MAX_KV_HEADS;
    localparam int LAYER_SCALES = HEAD_SCALES + 4;
    localparam int EXP_WORDS = 32*MAX_HEADS;
    localparam int COPY_W = $clog2(EXP_WORDS);
    localparam int SILU_WORDS = 2048;
    // The tau table has 257 nodes, whatever the model. The correction table has one
    // entry per position and rotated pair, and the format holds 512 positions.
    localparam int TAU_ADDR_W = $clog2(257);
    localparam int CORRECTION_ADDR_W = TOKEN_W + COL_W - 1;
    localparam int GLOBAL_GAMMA = 1664;
    localparam int GLOBAL_SCALARS = GLOBAL_GAMMA + align(MAX_HIDDEN, 64);
    localparam int GLOBAL_WORDS = align(GLOBAL_SCALARS + 2, PAGE_WORDS);
    localparam int COEF_PAGES = (COEF_WORDS + SILU_WORDS) / PAGE_WORDS;
    localparam int LM_COEF_PAGES = MAX_VOCAB / PAGE_WORDS;
    localparam int LM_PAGE_W = $clog2(LM_COEF_PAGES + 1);
    localparam int HEAD_PAGES = MAX_VOCAB / 64 * (MAX_HIDDEN / 64);
    // Byte offset inside the largest DMA target.
    localparam int DMA_OFFSET_W = $clog2(4*MAX_VOCAB > PREFETCH_BYTES ? 4*MAX_VOCAB : PREFETCH_BYTES);

    typedef logic signed [7:0] s8_t;
    typedef logic signed [11:0] s12_t;
    typedef logic signed [15:0] s16_t;
    typedef logic signed [29:0] s30_t;
    typedef logic signed [31:0] s32_t;
    typedef logic signed [47:0] s48_t;
    typedef logic [7:0] u8_t;
    typedef logic [15:0] scale_mul_t;
    typedef logic signed [24:0] nonlinear_mul_t;
    typedef logic signed [6:0] ddr_shift_t;

    typedef enum logic [3:0] {
        OP_CMD = 0, OP_DESC = 1, OP_GLOBAL = 2, OP_EMB = 3,
        OP_NORM_ATTN = 4, OP_Q = 5, OP_K = 6, OP_V = 7,
        OP_QK = 8, OP_PV = 9, OP_O = 10, OP_NORM_FFN = 11,
        OP_GATE = 12, OP_UP = 13, OP_DOWN = 14, OP_HEAD = 15
    } op_t;

    typedef enum logic [2:0] {
        ERR_NONE = 0, ERR_CMD = 1, ERR_ADDR = 2, ERR_DESC = 3,
        ERR_TOKEN = 4, ERR_READ = 5, ERR_WRITE = 6
    } error_t;

    typedef enum logic [1:0] {
        MEM_OK = 0, MEM_RESERVED = 1, MEM_SLAVE_ERR = 2, MEM_DECODE_ERR = 3
    } mem_resp_t;

    typedef struct packed {
        op_t op;
        logic [LAYER_W-1:0] layer;
        logic split;
        logic [ARR_ROWS-1:0] row_en;
        logic [TOKEN_W-1:0] first;
        logic [COUNT_W-1:0] count;
        logic [KLEN_W-1:0] k_len;
        logic [COUNT_W-1:0] keys;
        logic [PAIR_W-1:0] base;
        logic [SPAN_W-1:0] span;
    } mm_desc_t;

    typedef struct packed {
        logic [LAYER_W-1:0] layer;
        op_t op;
        logic split;
        logic [TOKEN_W-1:0] token;
        logic [TILE_W-1:0] index;
    } drain_tag_t;
    typedef struct packed {
        drain_tag_t tag;
        logic [ARR_ROWS-1:0] mask;
        logic [COL_W-1:0] col;
        logic [ARR_ROWS-1:0][29:0] data;
    } drain_t;

    typedef struct packed {
        drain_tag_t tag;
        logic [ARR_ROWS-1:0] mask;
        logic [COL_W-1:0] col;
        logic [ARR_ROWS-1:0][15:0] data;
    } pp_item_t;

    typedef enum logic [1:0] {NORM_ATTN, NORM_FFN, NORM_FINAL} norm_kind_t;
    typedef struct packed {
        norm_kind_t kind;
        logic [LAYER_W-1:0] layer;
        logic [TOKEN_W-1:0] first;
        logic [COUNT_W-1:0] count;
    } norm_desc_t;

    // Three residual codes of one step, one per token slot of a row of totals.
    localparam int SUM_BANKS = ARR_GROUP_ROWS;
    localparam int SUM_ROW_W = $clog2((L_MAX + SUM_BANKS - 1) / SUM_BANKS);
    typedef struct packed {
        // keep: add to the sums of the previous step instead of the stored row.
        logic valid, replace, keep, write, last;
        logic [SUM_ROW_W-1:0] row;
        logic [SUM_BANKS-1:0][15:0] codes;
    } square_t;
    // One finished total, written by the embedding.
    typedef struct packed {
        logic valid, last;
        logic [SUM_BANKS-1:0] bank;
        logic [SUM_ROW_W-1:0] row;
        logic [31:0] sum;
    } total_t;

    function automatic logic [TOKEN_W-1:0] linear_token(input drain_tag_t tag, input int lane);
        return tag.token + TOKEN_W'(tag.split ? lane % ARR_GROUP_ROWS : lane);
    endfunction

    function automatic logic [CHAN_W-1:0] linear_channel(input drain_tag_t tag,
                                                         input logic [COL_W-1:0] col, input int lane);
        return {(CHAN_W-COL_W)'(tag.split ? ARR_GROUPS * int'(tag.index) + lane / ARR_GROUP_ROWS
                                             : int'(tag.index)), col};
    endfunction

    function automatic logic linear_last(input drain_tag_t tag, input logic [COL_W-1:0] col,
                                         input logic [COUNT_W-1:0] count,
                                         input logic [TILE_W-1:0] tiles);
        return (&col) && (tag.split ? ARR_GROUPS * int'(tag.index) + ARR_GROUPS == int'(tiles) :
             int'(tag.index) + 1 == int'(tiles) && int'(tag.token) + ARR_ROWS >= int'(count));
    endfunction

    typedef struct packed {
        logic ok;
        logic [LAYER_W-1:0] layer;
        logic [TOKEN_W-1:0] token;
        logic [ARR_ROWS-1:0][16:0] recip;
        logic [ARR_ROWS-1:0][4:0] power;
    } pv_norm_t;

    typedef struct packed {
        logic [LAYER_W-1:0] layers;
        logic [$clog2(MAX_HIDDEN+1)-1:0] hidden;
        logic [$clog2(MAX_FFN+1)-1:0] ffn;
        logic [$clog2(MAX_HEADS+1)-1:0] heads;
        logic [$clog2(MAX_KV_HEADS+1)-1:0] kv_heads;
        logic [$clog2(HEAD_DIM+1)-1:0] dim;
        logic [$clog2(MAX_VOCAB+1)-1:0] vocab;
    } model_params_t;

    // Interfaces for the compute blocks attached to the transport and storage path.
    typedef struct packed {
        logic emb_ready, emb_done, arg_done;
        logic [ID_W-1:0] best_id;
        logic [LAYER_W-1:0] run_layer;
        op_t run_op;
        logic mm_valid, mm_ready;
        logic [LAYER_W-1:0] mm_layer;
        op_t mm_op;
        logic layer_end, attn_end;
        logic [2:0] array_event;
        logic drn_valid, drn_ready;
        logic half_free;
        logic [LAYER_W-1:0] half_free_layer;
        logic lm_free;
        logic w_take, w_repeat, w_last_use;
        logic [KLEN_W-1:0] w_k_len;
        logic record_rd_valid, record_rd_slot;
        logic [HIDDEN_W-1:0] record_rd_index;
        logic logits_valid, logits_slot;
        logic [COL_W-1:0] logits_col;
        logic [ARR_GROUPS-1:0][7:0] logits_data;
        logic [LAYER_W-1:0] coef_rd_layer;
        logic [ARR_ROWS-1:0] coef_rd_en;
        logic [ARR_ROWS-1:0][COEF_ADDR_W-1:0] coef_rd_addr;
        logic lm_rd_valid;
        logic [9:0] lm_rd_addr;
        logic [LAYER_W-1:0] silu_rd_layer;
        logic silu_rd_half;
        logic [1:0] silu_rd_en;
        logic [1:0][11:0] silu_rd_addr;
        logic omega_rd_valid;
        logic [4:0] omega_rd_addr;
        logic [1:0] tau_rd_en;
        logic [1:0][TAU_ADDR_W-1:0] tau_rd_addr;
        logic correction_rd_valid;
        logic [CORRECTION_ADDR_W-1:0] correction_rd_addr;
        logic r192_rd_valid;
        logic [7:0] r192_rd_addr;
        logic gamma_rd_valid;
        logic [HIDDEN_W-1:0] gamma_rd_addr;
        logic act_a_valid, act_b_valid;
        logic [2:0] act_a_region, act_b_region;
        logic [TOKEN_W-1:0] act_a_first;
        logic [ARR_ROWS-1:0] act_a_mask, act_b_mask;
        logic [CHAN_W-1:0] act_a_k;
        logic [ARR_ROWS-1:0][TOKEN_W-1:0] act_b_t;
        logic [ARR_ROWS-1:0][CHAN_W-1:0] act_b_k;
        logic write_valid;
        logic [2:0] write_region;
        logic [ARR_ROWS-1:0] write_mask;
        logic [ARR_ROWS-1:0][TOKEN_W-1:0] write_t;
        logic [ARR_ROWS-1:0][CHAN_W-1:0] write_k;
        logic [ARR_ROWS-1:0][15:0] write_data;
        logic collect_valid;
        drain_tag_t collect_tag;
        logic [ARR_ROWS-1:0] collect_mask;
        logic [COL_W-1:0] collect_dim;
        logic [ARR_ROWS-1:0][7:0] collect_data;
        logic kv_rd_valid;
        logic [KV_ADDR_W-1:0] kv_rd_addr;
    } compute_req_t;

    typedef struct packed {
        logic start_valid, kill, clear, emb_valid, run_enable, model_ok, start_logits;
        logic [COUNT_W-1:0] start_prev, start_count;
        model_params_t model;
        logic [1:0] half_ok;
        logic [1:0][LAYER_W-1:0] half_layer;
        logic [LM_PAGE_W-1:0] lm_written;
        logic w_split;
        logic [ARR_GROUPS-1:0] w_present, w_g_valid;
        logic [ARR_GROUPS-1:0][8*ARR_COLS-1:0] w_g_data;
        logic [1:0] record_ready;
        logic record_q_valid;
        logic [7:0] record_q_data;
        logic [31:0] record_q_scale;
        logic logits_ready, log_free, log_free_slot;
        logic [ARR_ROWS-1:0] coef_q_en;
        logic [ARR_ROWS-1:0][31:0] coef_q_data;
        logic lm_q_valid;
        logic [ARR_GROUPS-1:0][31:0] lm_q_data;
        logic [1:0] silu_q_en;
        logic [1:0][11:0] silu_q_data;
        logic omega_q_valid;
        logic [25:0] omega_q_data;
        logic [1:0] tau_q_en;
        logic [1:0][16:0] tau_q_data;
        logic correction_q_valid;
        logic [1:0] correction_q_data;
        logic r192_q_valid;
        logic [1:0][13:0] r192_q_data;
        logic gamma_q_valid;
        logic [31:0] gamma_q_data, final_scale;
        logic [23:0] epsilon;
        logic act_a_ready, act_q_valid, old_valid, write_ready;
        logic [ARR_ROWS-1:0][15:0] act_q_data, old_data;
        logic collect_ready, kv_done, kv_q_valid;
        logic [ARR_GROUPS-1:0][8*ARR_COLS-1:0] kv_q_data;
    } compute_rsp_t;

    // DR-02-31: clamp in the signed domain before narrowing a shift or its offset.
    function automatic logic signed [7:0] bounded_shift(
        input logic signed [7:0] value, low, high
    );
        if (value < low) return low;
        if (value > high) return high;
        return value;
    endfunction
endpackage
