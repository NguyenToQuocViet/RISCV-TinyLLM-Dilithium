module tinyllm_matmul #(
    parameter int A_LAT = tinyllm_pkg::A_LAT, W_LAT = tinyllm_pkg::W_LAT, KV_LAT = tinyllm_pkg::KV_LAT,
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
    input logic [tinyllm_pkg::ARR_ROWS-1:0][7:0] exp_data,
    output logic exp_ready,
    output logic drn_valid,
    input logic drn_ready,
    output tinyllm_pkg::drain_t drn
);
    import tinyllm_pkg::*;
    localparam int AW = A_LAT > W_LAT ? A_LAT : W_LAT;
    localparam int H = AW > KV_LAT ? AW : KV_LAT;
    localparam int D = A_TREE_LAT + 3;
    localparam int BRANCH_COLS = 8;
    localparam int DRAIN_LAT = 2;   // drain multiplexer stages before the deskew
    localparam int IDLE_DELAY = H + D + ARR_COLS + DRAIN_LAT + ARR_GROUPS;
    localparam int IDLE_W = $clog2(IDLE_DELAY);
    localparam int TOP_EXTRA = A_TREE_LAT - 1;

    mm_desc_t op;
    logic pending, configured, split;
    logic [ARR_ROWS-1:0] rows;
    logic [IDLE_W-1:0] idle_wait;
    logic [COL_W-1:0] cap_wait, pv_wait;
    logic [KLEN_W-1:0] k;
    logic [SPAN_W-1:0] tile, index;
    logic [TOKEN_W-1:0] token_offset, token;
    logic [COUNT_W-1:0] offset;
    logic finishing, tile_first, tile_last_k, last_block, last_tile;
    logic active, work, switch_wait, acc, cap, step, take, can_reserve;
    logic is_pv, is_qk, use_w, w_wait, spacing, w_repeat;
    logic [ARR_ROWS-1:0] input_mask, tile_mask, previous_mask;
    drain_tag_t tile_tag, previous_tag;
    logic [2:0] event_code;
    logic [2:0] ctrl_aligned, left_ctrl;
    logic left_load;
    logic [ARR_ROWS-1:0][11:0] e_aligned, left_data, left_input;
    logic [ARR_ROWS-1:0][15:0] a_aligned;
    logic [ARR_GROUPS-1:0][8*ARR_COLS-1:0] w_aligned, kv_aligned;
    logic [ARR_GROUPS-1:0] top_acc, top_loaded, kv_valid;
    logic [ARR_GROUPS-1:0][8*ARR_COLS-1:0] top, group_w;
    logic [ARR_ROWS-1:0][29:0] aligned_drain;
    logic [ARR_GROUPS-1:0] drained;
    logic drn_last;

    assign active = rst_n && !kill;
    // An operation starts the cycle after its handshake, from registers only. The last
    // cycle of an operation accepts the next one, so adjacent operations lose nothing.
    // The array already has the setup of the operation that is finishing (event 7).
    assign mm_ready = active && (!pending || (finishing && can_reserve && cap_wait == 0 &&
                                              !(is_pv && pv_wait != 0)));
    assign work = active && pending;
    assign switch_wait = configured && idle_wait != 0 && (op.split != split || op.row_en != rows);
    assign is_qk = op.op == OP_QK;
    assign is_pv = op.op == OP_PV;
    assign use_w = !is_qk && !is_pv;
    assign index = SPAN_W'(op.base) + tile;
    assign offset = COUNT_W'(token_offset);
    assign token = op.first + token_offset;
    assign tile_first = k == 0;
    assign tile_last_k = k == op.k_len - 1'b1;
    assign last_block = op.split || offset + COUNT_W'(ARR_ROWS) >= op.count;
    assign last_tile = tile == op.span - 1'b1;
    assign cap = finishing || (tile_first && (tile != 0 || token_offset != 0));
    assign spacing = cap && (cap_wait != 0 || (is_pv && pv_wait != 0));
    assign w_repeat = !op.split && token_offset != 0;
    assign w_wait = use_w && (mem.w_split != op.split ||
                    (op.split ? !(&mem.w_present) : !w_repeat && !mem.w_present[0]));
    assign tile_tag = '{layer: op.layer, op: op.op, split: op.split, token: token, index: TILE_W'(index)};

    for (genvar m = 0; m < ARR_ROWS; ++m) begin : g_masks
        assign tile_mask[m] = op.row_en[m] && (op.split || offset + COUNT_W'(m) < op.count);
        assign input_mask[m] = tile_mask[m] && (!use_w || !op.split || m < ARR_GROUP_ROWS);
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
        req.kv_rd_addr = is_pv ? {op.layer, 1'b1, k[TOKEN_W-1:0]} :
                                 {op.layer, 1'b0, index[TOKEN_W-COL_W-1:0], k[COL_W-1:0]};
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
                op <= mm;
                pending <= 1;
            end
            if (step) begin
                configured <= 1;
                split <= op.split;
                rows <= op.row_en;
                if (cap) cap_wait <= COL_W'(ARR_COLS-1);
                if (finishing) begin
                    pending <= take;
                    finishing <= 0;
                    tile <= 0;
                    token_offset <= 0;
                    idle_wait <= IDLE_W'(IDLE_DELAY-1);
                end else begin
                    if (tile_first) begin
                        previous_tag <= tile_tag;
                        previous_mask <= tile_mask;
                        if (is_pv) pv_wait <= COL_W'(ARR_COLS-1);
                    end
                    if (tile_last_k) begin
                        k <= 0;
                        if (!last_block) token_offset <= token_offset + TOKEN_W'(ARR_ROWS);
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
    tinyllm_pipe #(.WIDTH(16*ARR_ROWS), .LAT(H-A_LAT)) a_align (
        .clk, .rst_n, .kill, .in_valid(mem.act_q_valid), .in_data(mem.act_q_data),
        .out_valid(), .out_data(a_aligned)
    );
    logic [ARR_ROWS-1:0] mask_aligned;
    logic [1:0] left_select;
    tinyllm_pipe #(.WIDTH(ARR_ROWS+2), .LAT(H)) a_select (
        .clk, .rst_n, .kill, .in_valid(acc), .in_data({tile_mask,use_w && op.split,is_pv}),
        .out_valid(), .out_data({mask_aligned,left_select})
    );
    for (genvar m = 0; m < ARR_ROWS; ++m) begin : g_left
        tinyllm_pipe #(.WIDTH(12), .LAT(H)) e_align (
            .clk, .rst_n, .kill, .in_valid(acc && is_pv), .in_data({4'b0,exp_data[m]}),
            .out_valid(), .out_data(e_aligned[m])
        );
        assign left_input[m] = left_select[0] ? e_aligned[m] :
            (left_select[1] ? a_aligned[m % ARR_GROUP_ROWS][11:0] : a_aligned[m][11:0]);
        always_ff @(posedge clk)
            if (rows[m] && left_load && ctrl_aligned[2])
                left_data[m] <= mask_aligned[m] ? left_input[m] : 12'b0;
    end
    always_ff @(posedge clk) left_ctrl <= active && left_load ? ctrl_aligned : 3'b0;

    // Columns past the last valid key read as zero. Only the count travels with the read.
    logic [COL_W:0] key_cols;
    logic [COUNT_W:0] keys_left;
    assign keys_left = (COUNT_W+1)'(op.keys) - (COUNT_W+1)'({index[TOKEN_W-COL_W-1:0],COL_W'(0)});
    assign key_cols = !is_qk || int'(keys_left) >= ARR_COLS ? (COL_W+1)'(ARR_COLS) : (COL_W+1)'(keys_left);
    logic [ARR_GROUPS-1:0][ARR_COLS-1:0] col_on;
    logic [COL_W:0] cols_aligned;
    tinyllm_pipe #(.WIDTH(COL_W+1), .LAT(H+TOP_EXTRA-1)) key_align (
        .clk, .rst_n, .kill, .in_valid(acc && !use_w), .in_data(key_cols),
        .out_valid(), .out_data(cols_aligned)
    );
    always_ff @(posedge clk) begin
        for (int n = 0; n < ARR_COLS; ++n) col_on[0][n] <= (COL_W+1)'(n) < cols_aligned;
        for (int g = 1; g < ARR_GROUPS; ++g) col_on[g] <= col_on[g-1];
    end

    // W and KV of group g both arrive g cycles after group 0.
    for (genvar g = 0; g < ARR_GROUPS; ++g) begin : g_group
        logic [8*ARR_COLS-1:0] previous_w;
        logic select_w;
        tinyllm_pipe #(.WIDTH(8*ARR_COLS), .LAT(H-KV_LAT+TOP_EXTRA)) kv_delay (
            .clk, .rst_n, .kill, .in_valid(kv_valid[g]), .in_data(mem.kv_q_data[g]),
            .out_valid(), .out_data(kv_aligned[g])
        );
        tinyllm_pipe #(.LAT(KV_LAT+g)) kv_request (
            .clk, .rst_n, .kill, .in_valid(acc && !use_w), .in_data(1'b0),
            .out_valid(kv_valid[g]), .out_data()
        );
        tinyllm_pipe #(.WIDTH(8*ARR_COLS), .LAT(H-W_LAT+TOP_EXTRA)) w_delay (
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
                for (int n = 0; n < ARR_COLS; ++n)
                    top[g][8*n+:8] <= select_w ? w_aligned[g][8*n+:8] :
                                      kv_aligned[g][8*n+:8] & {8{col_on[g][n]}};
            if (top_loaded[g]) group_w[g] <= g == 0 || split ? top[g] : previous_w;
        end
        // The operand moves on only behind a real step, so a bubble toggles nothing.
        always_ff @(posedge clk)
            top_loaded[g] <= rst_n && !kill && (g == 0 || split ? top_acc[g] : top_loaded[g-1]);

        logic [2:0] group_ctrl;
        logic group_valid, drain_start, draining;
        logic [COL_W-1:0] col, col_read, col_out;
        logic part_valid, lane_valid;
        tinyllm_pipe #(.WIDTH(3), .LAT(g)) group_control (
            .clk, .rst_n, .kill, .in_valid(left_ctrl != 0), .in_data(left_ctrl),
            .out_valid(group_valid), .out_data(group_ctrl)
        );
        // Row 0 of a group is enabled in every operation, so one column counter serves
        // the group. It starts one cycle before the result registers load.
        tinyllm_pipe #(.LAT(A_TREE_LAT+1)) drain_control (
            .clk, .rst_n, .kill, .in_valid(group_valid && group_ctrl[0]), .in_data(1'b0),
            .out_valid(drain_start), .out_data()
        );
        always_ff @(posedge clk) begin
            if (!active) begin
                draining <= 0;
                {part_valid, lane_valid, drained[g]} <= '0;
            end else begin
                if (drain_start) draining <= 1;
                else if (&col) draining <= 0;
                {drained[g], lane_valid, part_valid} <= {lane_valid, part_valid, draining};
            end
            if (drain_start) col <= '0;
            else if (draining) col <= col + 1'b1;
            {col_out, col_read} <= {col_read, col};
        end
        for (genvar r = 0; r < ARR_GROUP_ROWS; ++r) begin : g_row
            localparam int M = g*ARR_GROUP_ROWS + r;
            localparam int BRANCHES = ARR_COLS / BRANCH_COLS;
            localparam int BW = $clog2(BRANCHES);
            logic [11:0] group_a;
            logic [BRANCHES-1:0][29:0] part;
            logic [29:0] lane;
            tinyllm_pipe #(.WIDTH(12), .LAT(g)) group_activation (
                .clk, .rst_n, .kill, .in_valid(rows[M] && left_ctrl[2]),
                .in_data(left_data[M]), .out_valid(), .out_data(group_a)
            );
            logic [14:0] tree_in;
            logic tree_valid;
            tinyllm_pipe #(.WIDTH(15), .LAT(A_TREE_LAT-1)) tree (
                .clk, .rst_n, .kill, .in_valid(group_valid && rows[M]), .in_data({group_a,group_ctrl}),
                .out_valid(tree_valid), .out_data(tree_in)
            );
            for (genvar b = 0; b < BRANCHES; ++b) begin : g_branch
                tinyllm_pe_branch #(.COLS(BRANCH_COLS)) branch (
                    .clk, .rst_n, .kill, .in_valid(tree_valid), .activation(tree_in[14:3]),
                    .acc(tree_in[2]), .first(tree_in[1]), .cap(tree_in[0]),
                    .weight(group_w[g][8*BRANCH_COLS*b+:8*BRANCH_COLS]),
                    .drain(draining && rows[M] && col[COL_W-1-:BW] == BW'(b)),
                    .drain_col(col[COL_W-BW-1:0]), .drain_data(part[b])
                );
            end
            always_ff @(posedge clk) if (lane_valid) lane <= part[col_out[COL_W-1-:BW]];
            tinyllm_pipe #(.WIDTH(30), .LAT(ARR_GROUPS-1-g)) deskew (
                .clk, .rst_n, .kill, .in_valid(drained[g]), .in_data(lane),
                .out_valid(), .out_data(aligned_drain[M])
            );
        end
    end

    tinyllm_drain_fifo #(.DRN_FIFO_DEPTH(DRN_FIFO_DEPTH)) drain_fifo (
        .clk, .rst_n, .kill, .reserve_valid(step && cap), .reserve_ready(can_reserve),
        .reserve_tag(previous_tag), .reserve_mask(previous_mask),
        .col_valid(drained[ARR_GROUPS-1]), .col_data(aligned_drain), .drn_valid, .drn_ready,
        .drn_data(drn.data), .drn_tag(drn.tag), .drn_mask(drn.mask), .drn_col(drn.col), .drn_last
    );
endmodule
