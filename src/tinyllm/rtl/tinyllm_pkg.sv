package tinyllm_pkg;
    localparam int ARR_ROWS = 9;
    localparam int ARR_COLS = 64;
    localparam int ARR_GROUPS = 3;
    localparam int ARR_GROUP_ROWS = 3;
    localparam int L_MAX = 512;
    localparam int PREFETCH_BYTES = 192 * 1024;
    localparam int DMA_STAGE_WORDS = 64;
    localparam int A_TREE_LAT = 1;
    localparam int DRN_FIFO_DEPTH = 128;
    localparam int MEM_DW = 512;
    localparam int MEM_AW = 31;
    localparam int RD_OUTSTANDING = 8;
    localparam int WR_OUTSTANDING = 2;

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
        logic [4:0] layer;
        logic split;
        logic [ARR_ROWS-1:0] row_en;
        logic [8:0] first;
        logic [9:0] count;
        logic [10:0] k_len;
        logic [9:0] keys;
        logic [4:0] base;
        logic [8:0] span;
    } mm_desc_t;

    typedef struct packed {
        logic [4:0] layer;
        op_t op;
        logic split;
        logic [8:0] token;
        logic [7:0] index;
    } drain_tag_t;
    typedef struct packed {
        drain_tag_t tag;
        logic [8:0] mask;
        logic [5:0] col;
        logic [8:0][29:0] data;
    } drain_t;

    typedef struct packed {
        drain_tag_t tag;
        logic [8:0] mask;
        logic [5:0] col;
        logic [8:0][15:0] data;
    } pp_item_t;

    typedef enum logic [1:0] {NORM_ATTN, NORM_FFN, NORM_FINAL} norm_kind_t;
    typedef struct packed {
        norm_kind_t kind;
        logic [4:0] layer;
        logic [8:0] first;
        logic [9:0] count;
    } norm_desc_t;

    typedef struct packed {
        logic valid, replace, last;
        logic [8:0] mask;
        logic [8:0][8:0] token;
        logic [8:0][31:0] data;
    } square_t;

    function automatic logic [8:0] linear_token(input drain_tag_t tag, input int lane);
        return tag.token + 9'(tag.split ? lane % 3 : lane);
    endfunction

    function automatic logic [10:0] linear_channel(input drain_tag_t tag,
                                                   input logic [5:0] col, input int lane);
        return {5'(tag.split ? 3 * int'(tag.index) + lane / 3 : int'(tag.index)), col};
    endfunction

    function automatic logic linear_last(input drain_tag_t tag, input logic [5:0] col,
                                         input logic [9:0] count, input logic [7:0] tiles);
        return (&col) && (tag.split ? 3 * int'(tag.index) + 3 == int'(tiles) :
             int'(tag.index) + 1 == int'(tiles) && int'(tag.token) + 9 >= int'(count));
    endfunction

    typedef struct packed {
        logic ok;
        logic [4:0] layer;
        logic [8:0] token;
        logic [8:0][16:0] recip;
        logic [8:0][4:0] power;
    } pv_norm_t;

    typedef struct packed {
        logic [4:0] layers;
        logic [9:0] hidden;
        logic [10:0] ffn;
        logic [3:0] heads;
        logic [1:0] kv_heads;
        logic [6:0] dim;
        logic [15:0] vocab;
    } model_params_t;

    // Interfaces for the compute blocks attached to the transport and storage path.
    typedef struct packed {
        logic emb_ready, emb_done, arg_done;
        logic [15:0] best_id;
        logic [4:0] run_layer;
        op_t run_op;
        logic mm_valid, mm_ready;
        logic [4:0] mm_layer;
        op_t mm_op;
        logic layer_end, attn_end;
        logic [2:0] array_event;
        logic drn_valid, drn_ready;
        logic half_free;
        logic [4:0] half_free_layer;
        logic lm_free;
        logic w_take, w_repeat, w_last_use;
        logic [10:0] w_k_len;
        logic record_rd_valid, record_rd_slot;
        logic [9:0] record_rd_index;
        logic logits_valid, logits_slot;
        logic [5:0] logits_col;
        logic [2:0][7:0] logits_data;
        logic [4:0] coef_rd_layer;
        logic [8:0] coef_rd_en;
        logic [8:0][10:0] coef_rd_addr;
        logic lm_rd_valid;
        logic [9:0] lm_rd_addr;
        logic [4:0] silu_rd_layer;
        logic silu_rd_half;
        logic [1:0] silu_rd_en;
        logic [1:0][11:0] silu_rd_addr;
        logic omega_rd_valid;
        logic [4:0] omega_rd_addr;
        logic [1:0] tau_rd_en;
        logic [1:0][8:0] tau_rd_addr;
        logic correction_rd_valid;
        logic [13:0] correction_rd_addr;
        logic r192_rd_valid;
        logic [7:0] r192_rd_addr;
        logic gamma_rd_valid;
        logic [9:0] gamma_rd_addr;
        logic act_a_valid, act_b_valid;
        logic [2:0] act_a_region, act_b_region;
        logic [8:0] act_a_first, act_a_mask, act_b_mask;
        logic [10:0] act_a_k;
        logic [8:0][8:0] act_b_t;
        logic [8:0][10:0] act_b_k;
        logic write_valid;
        logic [2:0] write_region;
        logic [8:0] write_mask;
        logic [8:0][8:0] write_t;
        logic [8:0][10:0] write_k;
        logic [8:0][15:0] write_data;
        logic collect_valid;
        drain_tag_t collect_tag;
        logic [8:0] collect_mask;
        logic [5:0] collect_dim;
        logic [8:0][7:0] collect_data;
        logic kv_rd_valid;
        logic [14:0] kv_rd_addr;
    } compute_req_t;

    typedef struct packed {
        logic start_valid, kill, emb_valid, run_enable, model_ok, start_logits;
        logic [9:0] start_prev, start_count;
        model_params_t model;
        logic [1:0] half_ok;
        logic [1:0][4:0] half_layer;
        logic [5:0] lm_written;
        logic w_split;
        logic [2:0] w_present, w_g_valid;
        logic [2:0][511:0] w_g_data;
        logic [1:0] record_ready;
        logic record_q_valid;
        logic [7:0] record_q_data;
        logic [31:0] record_q_scale;
        logic logits_ready, log_free, log_free_slot;
        logic [8:0] coef_q_en;
        logic [8:0][31:0] coef_q_data;
        logic lm_q_valid;
        logic [2:0][31:0] lm_q_data;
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
        logic [8:0][15:0] act_q_data, old_data;
        logic collect_ready, kv_done, kv_q_valid;
        logic [2:0][511:0] kv_q_data;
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
