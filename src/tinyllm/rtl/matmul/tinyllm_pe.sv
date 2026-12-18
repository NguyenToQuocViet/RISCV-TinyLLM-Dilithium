module tinyllm_pe (
    input  logic clk, rst_n, kill,
    input  logic row_en,
    input  logic signed [11:0] activation,
    input  logic signed [7:0] weight,
    input  logic acc, first, cap,
    input  logic drain_shift,
    input  logic signed [29:0] drain_next,
    output logic signed [29:0] drain_data,
    output logic cap_valid
);
    logic advance, update_p;
    logic acc_a, first_a, cap_a, cap_m;
    logic valid_a, valid_m;
    logic signed [47:0] p;

    assign advance = rst_n && !kill && row_en;
    assign update_p = advance && valid_m;
    assign cap_valid = update_p && cap_m;

    // AREG/BREG take the operands with acc_a/first_a. OPMODEREG and
    // MREG sample the next edge. At the PREG edge, capture still sees old P.
    always_ff @(posedge clk) begin
        if (advance) {acc_a, first_a, cap_a, cap_m} <= {acc, first, cap, cap_a};
        if (!rst_n || kill) begin
            valid_a <= 1'b0;
            valid_m <= 1'b0;
        end else if (row_en) begin
            valid_a <= 1'b1;
            valid_m <= valid_a;
        end

        if (cap_valid) drain_data <= $signed(p[29:0]);
        else if (advance && drain_shift) drain_data <= drain_next;
    end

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
        .OPMODE({2'b00, 1'b0, !first_a, 1'b0, 1'b0, acc_a, 1'b0, acc_a}),
        .CEA2(advance), .CEB2(advance), .CEM(advance), .CECTRL(advance), .CEP(update_p),
        .CEA1(1'b0), .CEB1(1'b0), .CEAD(1'b0), .CEALUMODE(1'b0), .CEC(1'b0),
        .CECARRYIN(1'b0), .CED(1'b0), .CEINMODE(1'b0),
        .RSTA(1'b0), .RSTB(1'b0), .RSTC(1'b0), .RSTD(1'b0), .RSTM(1'b0),
        .RSTP(1'b0), .RSTCTRL(1'b0), .RSTALUMODE(1'b0), .RSTINMODE(1'b0), .RSTALLCARRYIN(1'b0),
        .ACOUT(), .BCOUT(), .PCOUT(), .CARRYCASCOUT(), .MULTSIGNOUT(), .CARRYOUT(),
        .OVERFLOW(), .UNDERFLOW(), .PATTERNDETECT(), .PATTERNBDETECT(), .XOROUT()
    );
endmodule
