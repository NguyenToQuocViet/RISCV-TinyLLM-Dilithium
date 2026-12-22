module tinyllm_core #(
    parameter int MEM_DW = tinyllm_pkg::MEM_DW,
    parameter int MEM_AW = tinyllm_pkg::MEM_AW,
    parameter int RD_OUTSTANDING = tinyllm_pkg::RD_OUTSTANDING,
    parameter int WR_OUTSTANDING = tinyllm_pkg::WR_OUTSTANDING,
    parameter int DMA_STAGE_WORDS = tinyllm_pkg::DMA_STAGE_WORDS,
    parameter int A_TREE_LAT = tinyllm_pkg::A_TREE_LAT,
    parameter int DRN_FIFO_DEPTH = tinyllm_pkg::DRN_FIFO_DEPTH,
    localparam int MEM_LEN_W = $clog2(32768 / MEM_DW),
    localparam int COUNT_W = tinyllm_pkg::COUNT_W, ID_W = tinyllm_pkg::ID_W,
    localparam int LAYER_W = tinyllm_pkg::LAYER_W, PERF_W = tinyllm_pkg::PERF_W
) (
    input  logic cmd_valid,
    output logic cmd_ready,
    input  logic cmd_load_desc,
    input  logic [MEM_AW-1:0] cmd_model_addr,
    input  logic [COUNT_W-1:0] cmd_l_prev,
    input  logic [COUNT_W-1:0] cmd_t,
    input  logic cmd_logits_en,
    input  logic [MEM_AW-1:0] cmd_logits_addr,
    input  logic tok_in_valid,
    output logic tok_in_ready,
    input  logic [ID_W-1:0] tok_in_id,
    output logic tok_out_valid,
    input  logic tok_out_ready,
    output logic [ID_W-1:0] tok_out_id,
    output logic mem_rd_req_valid,
    input  logic mem_rd_req_ready,
    output logic [MEM_AW-1:0] mem_rd_req_addr,
    output logic [MEM_LEN_W-1:0] mem_rd_req_len,
    input  logic mem_rd_valid,
    output logic mem_rd_ready,
    input  logic [MEM_DW-1:0] mem_rd_data,
    input  logic mem_rd_last,
    input  logic [1:0] mem_rd_err,
    output logic mem_wr_req_valid,
    input  logic mem_wr_req_ready,
    output logic [MEM_AW-1:0] mem_wr_req_addr,
    output logic [MEM_LEN_W-1:0] mem_wr_req_len,
    output logic mem_wr_valid,
    input  logic mem_wr_ready,
    output logic [MEM_DW-1:0] mem_wr_data,
    output logic mem_wr_last,
    input  logic mem_wr_resp_valid,
    output logic mem_wr_resp_ready,
    input  logic [1:0] mem_wr_resp_err,
    output logic st_busy,
    output logic st_done,
    output logic st_err,
    output logic [2:0] st_err_code,
    output logic [LAYER_W-1:0] st_err_layer,
    output logic [3:0] st_err_op,
    output logic [MEM_AW-1:0] st_err_addr,
    output logic [COUNT_W-1:0] st_cache_len,
    input  logic err_clr,
    input  logic perf_req,
    input  logic [PERF_W-1:0] perf_index,
    output logic perf_valid,
    output logic [31:0] perf_data,
    output logic perf_overflow,
    input  logic clk,
    input  logic rst_n
);
    import tinyllm_pkg::*;

    // Limits that the package sizes alone cannot move. Past them the core would still
    // build, but compute wrong results or wait forever. The descriptor reader checks the
    // number of layers.
    if (MAX_HEADS != ARR_ROWS || MAX_KV_HEADS != ARR_GROUPS || HEAD_DIM != 64) begin : g_limit_heads
        $error("the array, the banks and attention are laid out for 9 heads, 3 KV heads and 64 dimensions per head");
    end
    if (MAX_HIDDEN != MAX_HEADS*HEAD_DIM) begin : g_limit_hidden
        $error("the O pass and the context region need MAX_HIDDEN = MAX_HEADS * HEAD_DIM");
    end
    if (MAX_FFN < MAX_HIDDEN || MAX_FFN % (ARR_GROUPS*ARR_COLS) != 0) begin : g_limit_ffn
        $error("MAX_FFN must be a multiple of 192 and at least MAX_HIDDEN");
    end
    if (MAX_VOCAB % (ARR_GROUPS*PAGE_WORDS) != 0) begin : g_limit_vocab
        $error("MAX_VOCAB must be a multiple of 3072, which fills whole LM rounds and coefficient pages");
    end
    if (MAX_HIDDEN >= 2048 || MAX_FFN >= 2048) begin : g_limit_drain
        $error("the S30 drain holds fewer than 2048 products (DR-02-22)");
    end
    if (MAX_HIDDEN >= 1024) begin : g_limit_squares
        $error("the U40 sum of squares holds fewer than 1024 channels");
    end
    if (L_MAX > 512) begin : g_limit_tokens
        $error("the RoPE correction table and DDR format 1 hold 512 positions");
    end
    if (64*MAX_FFN > PREFETCH_BYTES) begin : g_limit_weights
        $error("the W buffer must hold a whole tile of MAX_FFN words");
    end

    compute_req_t compute_req;
    compute_rsp_t compute_rsp;
    logic [LAYER_W-1:0] run_layer, copy_layer;
    op_t run_op;
    mm_desc_t mm;
    norm_desc_t norm;
    logic mm_valid, mm_ready, norm_valid, norm_ready, copy_valid, copy_ready;
    logic norm_done, q_done, kv_done, ctx_done, product_done, res_write_done, sum_done;
    logic layer_end, attn_end;

    tinyllm_scheduler scheduler (
        .clk, .rst_n, .start(compute_rsp.start_valid), .kill(compute_rsp.kill),
        .emb_done(compute_req.emb_done), .previous(compute_rsp.start_prev),
        .count(compute_rsp.start_count), .model(compute_rsp.model), .run_layer, .run_op,
        .norm_valid, .norm_ready, .norm_done, .norm, .copy_valid, .copy_ready, .copy_layer,
        .mm_valid, .mm_ready, .mm, .q_done, .kv_done, .ctx_done, .product_done,
        .res_write_done, .sum_done, .attn_end, .layer_end
    );

    tinyllm_execution #(.A_TREE_LAT(A_TREE_LAT), .DRN_FIFO_DEPTH(DRN_FIFO_DEPTH)) execution (
        .clk, .rst_n, .mem(compute_rsp), .req(compute_req), .run_layer, .run_op,
        .layer_end, .attn_end, .mm_valid, .mm_ready, .mm,
        .norm_valid, .norm_ready, .norm, .copy_valid, .copy_ready, .copy_layer,
        .norm_done, .q_done, .kv_done, .ctx_done, .product_done, .res_write_done, .sum_done
    );

    tinyllm_transport #(
        .MEM_DW(MEM_DW),
        .MEM_AW(MEM_AW),
        .RD_OUTSTANDING(RD_OUTSTANDING),
        .WR_OUTSTANDING(WR_OUTSTANDING),
        .DMA_STAGE_WORDS(DMA_STAGE_WORDS)
    ) transport (
        .cmd_valid, .cmd_ready, .cmd_load_desc, .cmd_model_addr, .cmd_l_prev, .cmd_t, .cmd_logits_en,
        .cmd_logits_addr, .tok_in_valid, .tok_in_ready, .tok_in_id, .tok_out_valid, .tok_out_ready,
        .tok_out_id, .mem_rd_req_valid, .mem_rd_req_ready, .mem_rd_req_addr, .mem_rd_req_len, .mem_rd_valid,
        .mem_rd_ready, .mem_rd_data, .mem_rd_last, .mem_rd_err, .mem_wr_req_valid, .mem_wr_req_ready,
        .mem_wr_req_addr, .mem_wr_req_len, .mem_wr_valid, .mem_wr_ready, .mem_wr_data, .mem_wr_last,
        .mem_wr_resp_valid, .mem_wr_resp_ready, .mem_wr_resp_err, .st_busy, .st_done, .st_err, .st_err_code,
        .st_err_layer, .st_err_op, .st_err_addr, .st_cache_len, .err_clr, .perf_req, .perf_index,
        .perf_valid, .perf_data, .perf_overflow, .clk, .rst_n, .compute_req, .compute_rsp
    );
endmodule
