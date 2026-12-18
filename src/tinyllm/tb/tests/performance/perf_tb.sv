module perf_tb (
    input logic clk, rst_n, cmd_fire, st_busy, kill,
    input logic [3:0] cmd_state,
    input logic mm_valid, mm_ready,
    input logic [4:0] mm_layer,
    input logic [3:0] mm_op,
    input logic layer_end, attn_end,
    input logic [2:0] array_event,
    input logic drn_valid, drn_ready,
    input logic rd_fire, wr_fire, rd_pending, w_full,
    input logic tok_out_valid, tok_out_ready,
    input logic perf_req,
    input logic [8:0] perf_index,
    output logic perf_valid,
    output logic [31:0] perf_data,
    output logic perf_overflow,
    input logic seed_counter
);
    import tinyllm_pkg::*;
    tinyllm_perf dut (.mm_op(op_t'(mm_op)), .*);

    // Put the byte counter close to its limit without simulating 67M beats.
    always @(negedge clk) begin
        if (seed_counter) force dut.total[8] = 32'hffffffdf;
        else release dut.total[8];
    end
endmodule
