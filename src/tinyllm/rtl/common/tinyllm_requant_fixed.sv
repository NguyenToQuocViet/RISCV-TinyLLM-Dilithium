module tinyllm_requant_fixed #(
    parameter int Q_W = 30,
    parameter bit NONLINEAR = 0,
    parameter int SHIFT = 18,
    parameter int LAT = 2,
    localparam int MUL_W = NONLINEAR ? 25 : 16,
    localparam int OUT_W = Q_W + (NONLINEAR ? 24 : 16) + (SHIFT < 0 ? -SHIFT : 0)
) (
    input logic clk, rst_n, kill,
    input logic in_valid,
    input logic signed [Q_W-1:0] q,
    input logic [MUL_W-1:0] mul,
    output logic out_valid,
    output logic signed [OUT_W-1:0] out_data
);
    tinyllm_requant_datapath #(.Q_W(Q_W), .NONLINEAR(NONLINEAR), .S_MIN(SHIFT),
                             .S_MAX(SHIFT), .LAT(LAT)) datapath (
        .clk, .rst_n, .kill, .in_valid, .q, .mul, .shift_offset(1'b0), .out_valid, .out_data
    );
endmodule
