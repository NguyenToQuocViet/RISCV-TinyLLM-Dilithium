module tinyllm_requant #(
    parameter int Q_W = 30,
    parameter bit NONLINEAR = 0,
    parameter int S_MIN = 18,
    parameter int S_MAX = 33,
    parameter int LAT = 2,
    localparam int MUL_W = NONLINEAR ? 25 : 16,
    localparam int SHIFT_W = $clog2(S_MAX - S_MIN + 1),
    localparam int OUT_W = Q_W + (NONLINEAR ? 24 : 16) + (S_MIN < 0 ? -S_MIN : 0)
) (
    input logic clk, rst_n, kill,
    input logic in_valid,
    input logic signed [Q_W-1:0] q,
    input logic [MUL_W-1:0] mul,
    input logic [SHIFT_W-1:0] shift_offset,
    output logic out_valid,
    output logic signed [OUT_W-1:0] out_data
);
    tinyllm_requant_datapath #(.Q_W(Q_W), .NONLINEAR(NONLINEAR), .S_MIN(S_MIN),
                             .S_MAX(S_MAX), .LAT(LAT)) datapath (
        .clk, .rst_n, .kill, .in_valid, .q, .mul, .shift_offset, .out_valid, .out_data
    );
endmodule
