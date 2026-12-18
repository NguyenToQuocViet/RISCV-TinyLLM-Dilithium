// Cycle-level model of the UltraRAM configuration used by tinyllm_uram_tdp.
// The foundation RAM test also exercises the vendor model for this configuration.
`timescale 1ps/1ps
module URAM288_BASE #(
    parameter string BWE_MODE_A = "PARITY_INDEPENDENT", BWE_MODE_B = "PARITY_INDEPENDENT",
    parameter string EN_ECC_RD_A = "FALSE", EN_ECC_WR_A = "FALSE",
    parameter string EN_ECC_RD_B = "FALSE", EN_ECC_WR_B = "FALSE",
    parameter string IREG_PRE_A = "FALSE", IREG_PRE_B = "FALSE",
    parameter string OREG_A = "FALSE", OREG_B = "FALSE"
) (
    input logic CLK, SLEEP, EN_A, EN_B, RDB_WR_A, RDB_WR_B, RST_A, RST_B,
    input logic [22:0] ADDR_A, ADDR_B,
    input logic [8:0] BWE_A, BWE_B,
    input logic [71:0] DIN_A, DIN_B,
    output logic [71:0] DOUT_A, DOUT_B,
    input logic OREG_CE_A, OREG_CE_B, OREG_ECC_CE_A, OREG_ECC_CE_B,
    input logic INJECT_DBITERR_A, INJECT_DBITERR_B, INJECT_SBITERR_A, INJECT_SBITERR_B,
    output logic DBITERR_A, DBITERR_B, SBITERR_A, SBITERR_B
);
    logic [71:0] mem[4096];
    logic [71:0] after_a;
    logic [11:0] a, b;
    assign a = ADDR_A[11:0];
    assign b = ADDR_B[11:0];
    assign {DBITERR_A,DBITERR_B,SBITERR_A,SBITERR_B} = '0;

    initial begin
        assert (BWE_MODE_A == "PARITY_INDEPENDENT" && BWE_MODE_B == "PARITY_INDEPENDENT" &&
                EN_ECC_RD_A == "FALSE" && EN_ECC_RD_B == "FALSE" &&
                EN_ECC_WR_A == "FALSE" && EN_ECC_WR_B == "FALSE" &&
                IREG_PRE_A == "FALSE" && IREG_PRE_B == "FALSE" &&
                OREG_A == "FALSE" && OREG_B == "FALSE") else $fatal(1, "UltraRAM configuration");
    end

    always_comb begin
        after_a = mem[b];
        if (EN_A && RDB_WR_A && a == b)
            for (int i = 0; i < 9; ++i)
                if (BWE_A[i]) after_a[8*i+:8] = DIN_A[8*i+:8];
    end

    always_ff @(posedge CLK) begin
        if (EN_A || EN_B)
            assert (!SLEEP && !RST_A && !RST_B && !OREG_CE_A && !OREG_CE_B &&
                    !OREG_ECC_CE_A && !OREG_ECC_CE_B && !INJECT_DBITERR_A && !INJECT_DBITERR_B &&
                    !INJECT_SBITERR_A && !INJECT_SBITERR_B && ADDR_A[22:12] == 0 && ADDR_B[22:12] == 0)
                else $fatal(1, "UltraRAM unsupported port input");
        if (EN_A) begin
            if (RDB_WR_A) begin
                for (int i = 0; i < 9; ++i)
                    if (BWE_A[i]) mem[a][8*i+:8] <= DIN_A[8*i+:8];
            end else DOUT_A <= mem[a];
        end
        if (EN_B) begin
            if (RDB_WR_B) begin
                for (int i = 0; i < 9; ++i)
                    if (BWE_B[i]) mem[b][8*i+:8] <= DIN_B[8*i+:8];
            end else DOUT_B <= after_a;
        end
    end
endmodule
