module matmul_tb #(
    parameter int A_LAT = 1, W_LAT = 1, KV_LAT = 1,
    parameter int A_TREE_LAT = 1, DRN_FIFO_DEPTH = 128
) (
    input logic clk, rst_n, kill,
    input logic mm_valid,
    input tinyllm_pkg::mm_desc_t mm,
    output logic mm_ready,
    input logic block_a, block_w, exp_valid, drn_ready,
    input logic [8:0][7:0] exp_data,
    input logic [7:0] pattern,
    output logic exp_ready, drn_valid,
    output logic [26:0] tag,
    output logic [8:0] mask,
    output logic [5:0] col,
    output logic [8:0][31:0] sums,
    output logic [2:0] array_event,
    output logic left_valid, left_cap, capture, push,
    output logic [8:0] enabled,
    output logic w_take, act_a_valid, kv_rd_valid
);
    import tinyllm_pkg::*;
    unisim_globals glbl();
    compute_req_t req;
    compute_rsp_t mem;
    drain_t drn;
    logic [8:0][15:0] a_in, a_out;
    logic [2:0][511:0] w_in, w_out, kv_in, kv_out;
    logic a_valid, kv_valid;
    logic [2:0] w_valid;
    logic [8:0] current_tile;
    logic [8:0] current_token;
    logic setup_split;
    mm_desc_t op;
    assign op = dut.pending ? dut.saved : mm;
    assign setup_split = op.split;
    assign current_tile = dut.index;
    assign current_token = req.act_a_first;

    function automatic int a_value(int token, int channel, int seed);
        if (channel == 0) return -2048;
        if (channel == 1) return 2047;
        if (channel == 2) return 1;
        return (token*83 + channel*177 + seed*13) % 4096 - 2048;
    endfunction
    function automatic int w_value(int tile, int channel, int col, int seed);
        if (col == 0) return 0;
        if (col == 1) return channel <= 2 ? 127 : 0;
        if (channel == 0) return -128;
        if (channel == 1) return 127;
        return (tile*11 + channel*97 + col*17 + seed*23) % 256 - 128;
    endfunction
    always_comb begin
        for (int m = 0; m < 9; ++m)
            a_in[m] = !req.act_a_mask[m] ? 16'd0 :
                req.act_a_region == 2 ? 16'((int'(current_token)*71 + m*47 +
                    int'(req.act_a_k)*19 + int'(pattern)) % 256 - 128) :
                16'(a_value(int'(current_token)+m,int'(req.act_a_k),int'(pattern)));
        for (int g = 0; g < 3; ++g)
            for (int n = 0; n < 64; ++n) begin
                w_in[g][8*n+:8] = 8'(w_value(setup_split ? int'(current_tile)*3+g : int'(current_tile),
                                              int'(req.act_a_k),n,int'(pattern)));
                kv_in[g][8*n+:8] = 8'((int'(req.kv_rd_addr[9:0])*31 + n*13 + g*67 +
                                        int'(pattern)*7) % 256 - 128);
            end
    end
    always_comb begin
        mem = '0;
        mem.act_a_ready = !block_a;
        mem.act_q_valid = a_valid;
        mem.act_q_data = a_out;
        mem.kv_q_valid = kv_valid;
        mem.kv_q_data = kv_out;
        mem.w_split = setup_split;
        mem.w_present = block_w ? 3'b0 : 3'b111;
        mem.w_g_valid = w_valid;
        mem.w_g_data = w_out;
    end
    tinyllm_pipe #(.WIDTH(144), .LAT(A_LAT)) activation (
        .clk, .rst_n, .kill, .in_valid(req.act_a_valid && mem.act_a_ready), .in_data(a_in),
        .out_valid(a_valid), .out_data(a_out)
    );
    tinyllm_pipe #(.WIDTH(1536), .LAT(KV_LAT)) kv (
        .clk, .rst_n, .kill, .in_valid(req.kv_rd_valid), .in_data(kv_in),
        .out_valid(kv_valid), .out_data(kv_out)
    );
    for (genvar g = 0; g < 3; ++g) begin : g_w
        tinyllm_pipe #(.WIDTH(512), .LAT(W_LAT+g)) weight (
            .clk, .rst_n, .kill, .in_valid(req.w_take && (g == 0 || setup_split)),
            .in_data(w_in[g]), .out_valid(w_valid[g]), .out_data(w_out[g])
        );
    end
    tinyllm_matmul #(.A_LAT(A_LAT), .W_LAT(W_LAT), .KV_LAT(KV_LAT),
                    .A_TREE_LAT(A_TREE_LAT), .DRN_FIFO_DEPTH(DRN_FIFO_DEPTH)) dut (
        .clk, .rst_n, .kill, .mm_valid, .mm, .mm_ready, .mem, .req,
        .exp_valid, .exp_data, .exp_ready, .drn_valid, .drn_ready, .drn
    );
    assign tag = drn.tag;
    assign mask = drn.mask;
    assign col = drn.col;
    assign array_event = req.array_event;
    assign w_take = req.w_take;
    assign act_a_valid = req.act_a_valid;
    assign kv_rd_valid = req.kv_rd_valid;
    assign left_valid = dut.left_load;
    assign left_cap = dut.left_load && dut.ctrl_aligned[0];
    assign capture = dut.g_group[0].g_row[0].pe_cap[0];
    assign push = dut.drain_fifo.write_col;
    assign enabled = dut.rows;
    for (genvar m = 0; m < 9; ++m) begin : g_sum
        assign sums[m] = 32'($signed(drn.data[m]));
    end
endmodule

module matmul_pe_checks (
    input logic clk, row_en, cap_valid, advance,
    input logic signed [47:0] p
);
    always @(posedge clk) begin
        assert (row_en || !advance) else $fatal(1, "disabled row advances a PE");
        if (cap_valid)
            assert (p[47:30] == {18{p[29]}}) else $fatal(1, "PE S30 overflow");
    end
endmodule

bind tinyllm_pe matmul_pe_checks checks (.clk, .row_en, .cap_valid, .advance, .p);
