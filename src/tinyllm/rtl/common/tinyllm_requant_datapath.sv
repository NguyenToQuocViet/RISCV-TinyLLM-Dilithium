module tinyllm_requant_datapath #(
    parameter int Q_W = 30,
    parameter bit NONLINEAR = 0,
    parameter int S_MIN = 18,
    parameter int S_MAX = 33,
    parameter int LAT = 2,
    localparam int MUL_W = NONLINEAR ? 25 : 16,
    localparam int SHIFT_W = S_MAX > S_MIN ? $clog2(S_MAX - S_MIN + 1) : 1,
    localparam int PROD_W = Q_W + (NONLINEAR ? 24 : 16),
    localparam int OUT_W = PROD_W + (S_MIN < 0 ? -S_MIN : 0)
) (
    input logic clk, rst_n, kill, in_valid,
    input logic signed [Q_W-1:0] q,
    input logic [MUL_W-1:0] mul,
    input logic [SHIFT_W-1:0] shift_offset,
    output logic out_valid,
    output logic signed [OUT_W-1:0] out_data
);
    logic signed [PROD_W:0] full_product;
    if (NONLINEAR) begin : g_signed
        assign full_product = q * $signed(mul);
    end else begin : g_unsigned
        assign full_product = q * $signed({1'b0, mul});
    end

    // At LAT >= 2 the multiplier has its own stage. The shift travels
    // alongside the product so consecutive transactions can differ.
    localparam int MUL_LAT = LAT >= 2 ? 1 : 0;
    logic product_valid;
    logic signed [PROD_W-1:0] product;
    logic [SHIFT_W-1:0] product_shift;
    tinyllm_pipe #(.WIDTH(PROD_W + SHIFT_W), .LAT(MUL_LAT)) delay_product (
        .clk, .rst_n, .kill, .in_valid,
        .in_data({full_product[PROD_W-1:0], shift_offset}),
        .out_valid(product_valid), .out_data({product, product_shift})
    );

    int signed shift;
    logic signed [PROD_W-1:0] right_result;
    logic signed [OUT_W-1:0] shifted;
    assign shift = S_MIN + int'(product_shift);
    tinyllm_rshift_rne #(.WIDTH(PROD_W)) round_right (
        .clk, .rst_n, .kill, .in_valid(product_valid), .in_data(product),
        .shift(shift[6:0]), .out_valid(), .out_data(right_result)
    );
    assign shifted = shift < 0 ? OUT_W'(product) <<< (-shift) : OUT_W'(right_result);

    tinyllm_pipe #(.WIDTH(OUT_W), .LAT(LAT - MUL_LAT)) delay_result (
        .clk, .rst_n, .kill, .in_valid(product_valid), .in_data(shifted), .out_valid, .out_data
    );
endmodule
