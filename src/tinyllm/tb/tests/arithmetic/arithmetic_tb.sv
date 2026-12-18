module arithmetic_tb (
    input logic clk, rst_n, kill, in_valid,
    input logic signed [7:0] src_s8,
    input logic signed [31:0] wide,
    input logic [6:0] amount,
    input logic signed [11:0] q,
    input logic [15:0] scale,
    input logic [24:0] nonlinear,
    input logic [5:0] scale_offset, nonlinear_offset,
    output logic r0_valid, r3_valid, s0_valid, s1_valid, s12_valid, s16_valid,
    output logic a0_valid, a2_valid, n3_valid, f1_valid, left0_valid,
    output logic signed [7:0] r0, s0, s1,
    output logic signed [11:0] s12,
    output logic signed [15:0] s16,
    output logic signed [31:0] r3,
    output logic signed [31:0] a0, a2,
    output logic signed [41:0] n3,
    output logic signed [27:0] f1,
    output logic signed [31:0] left0
);
    tinyllm_rshift_rne #(.WIDTH(8), .LAT(0)) round_comb (
        .clk, .rst_n, .kill, .in_valid, .in_data(src_s8), .shift(amount),
        .out_valid(r0_valid), .out_data(r0)
    );
    tinyllm_rshift_rne #(.WIDTH(32), .LAT(3)) round_reg (
        .clk, .rst_n, .kill, .in_valid, .in_data(wide), .shift(amount),
        .out_valid(r3_valid), .out_data(r3)
    );
    tinyllm_sat #(.LAT(0)) sat_comb (
        .clk, .rst_n, .kill, .in_valid, .in_data(wide), .out_valid(s0_valid), .out_data(s0)
    );
    tinyllm_sat #(.LAT(1)) sat_reg (
        .clk, .rst_n, .kill, .in_valid, .in_data(wide), .out_valid(s1_valid), .out_data(s1)
    );
    tinyllm_sat #(.OUT_W(12), .LAT(0)) sat_s12 (
        .clk, .rst_n, .kill, .in_valid, .in_data(wide), .out_valid(s12_valid), .out_data(s12)
    );
    tinyllm_sat #(.OUT_W(16), .LAT(1)) sat_s16 (
        .clk, .rst_n, .kill, .in_valid, .in_data(wide), .out_valid(s16_valid), .out_data(s16)
    );
    tinyllm_requant #(.Q_W(12), .S_MIN(-4), .S_MAX(33), .LAT(0)) scale_comb (
        .clk, .rst_n, .kill, .in_valid, .q, .mul(scale), .shift_offset(scale_offset),
        .out_valid(a0_valid), .out_data(a0)
    );
    tinyllm_requant #(.Q_W(12), .S_MIN(-4), .S_MAX(33), .LAT(2)) scale_reg (
        .clk, .rst_n, .kill, .in_valid, .q, .mul(scale), .shift_offset(scale_offset),
        .out_valid(a2_valid), .out_data(a2)
    );
    tinyllm_requant #(.Q_W(12), .NONLINEAR(1), .S_MIN(-6), .S_MAX(32), .LAT(3)) nonlinear_reg (
        .clk, .rst_n, .kill, .in_valid, .q, .mul(nonlinear), .shift_offset(nonlinear_offset),
        .out_valid(n3_valid), .out_data(n3)
    );
    tinyllm_requant_fixed #(.Q_W(12), .SHIFT(2), .LAT(1)) fixed_right (
        .clk, .rst_n, .kill, .in_valid, .q, .mul(scale), .out_valid(f1_valid), .out_data(f1)
    );
    tinyllm_requant_fixed #(.Q_W(12), .SHIFT(-4), .LAT(0)) fixed_left (
        .clk, .rst_n, .kill, .in_valid, .q, .mul(scale), .out_valid(left0_valid), .out_data(left0)
    );
endmodule

module requant_assertions #(
    parameter int S_MIN = 0,
    parameter int S_MAX = 0,
    parameter int SHIFT_W = 1,
    parameter bit NONLINEAR = 0,
    parameter int MUL_W = NONLINEAR ? 25 : 16
) (
    input logic clk, rst_n, kill, in_valid,
    input logic [SHIFT_W-1:0] shift_offset,
    input logic [MUL_W-1:0] mul,
    input logic [1:0] product_sign
);
    always @(posedge clk) if (rst_n && !kill && in_valid) begin
        assert (S_MIN + int'(shift_offset) <= S_MAX) else $fatal(1, "shift_offset out of range");
        assert (product_sign[1] == product_sign[0])
            else $fatal(1, "requant product exceeds the contracted width");
        if (NONLINEAR)
            assert (mul != MUL_W'('h1000000)) else $fatal(1, "nonlinear |M| must be < 2**24");
    end
endmodule

bind tinyllm_requant_datapath requant_assertions #(
    .S_MIN(S_MIN), .S_MAX(S_MAX), .SHIFT_W(SHIFT_W), .NONLINEAR(NONLINEAR), .MUL_W(MUL_W)
) checks (
    .clk, .rst_n, .kill, .in_valid, .shift_offset, .mul,
    .product_sign(full_product[PROD_W:PROD_W-1])
);
