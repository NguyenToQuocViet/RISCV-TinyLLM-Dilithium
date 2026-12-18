module tinyllm_postprocess #(
    parameter int COEF_RD_LAT = 1,
    parameter int COEF_LAT = COEF_RD_LAT + 1,
    parameter int PP_OUT_DEPTH = 32,
    parameter int ROPE_LAT = 12, RES_LAT = 6, FFN_LAT = 6,
    parameter int QK_LAT = 1, ARG_LAT = 1
) (
    input logic clk, rst_n, kill,
    input logic start,
    input logic copy_valid, copy_allowed,
    input logic [4:0] copy_layer,
    output logic copy_ready,
    output logic scale_ok,
    output logic [4:0] scale_layer,
    output logic [24:0][31:0] scale_data,
    output logic lut_wr_valid,
    output logic [8:0] lut_wr_index,
    output logic [31:0] lut_wr_data,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    input tinyllm_pkg::pv_norm_t pv_norm,
    output logic pv_free,
    input logic drn_valid,
    output logic drn_ready,
    input tinyllm_pkg::drain_t drn,
    // Admission describes the next drn item; the receiver reserves capacity
    // on branch_take and accepts its sat item at the fixed lane latency.
    input logic branch_ready,
    output logic branch_take, branch_valid,
    output logic sat_valid,
    output tinyllm_pkg::pp_item_t sat,
    output logic prod_valid,
    output logic [2:0][18:0] prod,
    input logic branch_result_valid, branch_done,
    input tinyllm_pkg::pp_item_t branch_result,
    output logic result_valid,
    output tinyllm_pkg::pp_item_t result,
    output logic out_valid,
    output logic out_fire, idle,
    input logic other_ready,
    output tinyllm_pkg::pp_item_t out
);
    import tinyllm_pkg::*;
    localparam int PP_LANE_LAT = 6;
    localparam int MAX_LAT = 64;
    typedef logic [$clog2(MAX_LAT+1)-1:0] delay_t;

    logic copy_start, copying, reading_copy, copy_return;
    logic [4:0] copying_layer;
    logic [8:0] copy_pos, copy_return_pos, copy_index;
    logic [3:0] copy_bank, copy_return_bank;
    logic [13:0] copy_word;
    logic [4:0] bank_layer;
    logic [8:0] coef_en;
    logic [8:0][10:0] coef_addr;
    logic [8:0][3:0] lane_bank, lane_bank_q;
    logic [2:0][3:0] prod_bank, prod_bank_q;
    logic [7:0] segment_base;
    logic use_layer, use_lm, use_pv, use_qk, direct;
    logic half_release, lm_release, half_free, lm_free;
    logic [4:0] half_free_layer;
    logic available, take, space, pipeline_empty, narrower;
    logic [9:0] lm_end_segment;
    logic [3:0] lm_block;
    logic [17:0] lm_end;
    delay_t extra, previous_extra;
    logic pair_open, phase, have_odd, odd_phase;
    logic [4:0] rope_wait;
    logic [2:0] residual_wait, ffn_wait;
    logic is_rope, is_residual, is_ffn, branch_slot, discarded;

    drain_t d_q, d_lane;
    logic coef_valid, lane_valid;
    logic [8:0][31:0] lane_coef;
    logic [8:0][15:0] lane_mul, lane_mul_q;
    logic [8:0][3:0] lane_shift, lane_shift_q;
    logic [2:0][18:0] prod_coef, prod_lane;
    logic [8:0][16:0] recip_q, recip_lane;
    logic [8:0][4:0] power_q, power_lane;
    logic [8:0] lane_sat_valid;
    logic [8:0][19:0] lane_normalized;
    logic [8:0][15:0] sat_data;
    logic [35:0] sat_meta;
    logic active, out_ready, out_second;
    logic out_rope, write_second, write_fire, write_valid, collect_valid;

    function automatic logic [3:0] clamp_shift(input logic signed [6:0] s);
        if (s < 18) return 0;
        if (s > 33) return 15;
        return 4'(s - 7'sd18);
    endfunction

    function automatic logic [2:0] clamp_product_shift(input logic signed [6:0] s);
        if (s < 20) return 0;
        if (s > 27) return 7;
        return 3'(s - 7'sd20);
    endfunction

    assign active = rst_n && !kill && !start;
    assign copy_ready = active && copy_allowed && !copying &&
                        mem.half_ok[copy_layer[0]] && mem.half_layer[copy_layer[0]] == copy_layer &&
                        (!scale_ok || scale_layer != copy_layer);
    assign copy_start = copy_valid && copy_ready;
    assign reading_copy = active && copying && copy_pos != 313;
    assign copy_word = copy_pos < 21 ? 14'd5760 + 14'(copy_pos) :
                       copy_pos < 25 ? 14'd7298 + 14'(copy_pos) - 14'd21 :
                                       14'd5824 + 14'(copy_pos) - 14'd25;
    assign copy_bank = 4'(copy_word[13:6] % 8'd9);
    assign copy_index = copy_return_pos - 9'd25;
    assign lut_wr_valid = copy_return && copy_return_pos >= 25;
    assign lut_wr_index = copy_index;
    assign lut_wr_data = mem.coef_q_data[copy_return_bank];
    tinyllm_pipe #(.WIDTH(13), .LAT(COEF_RD_LAT)) copy_ack (
        .clk, .rst_n, .kill(kill || start), .in_valid(reading_copy), .in_data({copy_pos,copy_bank}),
        .out_valid(copy_return), .out_data({copy_return_pos,copy_return_bank})
    );

    always_ff @(posedge clk) begin
        if (!active) begin
            copying <= 0;
            scale_ok <= 0;
        end else begin
            if (copy_start) begin
                copying <= 1;
                copying_layer <= copy_layer;
                copy_pos <= 0;
                scale_ok <= 0;
            end
            if (reading_copy) copy_pos <= copy_pos + 1'b1;
            if (copy_return && copy_return_pos < 25)
                scale_data[copy_return_pos[4:0]] <= mem.coef_q_data[copy_return_bank];
            if (copy_return && copy_return_pos == 312) begin
                copying <= 0;
                scale_ok <= 1;
                scale_layer <= copying_layer;
            end
        end
    end

    assign use_lm = drn.tag.op == OP_HEAD;
    assign use_qk = drn.tag.op == OP_QK;
    assign use_pv = drn.tag.op == OP_PV;
    assign use_layer = !use_lm && !use_qk;
    assign direct = use_pv || drn.tag.op == OP_V;
    assign is_rope = drn.tag.op == OP_Q || drn.tag.op == OP_K;
    assign is_residual = drn.tag.op == OP_O || drn.tag.op == OP_DOWN;
    assign is_ffn = drn.tag.op == OP_GATE || drn.tag.op == OP_UP;
    assign lm_block = drn.tag.index[3:0];
    assign lm_end_segment = 10'(drn.tag.index) * 10'd3 + 10'd3;
    assign lm_end = {2'b0,lm_end_segment,6'b0};
    assign available = use_lm ? lm_end <= {2'b0,mem.lm_written,10'b0} :
        !copy_start && scale_ok && scale_layer == drn.tag.layer &&
        mem.half_ok[drn.tag.layer[0]] && mem.half_layer[drn.tag.layer[0]] == drn.tag.layer &&
        (!use_pv || (pv_norm.ok && pv_norm.layer == drn.tag.layer && pv_norm.token == drn.tag.token));

    always_comb begin
        case (drn.tag.op)
            OP_Q, OP_K: extra = delay_t'(ROPE_LAT);
            OP_O, OP_DOWN: extra = delay_t'(RES_LAT);
            OP_GATE, OP_UP: extra = delay_t'(FFN_LAT);
            OP_QK: extra = delay_t'(QK_LAT);
            OP_HEAD: extra = delay_t'(ARG_LAT);
            default: extra = 0;
        endcase
        case (drn.tag.op)
            OP_K: segment_base = 9;
            OP_V: segment_base = 12;
            OP_O: segment_base = 15;
            OP_GATE: segment_base = 24;
            OP_UP: segment_base = 48;
            OP_DOWN: segment_base = 72;
            OP_PV: segment_base = 81;
            default: segment_base = 0;
        endcase
    end
    assign narrower = extra < previous_extra && !pipeline_empty;
    assign branch_slot = direct || (branch_ready &&
        (!is_rope || (drn.col[0] ? pair_open && rope_wait == 0 && (!have_odd || phase == odd_phase)
                                : !pair_open)) &&
        (!is_residual || residual_wait == 0) && (!is_ffn || ffn_wait == 0));
    assign drn_ready = active && space && available && branch_slot && !narrower;
    assign take = drn_valid && drn_ready;
    assign branch_take = take && !direct;
    assign branch_valid = sat_valid && sat.tag.op != OP_V && sat.tag.op != OP_PV;
    assign pv_free = take && use_pv && (&drn.col);

    always_ff @(posedge clk) begin
        if (!active) begin
            phase <= 0;
            previous_extra <= 0;
            residual_wait <= 0;
            ffn_wait <= 0;
        end else begin
            phase <= !phase;
            if (take) previous_extra <= extra;
            if (residual_wait != 0) residual_wait <= residual_wait - 1'b1;
            if (ffn_wait != 0) ffn_wait <= ffn_wait - 1'b1;
            if (take && is_residual) residual_wait <= 5;
            if (take && is_ffn) ffn_wait <= 5;
        end
        if (!active || copy_start) begin
            have_odd <= 0;
            pair_open <= 0;
            rope_wait <= 0;
        end else begin
            if (rope_wait != 0) rope_wait <= rope_wait - 1'b1;
            if (take && is_rope) begin
                pair_open <= !drn.col[0];
                if (drn.col[0]) begin
                    have_odd <= 1;
                    odd_phase <= phase;
                    rope_wait <= 17;
                end
            end
        end
    end

    logic [8:0] tile;
    logic [8:0][7:0] segments;
    logic [2:0][7:0] prod_segments;
    assign tile = drn.tag.split ? 9'(drn.tag.index) * 9'd3 : 9'(drn.tag.index);
    for (genvar m = 0; m < 9; ++m) begin : g_segment
        assign segments[m] = segment_base + (use_pv ? 8'(m) : 8'(tile) + (drn.tag.split ? 8'(m/3) : 8'd0));
        assign lane_bank[m] = 4'(segments[m] % 8'd9);
    end
    for (genvar g = 0; g < 3; ++g) begin : g_prod_segment
        assign prod_segments[g] = 8'd115 + 8'(tile) + (drn.tag.split ? 8'(g) : 8'd0);
        assign prod_bank[g] = 4'(prod_segments[g] % 8'd9);
    end

    always_comb begin
        bank_layer = drn.tag.layer;
        coef_en = 0;
        coef_addr = 0;
        if (reading_copy) begin
            bank_layer = copying_layer;
            coef_en[copy_bank] = 1;
            coef_addr[copy_bank] = {copying_layer[0],4'(copy_word[13:6] / 8'd9),copy_word[5:0]};
        end else if (take && use_layer) begin
            for (int m = 0; m < 9; ++m) begin
                if (use_pv || m == 0 || (drn.tag.split && m%3 == 0)) begin
                    coef_en[lane_bank[m]] = 1;
                    coef_addr[lane_bank[m]] = {drn.tag.layer[0],4'(segments[m] / 8'd9),drn.col};
                end
            end
            if (drn.tag.op == OP_UP)
                for (int g = 0; g < 3; ++g)
                    if (g == 0 || drn.tag.split) begin
                        coef_en[prod_bank[g]] = 1;
                        coef_addr[prod_bank[g]] = {drn.tag.layer[0],4'(prod_segments[g] / 8'd9),drn.col};
                    end
        end
    end

    assign half_release = drn.tag.op == OP_DOWN && (&drn.col) &&
        (drn.tag.split ? tile + 9'd3 == 9'(mem.model.hidden[9:6]) :
         tile + 9'd1 == 9'(mem.model.hidden[9:6]) && 10'(drn.tag.token)+10'd9 >= mem.start_count);
    // A request has 16 segments. A round of three segments crosses a request
    // boundary iff its final segment is up to two segments after that boundary.
    assign lm_release = use_lm && (&drn.col) && lm_end_segment[3:0] <= 2;

    tinyllm_pipe #(.WIDTH($bits(drain_t)+36+12+9*22+2), .LAT(COEF_RD_LAT)) read_tag (
        .clk, .rst_n, .kill(kill || start), .in_valid(take),
        .in_data({drn,lane_bank,prod_bank,pv_norm.recip,pv_norm.power,half_release,lm_release}),
        .out_valid(coef_valid),
        .out_data({d_q,lane_bank_q,prod_bank_q,recip_q,power_q,half_free,lm_free})
    );
    assign half_free_layer = d_q.tag.layer;
    for (genvar m = 0; m < 9; ++m) begin : g_coef
        assign lane_coef[m] = d_q.tag.op == OP_QK ? scale_data[m] :
                              d_q.tag.op == OP_HEAD ? mem.lm_q_data[m/3] : mem.coef_q_data[lane_bank_q[m]];
        assign lane_mul[m] = lane_coef[m][15:0];
        assign lane_shift[m] = clamp_shift($signed(lane_coef[m][31:25]));
        tinyllm_pp_lane lane (
            .clk, .rst_n, .kill(kill || start), .valid(lane_valid), .op(d_lane.tag.op),
            .acc(d_lane.data[m]), .mul(lane_mul_q[m]), .shift(lane_shift_q[m]),
            .recip(recip_lane[m]), .power(power_lane[m]),
            .sat_valid(lane_sat_valid[m]), .sat(sat_data[m]), .normalized(lane_normalized[m])
        );
    end
    for (genvar g = 0; g < 3; ++g) begin : g_prod
        logic [31:0] word_q;
        assign word_q = mem.coef_q_data[prod_bank_q[g]];
        assign prod_coef[g] = d_q.tag.op == OP_UP && (g == 0 || d_q.tag.split) ?
                              {clamp_product_shift($signed(word_q[31:25])),word_q[15:0]} : '0;
    end
    tinyllm_pipe #(.WIDTH($bits(drain_t)+9*42+57), .LAT(COEF_LAT-COEF_RD_LAT)) coef_select (
        .clk, .rst_n, .kill(kill || start), .in_valid(coef_valid),
        .in_data({d_q,lane_mul,lane_shift,recip_q,power_q,prod_coef}),
        .out_valid(lane_valid), .out_data({d_lane,lane_mul_q,lane_shift_q,recip_lane,power_lane,prod_lane})
    );
    tinyllm_pipe #(.WIDTH(36+6+57), .LAT(PP_LANE_LAT)) sat_tag (
        .clk, .rst_n, .kill(kill || start), .in_valid(lane_valid),
        .in_data({d_lane.tag,d_lane.mask,d_lane.col,prod_lane}),
        .out_valid(), .out_data({sat_meta,sat.col,prod})
    );
    assign {sat.tag,sat.mask} = sat_meta;
    assign sat_valid = lane_sat_valid[0];
    assign sat.data = sat_data;
    assign prod_valid = sat_valid && sat.tag.op == OP_UP;

    assign discarded = (branch_valid && !sat.col[0] && (sat.tag.op == OP_Q || sat.tag.op == OP_K));
    assign result_valid = active && (branch_result_valid || (sat_valid && !branch_valid));
    assign result = branch_result_valid ? branch_result : sat;
    tinyllm_reserved_fifo #(.WIDTH($bits(pp_item_t)), .DEPTH(PP_OUT_DEPTH)) output_fifo (
        .clk, .rst_n, .kill(kill || start), .reserve_valid(take), .reserve_ready(space),
        .result_valid, .result_data(result), .discard_valid(discarded), .discard_extra(active && branch_done), .pipeline_empty,
        .out_valid, .out_ready, .out_data(out)
    );

    assign out_rope = out.tag.op == OP_Q || out.tag.op == OP_K;
    assign write_second = !out_rope || out_second;
    assign collect_valid = out_valid && (out.tag.op == OP_V || out.tag.op == OP_K);
    assign write_valid = out_valid && (out.tag.op == OP_PV || out.tag.op == OP_Q);
    assign write_fire = (write_valid && mem.write_ready) || (collect_valid && mem.collect_ready);
    assign out_ready = write_valid || collect_valid ? write_fire && write_second : other_ready;
    assign out_fire = out_valid && out_ready;
    assign idle = pipeline_empty && !out_valid;
    always_ff @(posedge clk) begin
        if (!active) out_second <= 0;
        else if (out_valid && out_rope && write_fire) out_second <= !out_second;
    end

    always_comb begin
        req = '0;
        req.coef_rd_layer = bank_layer;
        req.coef_rd_en = coef_en;
        req.coef_rd_addr = coef_addr;
        req.lm_rd_valid = take && use_lm;
        req.lm_rd_addr = {lm_block,drn.col};
        req.half_free = coef_valid && half_free;
        req.half_free_layer = half_free_layer;
        req.lm_free = coef_valid && lm_free;
        req.collect_valid = collect_valid;
        req.collect_tag = out.tag;
        req.collect_mask = out.mask;
        req.collect_dim = out.col - 6'(!write_second);
        req.write_valid = write_valid;
        req.write_region = out.tag.op == OP_PV ? 3 : 2;
        req.write_mask = out.mask;
        for (int m = 0; m < 9; ++m) begin
            req.collect_data[m] = out_second && out_rope ? out.data[m][15:8] : out.data[m][7:0];
            req.write_t[m] = out.tag.token + (out.tag.op == OP_PV ? 9'd0 : 9'(out.tag.split ? m%3 : m));
            req.write_k[m] = out.tag.op == OP_PV ? {5'(m),out.col} :
                {5'(out.tag.split ? int'(out.tag.index)*3+m/3 : int'(out.tag.index)),req.collect_dim};
            req.write_data[m] = out.tag.op == OP_PV ? out.data[m] : 16'($signed(req.collect_data[m]));
        end
    end
endmodule
