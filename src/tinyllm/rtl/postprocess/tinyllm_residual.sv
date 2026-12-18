module tinyllm_residual #(
    parameter int B_LAT = 1
) (
    input logic clk, rst_n, clear,
    input logic sat_valid,
    input tinyllm_pkg::pp_item_t sat,
    input logic [24:0][31:0] scale_data,
    input tinyllm_pkg::compute_rsp_t mem,
    output tinyllm_pkg::compute_req_t req,
    output logic result_valid,
    output tinyllm_pkg::pp_item_t result,
    output tinyllm_pkg::square_t square
);
    import tinyllm_pkg::*;
    localparam int RES_LAT = B_LAT + 4;
    localparam int SQUARE_LAT = RES_LAT + 2;
    logic old_valid;
    pp_item_t aligned, square_item;
    logic [31:0] scale_left, scale_right, left_q, right_q;
    logic [8:0][30:0] squared, square_q;
    logic squared_valid;

    assign scale_left = scale_data[sat.tag.op == OP_O ? 21 : 23];
    assign scale_right = scale_data[sat.tag.op == OP_O ? 22 : 24];
    always_comb begin
        req = '0;
        req.act_b_valid = sat_valid;
        req.act_b_mask = sat.mask;
        for (int m = 0; m < 9; ++m) begin
            req.act_b_t[m] = linear_token(sat.tag,m);
            req.act_b_k[m] = linear_channel(sat.tag,sat.col,m);
        end
    end
    tinyllm_pipe #(.WIDTH($bits(pp_item_t)+64), .LAT(B_LAT)) read_coordinates (
        .clk, .rst_n, .kill(clear), .in_valid(sat_valid), .in_data({sat,scale_left,scale_right}),
        .out_valid(old_valid), .out_data({aligned,left_q,right_q})
    );
    tinyllm_pipe #(.WIDTH(42), .LAT(RES_LAT)) result_coordinates (
        .clk, .rst_n, .kill(clear), .in_valid(sat_valid), .in_data({sat.tag,sat.mask,sat.col}),
        .out_valid(result_valid), .out_data({result.tag,result.mask,result.col})
    );
    for (genvar m = 0; m < 9; ++m) begin : g_lane
        logic signed [31:0] left, right, total;
        logic signed [31:0] rounded;
        logic signed [15:0] y;
        tinyllm_requant_datapath #(.Q_W(16), .S_MIN(1), .S_MAX(15)) align_left (
            .clk, .rst_n, .kill(clear), .in_valid(old_valid),
            .q($signed(mem.old_data[m])), .mul(left_q[15:0]),
            .shift_offset(4'(bounded_shift(8'($signed(left_q[31:25])), 1, 15) - 8'sd1)), .out_valid(), .out_data(left)
        );
        tinyllm_requant_datapath #(.Q_W(16), .S_MIN(6), .S_MAX(18)) align_right (
            .clk, .rst_n, .kill(clear), .in_valid(old_valid),
            .q($signed(aligned.data[m])), .mul(right_q[15:0]),
            .shift_offset(4'(bounded_shift(8'($signed(right_q[31:25])), 6, 18) - 8'sd6)), .out_valid(), .out_data(right)
        );
        always_ff @(posedge clk) total <= left + right;
        tinyllm_rshift_rne #(.WIDTH(32)) round_sum (
            .clk, .rst_n, .kill(clear), .in_valid(1'b1), .in_data(total),
            .shift(7'd8), .out_valid(), .out_data(rounded)
        );
        tinyllm_sat #(.IN_W(32), .OUT_W(16), .LAT(1)) clip (
            .clk, .rst_n, .kill(clear), .in_valid(1'b1), .in_data(rounded), .out_valid(), .out_data(y)
        );
        assign result.data[m] = y;
        assign squared[m] = result.mask[m] ? 31'(y*y) : 31'd0;
    end

    tinyllm_pipe #(.WIDTH($bits(pp_item_t)+279), .LAT(1)) squares (
        .clk, .rst_n, .kill(clear), .in_valid(result_valid), .in_data({result,squared}),
        .out_valid(squared_valid), .out_data({square_item,square_q})
    );
    square_t combined, grouped;
    logic group_valid;
    always_comb begin
        combined = '0;
        combined.valid = squared_valid;
        combined.replace = square_item.tag.index == 0 && square_item.col == 0;
        combined.last = linear_last(square_item.tag,square_item.col,mem.start_count,
                                    8'(mem.model.hidden[9:6]));
        for (int m = 0; m < 9; ++m) begin
            combined.token[m] = linear_token(square_item.tag,m);
            combined.mask[m] = square_item.tag.split ? m < 3 &&
                (square_item.mask[m%3] || square_item.mask[3+m%3] || square_item.mask[6+m%3]) :
                square_item.mask[m];
            combined.data[m] = square_item.tag.split ? 32'(square_q[m%3]) +
                32'(square_q[3+m%3]) + 32'(square_q[6+m%3]) : 32'(square_q[m]);
        end
    end
    tinyllm_pipe #(.WIDTH($bits(square_t)), .LAT(SQUARE_LAT-RES_LAT-1)) square_group (
        .clk, .rst_n, .kill(clear), .in_valid(squared_valid), .in_data(combined),
        .out_valid(group_valid), .out_data(grouped)
    );
    always_comb begin
        square = grouped;
        square.valid = group_valid;
    end
endmodule
