module tinyllm_ffn #(
    parameter int B_LAT = 1
) (
    input logic clk, rst_n, clear,
    input logic sat_valid,
    input tinyllm_pkg::pp_item_t sat,
    input logic [2:0][18:0] prod,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output logic result_valid,
    output tinyllm_pkg::pp_item_t result
);
    import tinyllm_pkg::*;
    localparam int SILU_LAT = 1, MUL_LAT = 3, FFN_LAT = B_LAT + 4 + MUL_LAT + 1;

    logic gate_start, up_start, up_return;
    logic [2:0] gate_step, gate_beat, up_step, up_beat, silu_beat, mul_beat;
    pp_item_t gate_saved, gate_item, up_item_return, up_saved, up_item;
    logic [2:0][18:0] up_scale_return, up_scale_saved, up_scale;
    logic [8:0][15:0] sigma_saved, sigma;
    logic gate_issue, up_issue, silu_return, mul_valid;
    logic [1:0][15:0] product_pair;
    logic [8:0][15:0] gate_result, up_result;

    assign gate_start = sat_valid && sat.tag.op == OP_GATE;
    assign up_start = sat_valid && sat.tag.op == OP_UP;
    assign gate_issue = rst_n && !clear && (gate_start || gate_step != 0);
    assign up_issue = rst_n && !clear && (up_return || up_step != 0);
    assign gate_item = gate_start ? sat : gate_saved;
    assign gate_beat = gate_start ? 3'd0 : gate_step;
    assign up_item = up_return ? up_item_return : up_saved;
    assign up_scale = up_return ? up_scale_return : up_scale_saved;
    assign sigma = up_return ? mem.old_data : sigma_saved;
    assign up_beat = up_return ? 3'd0 : up_step;

    always_comb begin
        req = '0;
        req.silu_rd_layer = gate_item.tag.layer;
        req.silu_rd_half = gate_item.tag.layer[0];
        req.act_b_valid = up_start;
        req.act_b_region = 4;
        req.act_b_mask = sat.mask;
        for (int m = 0; m < 9; ++m) begin
            req.act_b_t[m] = linear_token(sat.tag,m);
            req.act_b_k[m] = linear_channel(sat.tag,sat.col,m);
        end
        for (int i = 0; i < 2; ++i) begin
            if (2*int'(gate_beat)+i < 9) begin
                req.silu_rd_en[i] = gate_issue && gate_item.mask[2*int'(gate_beat)+i];
                req.silu_rd_addr[i] = gate_item.data[2*int'(gate_beat)+i][11:0] ^ 12'h800;
            end
        end
    end
    always_ff @(posedge clk) begin
        if (!rst_n || clear) begin
            gate_step <= 0;
            up_step <= 0;
        end else begin
            if (gate_start) gate_saved <= sat;
            if (gate_issue) gate_step <= gate_beat == 4 ? 3'd0 : gate_beat + 1'b1;
            if (up_return) begin
                up_saved <= up_item_return;
                up_scale_saved <= up_scale_return;
                sigma_saved <= mem.old_data;
            end
            if (up_issue) up_step <= up_beat == 4 ? 3'd0 : up_beat + 1'b1;
        end
    end

    tinyllm_pipe #(.WIDTH($bits(pp_item_t)+57), .LAT(B_LAT)) product_read (
        .clk, .rst_n, .kill(clear), .in_valid(up_start), .in_data({sat,prod}),
        .out_valid(up_return), .out_data({up_item_return,up_scale_return})
    );
    tinyllm_pipe #(.WIDTH(3), .LAT(SILU_LAT)) gate_index (
        .clk, .rst_n, .kill(clear), .in_valid(gate_issue), .in_data(gate_beat),
        .out_valid(silu_return), .out_data(silu_beat)
    );
    tinyllm_pipe #(.WIDTH(3), .LAT(MUL_LAT)) up_index (
        .clk, .rst_n, .kill(clear), .in_valid(up_issue), .in_data(up_beat),
        .out_valid(mul_valid), .out_data(mul_beat)
    );
    for (genvar i = 0; i < 2; ++i) begin : g_product
        logic [3:0] lane;
        logic signed [11:0] a, b, y;
        logic [18:0] factor, factor_q;
        logic signed [23:0] product;
        logic signed [39:0] rounded;
        logic product_valid;

        assign lane = {up_beat,1'b0} + 4'(i);
        assign a = lane < 9 ? $signed(sigma[lane][11:0]) : 12'sd0;
        assign b = lane < 9 ? $signed(up_item.data[lane][11:0]) : 12'sd0;
        assign factor = lane < 9 ? up_scale[up_item.tag.split ? int'(lane)/3 : 0] : '0;
        tinyllm_pipe #(.WIDTH(43), .LAT(1)) multiply (
            .clk, .rst_n, .kill(clear), .in_valid(up_issue), .in_data({24'(a*b),factor}),
            .out_valid(product_valid), .out_data({product,factor_q})
        );
        tinyllm_requant_datapath #(.Q_W(24), .S_MIN(20), .S_MAX(27)) scale_product (
            .clk, .rst_n, .kill(clear), .in_valid(product_valid), .q(product),
            .mul(factor_q[15:0]), .shift_offset(factor_q[18:16]), .out_valid(), .out_data(rounded)
        );
        tinyllm_sat #(.IN_W(40), .OUT_W(12)) clip (
            .clk, .rst_n, .kill(clear), .in_valid(mul_valid), .in_data(rounded),
            .out_valid(), .out_data(y)
        );
        assign product_pair[i] = 16'(y);
    end

    for (genvar m = 0; m < 9; ++m) begin : g_pack
        tinyllm_pipe #(.WIDTH(16), .LAT(FFN_LAT-SILU_LAT-m/2)) gate_align (
            .clk, .rst_n, .kill(clear), .in_valid(silu_return && silu_beat == 3'(m/2)),
            .in_data(16'($signed(mem.silu_q_data[m%2]))),
            .out_valid(), .out_data(gate_result[m])
        );
        tinyllm_pipe #(.WIDTH(16), .LAT(FFN_LAT-B_LAT-MUL_LAT-m/2)) up_align (
            .clk, .rst_n, .kill(clear), .in_valid(mul_valid && mul_beat == 3'(m/2)),
            .in_data(product_pair[m%2]), .out_valid(), .out_data(up_result[m])
        );
    end
    tinyllm_pipe #(.WIDTH(42), .LAT(FFN_LAT)) result_coordinates (
        .clk, .rst_n, .kill(clear), .in_valid(sat_valid), .in_data({sat.tag,sat.mask,sat.col}),
        .out_valid(result_valid), .out_data({result.tag,result.mask,result.col})
    );
    assign result.data = result.tag.op == OP_GATE ? gate_result : up_result;
endmodule
