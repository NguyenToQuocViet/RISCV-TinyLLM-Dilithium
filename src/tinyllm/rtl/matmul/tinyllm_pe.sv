// One multiply-accumulate cell and its result register. The enables come from the
// control stages of tinyllm_pe_branch, one per DSP pipeline register.
module tinyllm_pe (
    input  logic clk,
    input  logic signed [11:0] activation,
    input  logic signed [7:0] weight,
    input  logic load,            // AREG, BREG
    input  logic acc, first,      // OPMODEREG; acc also enables MREG
    input  logic update, cap,     // PREG; result register takes the old P
    output logic signed [29:0] result
);
    logic signed [47:0] p;
    always_ff @(posedge clk) if (cap) result <= $signed(p[29:0]);

    // Inference split the independently selected product and feedback
    // across DSPs. Bind the specified MAC and its feedback to one cell.
    DSP48E2 #(
        .AREG(1), .ACASCREG(1), .BREG(1), .BCASCREG(1),
        .MREG(1), .PREG(1), .OPMODEREG(1),
        .ADREG(0), .CREG(0), .DREG(0), .INMODEREG(0), .ALUMODEREG(0),
        .CARRYINREG(0), .CARRYINSELREG(0),
        .A_INPUT("DIRECT"), .B_INPUT("DIRECT"), .USE_MULT("MULTIPLY"), .USE_SIMD("ONE48")
    ) dsp (
        .CLK(clk), .A({{22{weight[7]}}, weight}), .B({{6{activation[11]}}, activation}), .P(p),
        .ACIN('0), .BCIN('0), .PCIN('0), .C('0), .D('0),
        .CARRYCASCIN(1'b0), .MULTSIGNIN(1'b0), .CARRYIN(1'b0), .CARRYINSEL(3'b0),
        .ALUMODE(4'b0), .INMODE(5'b0),
        .OPMODE({2'b00, 1'b0, !first, 1'b0, 1'b0, acc, 1'b0, acc}),
        .CEA2(load), .CEB2(load), .CEM(acc), .CECTRL(1'b1), .CEP(update),
        .CEA1(1'b0), .CEB1(1'b0), .CEAD(1'b0), .CEALUMODE(1'b0), .CEC(1'b0),
        .CECARRYIN(1'b0), .CED(1'b0), .CEINMODE(1'b0),
        .RSTA(1'b0), .RSTB(1'b0), .RSTC(1'b0), .RSTD(1'b0), .RSTM(1'b0),
        .RSTP(1'b0), .RSTCTRL(1'b0), .RSTALUMODE(1'b0), .RSTINMODE(1'b0), .RSTALLCARRYIN(1'b0),
        .ACOUT(), .BCOUT(), .PCOUT(), .CARRYCASCOUT(), .MULTSIGNOUT(), .CARRYOUT(),
        .OVERFLOW(), .UNDERFLOW(), .PATTERNDETECT(), .PATTERNBDETECT(), .XOROUT()
    );
endmodule
