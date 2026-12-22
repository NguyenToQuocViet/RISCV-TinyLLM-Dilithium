// The checker covers edge admission, including a completion at the opening
// handshake. Cancelled work is outside the set of live windows.
module tinyllm_scheduler_windows (
    input logic clk, rst_n, start, kill,
    input logic [3:0] opening, outstanding,
    input logic [3:0][1:0] confirmations, seen,
    input logic q_done, kv_done, ctx_done, product_done, res_write_done, sum_done,
    input logic norm_fire, norm_done, norm_valid, norm_ready,
    input tinyllm_pkg::norm_desc_t norm,
    input logic mm_valid, mm_ready, copy_valid, copy_ready,
    input tinyllm_pkg::mm_desc_t mm,
    input logic [4:0] copy_layer
);
    // The scheduler registers each completion, so check the arriving pulse as well.
    logic norm_active;
    logic [3:0][1:0] arrivals;
    assign arrivals = {{sum_done,res_write_done}, {1'b0,product_done},
                       {1'b0,ctx_done}, {kv_done,q_done}};
    always_ff @(posedge clk) begin
        if (!rst_n || start || kill) norm_active <= 0;
        else if (norm_done) norm_active <= 0;
        else if (norm_fire) norm_active <= 1;
    end

    assert property (@(posedge clk) disable iff (!rst_n || start || kill)
        norm_done |-> norm_fire || norm_active) else $fatal(1, "norm completion outside window");

    for (genvar g = 0; g < 4; ++g) begin : g_window
        assert property (@(posedge clk) disable iff (!rst_n || start || kill)
            opening[g] |-> !outstanding[g]) else $fatal(1, "reopened completion window");
        assert property (@(posedge clk) disable iff (!rst_n || start || kill)
            (|confirmations[g]) |-> opening[g] || outstanding[g])
            else $fatal(1, "completion outside window");
        assert property (@(posedge clk) disable iff (!rst_n || start || kill)
            (|arrivals[g]) |-> opening[g] || outstanding[g])
            else $fatal(1, "completion outside window");
        assert property (@(posedge clk) disable iff (!rst_n || start || kill)
            (confirmations[g] & seen[g]) == 0) else $fatal(1, "duplicate completion");
    end

    assert property (@(posedge clk) disable iff (!rst_n || start || kill)
        mm_valid && !mm_ready |=> mm_valid && $stable(mm)) else $fatal(1, "stalled mm changed");
    assert property (@(posedge clk) disable iff (!rst_n || start || kill)
        norm_valid && !norm_ready |=> norm_valid && $stable(norm)) else $fatal(1, "stalled norm changed");
    assert property (@(posedge clk) disable iff (!rst_n || start || kill)
        copy_valid && !copy_ready |=> copy_valid && $stable(copy_layer)) else $fatal(1, "stalled copy changed");
endmodule

bind tinyllm_scheduler tinyllm_scheduler_windows check_windows (.*);
