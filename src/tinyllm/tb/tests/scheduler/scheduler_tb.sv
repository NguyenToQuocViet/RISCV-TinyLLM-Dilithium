module scheduler_tb (
    input logic clk, rst_n, start, kill, emb_done,
    input logic [9:0] previous, count,
    output logic [4:0] run_layer,
    output tinyllm_pkg::op_t run_op,
    output logic norm_valid,
    input logic norm_ready, norm_done,
    output tinyllm_pkg::norm_desc_t norm,
    output logic copy_valid,
    input logic copy_ready,
    output logic [4:0] copy_layer,
    output logic mm_valid,
    input logic mm_ready,
    output tinyllm_pkg::mm_desc_t mm,
    input logic q_done, kv_done, ctx_done, product_done, res_write_done, sum_done,
    output logic attn_end, layer_end,
    input logic bad_reopen
);
    import tinyllm_pkg::*;
    localparam model_params_t MODEL = '{5'd30, 10'd576, 11'd1536, 4'd9, 2'd3, 7'd64, 16'd49152};
    tinyllm_scheduler dut (.model(MODEL), .*);
    // The fake target can duplicate or misplace completions, but cannot
    // intentionally reopen an internal group. Exercise that check directly.
    tinyllm_scheduler_windows reopen_probe (
        .clk, .rst_n, .start, .kill, .opening({3'b0,bad_reopen}), .outstanding(4'b0001),
        .confirmations('0), .seen('0), .q_done(1'b0), .kv_done(1'b0), .ctx_done(1'b0),
        .product_done(1'b0), .res_write_done(1'b0), .sum_done(1'b0), .norm_fire(1'b0), .norm_done(1'b0),
        .norm_valid(1'b0), .norm_ready(1'b0), .norm('0),
        .mm_valid(1'b0), .mm_ready(1'b0), .mm('0),
        .copy_valid(1'b0), .copy_ready(1'b0), .copy_layer('0)
    );
endmodule
