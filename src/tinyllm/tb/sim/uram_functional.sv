// Cycle-level model of the UltraRAM configuration used by tinyllm_uram_tdp:
// depth cascade with optional output and cascade registers, no ECC, sleep or reset.
// The foundation RAM test also exercises the vendor model for this configuration.
`timescale 1ps/1ps
module URAM288 #(
    parameter string BWE_MODE_A = "PARITY_INTERLEAVED", BWE_MODE_B = "PARITY_INTERLEAVED",
    parameter string CASCADE_ORDER_A = "NONE", CASCADE_ORDER_B = "NONE",
    parameter string EN_ECC_RD_A = "FALSE", EN_ECC_WR_A = "FALSE",
    parameter string EN_ECC_RD_B = "FALSE", EN_ECC_WR_B = "FALSE",
    parameter string IREG_PRE_A = "FALSE", IREG_PRE_B = "FALSE",
    parameter string OREG_A = "FALSE", OREG_B = "FALSE",
    parameter string REG_CAS_A = "FALSE", REG_CAS_B = "FALSE",
    parameter logic [10:0] SELF_ADDR_A = 0, SELF_ADDR_B = 0,
    parameter logic [10:0] SELF_MASK_A = 11'h7ff, SELF_MASK_B = 11'h7ff,
    parameter int NUM_UNIQUE_SELF_ADDR_A = 1, NUM_UNIQUE_SELF_ADDR_B = 1, NUM_URAM_IN_MATRIX = 1
) (
    input logic CLK, SLEEP, EN_A, EN_B, RDB_WR_A, RDB_WR_B, RST_A, RST_B,
    input logic [22:0] ADDR_A, ADDR_B,
    input logic [8:0] BWE_A, BWE_B,
    input logic [71:0] DIN_A, DIN_B,
    output logic [71:0] DOUT_A, DOUT_B,
    output logic RDACCESS_A, RDACCESS_B,
    input logic CAS_IN_EN_A, CAS_IN_EN_B, CAS_IN_RDB_WR_A, CAS_IN_RDB_WR_B,
    input logic [22:0] CAS_IN_ADDR_A, CAS_IN_ADDR_B,
    input logic [8:0] CAS_IN_BWE_A, CAS_IN_BWE_B,
    input logic [71:0] CAS_IN_DIN_A, CAS_IN_DIN_B, CAS_IN_DOUT_A, CAS_IN_DOUT_B,
    input logic CAS_IN_RDACCESS_A, CAS_IN_RDACCESS_B,
    input logic CAS_IN_DBITERR_A, CAS_IN_DBITERR_B, CAS_IN_SBITERR_A, CAS_IN_SBITERR_B,
    output logic CAS_OUT_EN_A, CAS_OUT_EN_B, CAS_OUT_RDB_WR_A, CAS_OUT_RDB_WR_B,
    output logic [22:0] CAS_OUT_ADDR_A, CAS_OUT_ADDR_B,
    output logic [8:0] CAS_OUT_BWE_A, CAS_OUT_BWE_B,
    output logic [71:0] CAS_OUT_DIN_A, CAS_OUT_DIN_B, CAS_OUT_DOUT_A, CAS_OUT_DOUT_B,
    output logic CAS_OUT_RDACCESS_A, CAS_OUT_RDACCESS_B,
    output logic CAS_OUT_DBITERR_A, CAS_OUT_DBITERR_B, CAS_OUT_SBITERR_A, CAS_OUT_SBITERR_B,
    input logic OREG_CE_A, OREG_CE_B, OREG_ECC_CE_A, OREG_ECC_CE_B,
    input logic INJECT_DBITERR_A, INJECT_DBITERR_B, INJECT_SBITERR_A, INJECT_SBITERR_B,
    output logic DBITERR_A, DBITERR_B, SBITERR_A, SBITERR_B
);
    localparam bit HEAD = CASCADE_ORDER_A == "NONE" || CASCADE_ORDER_A == "FIRST";
    localparam bit OREG = OREG_A == "TRUE", CAS_REG = REG_CAS_A == "TRUE";
    typedef struct packed {
        logic en, wr;
        logic [22:0] addr;
        logic [8:0] bwe;
        logic [71:0] din;
    } req_t;
    logic [71:0] mem[4096];
    req_t a, b;
    logic hit_a, hit_b, up_valid_a, up_valid_b, own_valid_a, own_valid_b;
    logic [71:0] up_a, up_b, own_a, own_b;

    assign {DBITERR_A,DBITERR_B,SBITERR_A,SBITERR_B,CAS_OUT_DBITERR_A,CAS_OUT_DBITERR_B,
            CAS_OUT_SBITERR_A,CAS_OUT_SBITERR_B} = '0;

    initial begin
        assert (BWE_MODE_A == "PARITY_INDEPENDENT" && BWE_MODE_B == "PARITY_INDEPENDENT" &&
                EN_ECC_RD_A == "FALSE" && EN_ECC_RD_B == "FALSE" &&
                EN_ECC_WR_A == "FALSE" && EN_ECC_WR_B == "FALSE" &&
                IREG_PRE_A == "FALSE" && IREG_PRE_B == "FALSE" && OREG_A == OREG_B &&
                REG_CAS_A == REG_CAS_B && CASCADE_ORDER_A == CASCADE_ORDER_B &&
                SELF_ADDR_A == SELF_ADDR_B && SELF_MASK_A == SELF_MASK_B &&
                !(HEAD && CAS_REG)) else $fatal(1, "UltraRAM configuration");
    end

    if (HEAD) begin : g_fabric
        assign a = {EN_A,RDB_WR_A,ADDR_A,BWE_A,DIN_A};
        assign b = {EN_B,RDB_WR_B,ADDR_B,BWE_B,DIN_B};
        assign {up_valid_a,up_valid_b,up_a,up_b} = '0;
    end else if (CAS_REG) begin : g_registered
        always_ff @(posedge CLK) begin
            a.en <= CAS_IN_EN_A;
            b.en <= CAS_IN_EN_B;
            if (CAS_IN_EN_A)
                {a.wr,a.addr,a.bwe,a.din} <= {CAS_IN_RDB_WR_A,CAS_IN_ADDR_A,CAS_IN_BWE_A,CAS_IN_DIN_A};
            if (CAS_IN_EN_B)
                {b.wr,b.addr,b.bwe,b.din} <= {CAS_IN_RDB_WR_B,CAS_IN_ADDR_B,CAS_IN_BWE_B,CAS_IN_DIN_B};
            up_valid_a <= CAS_IN_RDACCESS_A;
            up_valid_b <= CAS_IN_RDACCESS_B;
            if (CAS_IN_RDACCESS_A) up_a <= CAS_IN_DOUT_A;
            if (CAS_IN_RDACCESS_B) up_b <= CAS_IN_DOUT_B;
        end
    end else begin : g_through
        // Idle cascades carry zeros, which keeps long simulations fast.
        always_comb begin
            a = '0;
            b = '0;
            if (CAS_IN_EN_A) a = {1'b1,CAS_IN_RDB_WR_A,CAS_IN_ADDR_A,CAS_IN_BWE_A,CAS_IN_DIN_A};
            if (CAS_IN_EN_B) b = {1'b1,CAS_IN_RDB_WR_B,CAS_IN_ADDR_B,CAS_IN_BWE_B,CAS_IN_DIN_B};
        end
        assign {up_valid_a,up_a} = {CAS_IN_RDACCESS_A,CAS_IN_DOUT_A};
        assign {up_valid_b,up_b} = {CAS_IN_RDACCESS_B,CAS_IN_DOUT_B};
    end
    assign {CAS_OUT_EN_A,CAS_OUT_RDB_WR_A,CAS_OUT_ADDR_A,CAS_OUT_BWE_A,CAS_OUT_DIN_A} = a;
    assign {CAS_OUT_EN_B,CAS_OUT_RDB_WR_B,CAS_OUT_ADDR_B,CAS_OUT_BWE_B,CAS_OUT_DIN_B} = b;
    assign hit_a = a.en && ((a.addr[22:12] ^ SELF_ADDR_A) & ~SELF_MASK_A) == 0;
    assign hit_b = b.en && ((b.addr[22:12] ^ SELF_ADDR_B) & ~SELF_MASK_B) == 0;

    // Port A completes before port B within one cycle.
    logic [71:0] lat_a, lat_b;
    logic lat_valid_a, lat_valid_b;
    always_ff @(posedge CLK) begin
        if (EN_A || EN_B || CAS_IN_EN_A || CAS_IN_EN_B)
            assert (!SLEEP && !RST_A && !RST_B && !INJECT_DBITERR_A && !INJECT_DBITERR_B &&
                    !INJECT_SBITERR_A && !INJECT_SBITERR_B && !CAS_IN_DBITERR_A && !CAS_IN_DBITERR_B &&
                    !CAS_IN_SBITERR_A && !CAS_IN_SBITERR_B)
                else $fatal(1, "UltraRAM unsupported port input");
        lat_valid_a <= hit_a && !a.wr;
        lat_valid_b <= hit_b && !b.wr;
        if (hit_a) begin
            if (a.wr) begin
                for (int i = 0; i < 9; ++i)
                    if (a.bwe[i]) mem[a.addr[11:0]][8*i+:8] <= a.din[8*i+:8];
            end else lat_a <= mem[a.addr[11:0]];
        end
        if (hit_b) begin
            if (b.wr) begin
                for (int i = 0; i < 9; ++i)
                    if (b.bwe[i]) mem[b.addr[11:0]][8*i+:8] <= b.din[8*i+:8];
            end else begin
                lat_b <= mem[b.addr[11:0]];
                if (hit_a && a.wr && a.addr[11:0] == b.addr[11:0])
                    for (int i = 0; i < 9; ++i)
                        if (a.bwe[i]) lat_b[8*i+:8] <= a.din[8*i+:8];
            end
        end
    end
    if (OREG) begin : g_oreg
        always_ff @(posedge CLK) begin
            own_valid_a <= lat_valid_a;
            own_valid_b <= lat_valid_b;
            if (lat_valid_a) own_a <= lat_a;
            if (lat_valid_b) own_b <= lat_b;
        end
    end else begin : g_latch
        assign {own_valid_a,own_a,own_valid_b,own_b} = {lat_valid_a,lat_a,lat_valid_b,lat_b};
    end
    // Data without RDACCESS is not used by the design.
    assign {RDACCESS_A,RDACCESS_B} = {own_valid_a || up_valid_a,own_valid_b || up_valid_b};
    assign DOUT_A = own_valid_a ? own_a : up_valid_a ? up_a : '0;
    assign DOUT_B = own_valid_b ? own_b : up_valid_b ? up_b : '0;
    assign {CAS_OUT_RDACCESS_A,CAS_OUT_DOUT_A} = {RDACCESS_A,DOUT_A};
    assign {CAS_OUT_RDACCESS_B,CAS_OUT_DOUT_B} = {RDACCESS_B,DOUT_B};
endmodule
