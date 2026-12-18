module tinyllm_matmul #(
    parameter int A_LAT = 1, W_LAT = 1, KV_LAT = 1,
    parameter int A_TREE_LAT = tinyllm_pkg::A_TREE_LAT,
    parameter int DRN_FIFO_DEPTH = tinyllm_pkg::DRN_FIFO_DEPTH
) (
    input logic clk, rst_n, kill,
    input logic mm_valid,
    output logic mm_ready,
    input tinyllm_pkg::mm_desc_t mm,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    input logic exp_valid,
    input logic [8:0][7:0] exp_data,
    output logic exp_ready,
    output logic drn_valid,
    input logic drn_ready,
    output tinyllm_pkg::drain_t drn
);
    import tinyllm_pkg::*;
    localparam int AW = A_LAT > W_LAT ? A_LAT : W_LAT;
    localparam int H = AW > KV_LAT ? AW : KV_LAT;
    localparam int D = A_TREE_LAT + 3;
    localparam int IDLE_DELAY = H + D + 67;
    localparam int IDLE_W = $clog2(IDLE_DELAY);
    localparam int TOP_EXTRA = A_TREE_LAT - 1;

    mm_desc_t saved, op;
    logic pending, configured, split;
    logic [8:0] rows;
    logic [IDLE_W-1:0] idle_wait;
    logic [5:0] cap_wait, pv_wait;
    logic [10:0] k;
    logic [8:0] tile, token_offset, index, token;
    logic finishing, tile_first, tile_last_k, last_block, last_tile;
    logic active, work, switch_wait, acc, cap, step, take, can_reserve;
    logic is_pv, is_qk, use_w, w_wait, spacing, w_repeat;
    logic [8:0] input_mask, tile_mask, previous_mask;
    drain_tag_t tile_tag, previous_tag;
    logic [2:0] event_code;
    logic [2:0] ctrl_aligned, left_ctrl;
    logic left_load;
    logic [8:0][11:0] e_aligned, left_data, left_input;
    logic [8:0][15:0] a_aligned;
    logic [2:0][511:0] w_aligned, kv_aligned;
    logic [2:0] top_acc;
    logic [2:0][511:0] top, group_w;
    logic [8:0][29:0] aligned_drain;
    logic [2:0] draining;
    logic drn_last;

    assign active = rst_n && !kill;
    assign mm_ready = active && !pending;
    assign work = active && (pending || mm_valid);
    assign op = pending ? saved : mm;
    assign switch_wait = configured && idle_wait != 0 && (op.split != split || op.row_en != rows);
    assign is_qk = op.op == OP_QK;
    assign is_pv = op.op == OP_PV;
    assign use_w = !is_qk && !is_pv;
    assign index = 9'(op.base) + tile;
    assign token = op.first + token_offset;
    assign tile_first = k == 0;
    assign tile_last_k = k == op.k_len - 1'b1;
    assign last_block = op.split || 10'(token_offset) + 10'd9 >= op.count;
    assign last_tile = tile == op.span - 1'b1;
    assign cap = finishing || (tile_first && (tile != 0 || token_offset != 0));
    assign spacing = cap && (cap_wait != 0 || (is_pv && pv_wait != 0));
    assign w_repeat = !op.split && token_offset != 0;
    assign w_wait = use_w && (mem.w_split != op.split ||
                    (op.split ? mem.w_present != 3'b111 : !w_repeat && !mem.w_present[0]));
    assign tile_tag = '{layer: op.layer, op: op.op, split: op.split, token: token, index: index[7:0]};

    for (genvar m = 0; m < 9; ++m) begin : g_masks
        assign tile_mask[m] = op.row_en[m] && (op.split || 10'(token_offset) + 10'(m) < op.count);
        assign input_mask[m] = tile_mask[m] && (!use_w || !op.split || m < 3);
    end

    // Conditions upstream of the activation handshake also gate W and E.
    always_comb begin
        event_code = 0;
        if (work) begin
            if (switch_wait) event_code = 6;
            else if (spacing) event_code = 5;
            else if (cap && !can_reserve) event_code = 3;
            else if (finishing) event_code = 7;
            else if (w_wait) event_code = 2;
            else if (is_pv && !exp_valid) event_code = 4;
            else if (is_pv || mem.act_a_ready) event_code = 1;
        end
    end
    assign acc = event_code == 1;
    assign step = acc || event_code == 7;
    assign take = mm_valid && mm_ready;
    assign exp_ready = work && is_pv && !finishing && !switch_wait && !spacing &&
                       (!cap || can_reserve);
    always_comb begin
        req = '0;
        req.mm_valid = mm_valid;
        req.mm_ready = mm_ready;
        req.mm_layer = mm.layer;
        req.mm_op = mm.op;
        req.array_event = event_code;
        req.drn_valid = drn_valid;
        req.drn_ready = drn_ready;
        req.act_a_valid = work && !is_pv && !finishing && !switch_wait && !spacing &&
                          (!cap || can_reserve) && !w_wait;
        case (op.op)
            OP_QK: req.act_a_region = 2;
            OP_O: req.act_a_region = 3;
            OP_DOWN: req.act_a_region = 4;
            default: req.act_a_region = 1;
        endcase
        req.act_a_first = token;
        req.act_a_k = k;
        req.act_a_mask = input_mask;
        req.w_take = acc && use_w;
        req.w_repeat = w_repeat;
        req.w_last_use = !op.split && last_block && tile_last_k;
        req.w_k_len = op.k_len;
        req.kv_rd_valid = acc && !use_w;
        req.kv_rd_addr = is_pv ? {op.layer, 1'b1, k[8:0]} :
                                 {op.layer, 1'b0, index[2:0], k[5:0]};
    end

    always_ff @(posedge clk) begin
        if (!active) begin
            pending <= 0;
            configured <= 0;
            split <= 0;
            rows <= 0;
            idle_wait <= 0;
            cap_wait <= 0;
            pv_wait <= 0;
            finishing <= 0;
            k <= 0;
            tile <= 0;
            token_offset <= 0;
        end else begin
            if (idle_wait != 0) idle_wait <= idle_wait - 1'b1;
            if (cap_wait != 0) cap_wait <= cap_wait - 1'b1;
            if (pv_wait != 0) pv_wait <= pv_wait - 1'b1;
            if (take) begin
                saved <= mm;
                pending <= 1;
            end
            if (step) begin
                configured <= 1;
                split <= op.split;
                rows <= op.row_en;
                if (cap) cap_wait <= 63;
                if (finishing) begin
                    pending <= 0;
                    finishing <= 0;
                    tile <= 0;
                    token_offset <= 0;
                    idle_wait <= IDLE_W'(IDLE_DELAY-1);
                end else begin
                    if (tile_first) begin
                        previous_tag <= tile_tag;
                        previous_mask <= tile_mask;
                        if (is_pv) pv_wait <= 63;
                    end
                    if (tile_last_k) begin
                        k <= 0;
                        if (!last_block) token_offset <= token_offset + 9'd9;
                        else if (!last_tile) begin
                            token_offset <= 0;
                            tile <= tile + 1'b1;
                        end else finishing <= 1;
                    end else k <= k + 1'b1;
                end
            end
        end
    end

    // Align before the edge that loads the root registers. W group g already
    // includes g cycles from the physical read requests in DMA.
    tinyllm_pipe #(.WIDTH(3), .LAT(H)) control_align (
        .clk, .rst_n, .kill, .in_valid(step), .in_data({acc,tile_first,cap}),
        .out_valid(left_load), .out_data(ctrl_aligned)
    );
    tinyllm_pipe #(.WIDTH(144), .LAT(H-A_LAT)) a_align (
        .clk, .rst_n, .kill, .in_valid(mem.act_q_valid), .in_data(mem.act_q_data),
        .out_valid(), .out_data(a_aligned)
    );
    logic [8:0] mask_aligned;
    logic [1:0] left_select;
    tinyllm_pipe #(.WIDTH(11), .LAT(H)) a_select (
        .clk, .rst_n, .kill, .in_valid(acc), .in_data({tile_mask,use_w && op.split,is_pv}),
        .out_valid(), .out_data({mask_aligned,left_select})
    );
    for (genvar m = 0; m < 9; ++m) begin : g_left
        tinyllm_pipe #(.WIDTH(12), .LAT(H)) e_align (
            .clk, .rst_n, .kill, .in_valid(acc && is_pv), .in_data({4'b0,exp_data[m]}),
            .out_valid(), .out_data(e_aligned[m])
        );
        assign left_input[m] = left_select[0] ? e_aligned[m] :
            (left_select[1] ? a_aligned[m%3][11:0] : a_aligned[m][11:0]);
        always_ff @(posedge clk)
            if (active && rows[m] && left_load)
                left_data[m] <= mask_aligned[m] ? left_input[m] : 12'b0;
    end
    always_ff @(posedge clk) left_ctrl <= left_load ? ctrl_aligned : 3'b0;

    logic [511:0] key_mask;
    for (genvar n = 0; n < 64; ++n) begin : g_key_mask
        assign key_mask[8*n+:8] = {8{!is_qk || {index[2:0],6'b0} + 10'(n) < op.keys}};
    end
    for (genvar g = 0; g < 3; ++g) begin : g_group
        logic [511:0] mask, previous_w;
        logic select_w;
        tinyllm_pipe #(.WIDTH(512), .LAT(KV_LAT)) mask_delay (
            .clk, .rst_n, .kill, .in_valid(acc && !use_w), .in_data(key_mask),
            .out_valid(), .out_data(mask)
        );
        tinyllm_pipe #(.WIDTH(512), .LAT(H-KV_LAT+TOP_EXTRA+g)) kv_delay (
            .clk, .rst_n, .kill, .in_valid(mem.kv_q_valid), .in_data(mem.kv_q_data[g] & mask),
            .out_valid(), .out_data(kv_aligned[g])
        );
        tinyllm_pipe #(.WIDTH(512), .LAT(H-W_LAT+TOP_EXTRA)) w_delay (
            .clk, .rst_n, .kill, .in_valid(mem.w_g_valid[g]), .in_data(mem.w_g_data[g]),
            .out_valid(), .out_data(w_aligned[g])
        );
        tinyllm_pipe #(.LAT(H+TOP_EXTRA+g)) top_select (
            .clk, .rst_n, .kill, .in_valid(acc), .in_data(use_w),
            .out_valid(top_acc[g]), .out_data(select_w)
        );
        if (g == 0) assign previous_w = '0;
        else assign previous_w = group_w[g-1];

        // top is the source register, one cycle before the head of the group.
        always_ff @(posedge clk) begin
            if (top_acc[g] && (g == 0 || split))
                top[g] <= select_w ? w_aligned[g] : kv_aligned[g];
            if (active) group_w[g] <= g == 0 || split ? top[g] : previous_w;
        end

        logic [5:0] col;
        logic [2:0] group_ctrl;
        logic [2:0] caps;
        logic group_valid;
        tinyllm_pipe #(.WIDTH(3), .LAT(g)) group_control (
            .clk, .rst_n, .kill, .in_valid(active && left_ctrl != 0), .in_data(left_ctrl),
            .out_valid(group_valid), .out_data(group_ctrl)
        );
        for (genvar r = 0; r < 3; ++r) begin : g_row
            localparam int M = g*3 + r;
            logic [11:0] group_a;
            logic [63:0][29:0] pe_data;
            logic [63:0] pe_cap;
            tinyllm_pipe #(.WIDTH(12), .LAT(g)) group_activation (
                .clk, .rst_n, .kill, .in_valid(active && rows[M] && left_ctrl[2]),
                .in_data(left_data[M]), .out_valid(), .out_data(group_a)
            );
            logic [14:0] tree_in;
            logic tree_valid;
            tinyllm_pipe #(.WIDTH(15), .LAT(A_TREE_LAT-1)) tree (
                .clk, .rst_n, .kill, .in_valid(group_valid && rows[M]), .in_data({group_a,group_ctrl}),
                .out_valid(tree_valid), .out_data(tree_in)
            );
            for (genvar b = 0; b < 8; ++b) begin : g_branch
                (* keep = "true" *) logic [14:0] leaf;
                logic leaf_valid;
                always_ff @(posedge clk) begin
                    leaf_valid <= active && tree_valid;
                    if (active && rows[M] && tree_valid) leaf <= tree_in;
                end
                for (genvar c = 0; c < 8; ++c) begin : g_col
                    localparam int N = b*8+c;
                    wire [29:0] next_data;
                    if (N == 63) assign next_data = '0;
                    else assign next_data = pe_data[N+1];
                    tinyllm_pe pe (
                        .clk, .rst_n, .kill, .row_en(rows[M]),
                        .activation(leaf[14:3]), .weight(group_w[g][8*N+:8]),
                        .acc(leaf_valid && leaf[2]), .first(leaf_valid && leaf[1]),
                        .cap(leaf_valid && leaf[0]), .drain_shift(draining[g]),
                        .drain_next(next_data), .drain_data(pe_data[N]), .cap_valid(pe_cap[N])
                    );
                end
            end
            assign caps[r] = pe_cap[0];
            tinyllm_pipe #(.WIDTH(30), .LAT(2-g)) deskew (
                .clk, .rst_n, .kill, .in_valid(draining[g]), .in_data(pe_data[0]),
                .out_valid(), .out_data(aligned_drain[M])
            );
        end
        always_ff @(posedge clk) begin
            if (!active) begin
                draining[g] <= 0;
                col <= 0;
            end else if (|caps) begin
                draining[g] <= 1;
                col <= 0;
            end else if (draining[g]) begin
                col <= col + 1'b1;
                if (&col) draining[g] <= 0;
            end
        end
    end

    tinyllm_drain_fifo #(.DRN_FIFO_DEPTH(DRN_FIFO_DEPTH)) drain_fifo (
        .clk, .rst_n, .kill, .reserve_valid(step && cap), .reserve_ready(can_reserve),
        .reserve_tag(previous_tag), .reserve_mask(previous_mask),
        .col_valid(draining[2]), .col_data(aligned_drain), .drn_valid, .drn_ready,
        .drn_data(drn.data), .drn_tag(drn.tag), .drn_mask(drn.mask), .drn_col(drn.col), .drn_last
    );
endmodule
