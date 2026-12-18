// Functional model of the DSP48E2 configuration bound in tinyllm_pe.
// The PE unit test also exercises the same RTL with AMD's functional library.
`timescale 1ps/1ps
module DSP48E2 #(
    parameter int AREG=1, ACASCREG=1, BREG=1, BCASCREG=1, MREG=1, PREG=1, OPMODEREG=1,
    parameter int ADREG=0, CREG=0, DREG=0, INMODEREG=0, ALUMODEREG=0, CARRYINREG=0, CARRYINSELREG=0,
    parameter string A_INPUT="DIRECT", B_INPUT="DIRECT", USE_MULT="MULTIPLY", USE_SIMD="ONE48"
) (
    input logic CLK,
    input logic [29:0] A, ACIN,
    input logic [17:0] B, BCIN,
    input logic [47:0] PCIN, C,
    input logic [26:0] D,
    input logic CARRYCASCIN, MULTSIGNIN, CARRYIN,
    input logic [2:0] CARRYINSEL,
    input logic [3:0] ALUMODE,
    input logic [4:0] INMODE,
    input logic [8:0] OPMODE,
    input logic CEA2, CEB2, CEM, CECTRL, CEP,
    input logic CEA1, CEB1, CEAD, CEALUMODE, CEC, CECARRYIN, CED, CEINMODE,
    input logic RSTA, RSTB, RSTC, RSTD, RSTM, RSTP, RSTCTRL, RSTALUMODE, RSTINMODE, RSTALLCARRYIN,
    output logic [47:0] P, PCOUT,
    output logic [29:0] ACOUT,
    output logic [17:0] BCOUT,
    output logic CARRYCASCOUT, MULTSIGNOUT, OVERFLOW, UNDERFLOW, PATTERNDETECT, PATTERNBDETECT,
    output logic [3:0] CARRYOUT,
    output logic [7:0] XOROUT
);
    logic signed [26:0] a_reg;
    logic signed [17:0] b_reg;
    logic signed [44:0] m_reg;
    logic [8:0] control;

    initial assert (AREG == 1 && ACASCREG == 1 && BREG == 1 && BCASCREG == 1 &&
        MREG == 1 && PREG == 1 && OPMODEREG == 1 && ADREG == 0 && CREG == 0 &&
        DREG == 0 && INMODEREG == 0 && ALUMODEREG == 0 && CARRYINREG == 0 &&
        CARRYINSELREG == 0 && A_INPUT == "DIRECT" && B_INPUT == "DIRECT" &&
        USE_MULT == "MULTIPLY" && USE_SIMD == "ONE48")
        else $fatal(1, "DSP MAC functional model configuration");

    always_ff @(posedge CLK) begin
        assert ({ACIN,BCIN,PCIN,C,D,CARRYCASCIN,MULTSIGNIN,CARRYIN,CARRYINSEL,ALUMODE,INMODE,
                 CEA1,CEB1,CEAD,CEALUMODE,CEC,CECARRYIN,CED,CEINMODE,
                 RSTA,RSTB,RSTC,RSTD,RSTM,RSTP,RSTCTRL,RSTALUMODE,RSTINMODE,RSTALLCARRYIN} == '0)
            else $fatal(1, "DSP MAC functional model received an unsupported control");
        if (CECTRL)
            assert ((OPMODE & 9'b111011010) == 0 && OPMODE[0] == OPMODE[2])
                else $fatal(1, "DSP MAC functional model OPMODE");
        if (CEA2) a_reg <= $signed(A[26:0]);
        if (CEB2) b_reg <= $signed(B);
        if (CEM) m_reg <= a_reg * b_reg;
        if (CECTRL) control <= OPMODE;
        if (CEP) P <= (control[5] ? P : 48'b0) + (control[0] ? 48'(m_reg) : 48'b0);
    end
    assign {PCOUT,ACOUT,BCOUT,CARRYCASCOUT,MULTSIGNOUT,OVERFLOW,UNDERFLOW,
            PATTERNDETECT,PATTERNBDETECT,CARRYOUT,XOROUT} = '0;
endmodule
