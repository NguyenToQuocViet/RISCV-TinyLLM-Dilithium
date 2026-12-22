// One 4096-word UltraRAM block of a depth cascade, two byte-masked ports.
// The first block takes the fabric request; the others take it from the block below.
module tinyllm_uram_tdp #(
    parameter int INDEX = 0, BLOCKS = 1,
    parameter bit OREG = 0, CAS_REG = 0
) (
    input  logic clk,
    input  logic [1:0] en, wr,
    input  logic [1:0][22:0] addr,
    input  logic [1:0][7:0] wr_mask,
    input  logic [1:0][63:0] wr_data,
    input  logic [1:0][105:0] cas_req_in,
    output logic [1:0][105:0] cas_req_out,
    input  logic [1:0][72:0] cas_rd_in,
    output logic [1:0][72:0] cas_rd_out,
    output logic [1:0][63:0] out_data
);
    localparam logic [47:0] ORDER = BLOCKS == 1 ? "NONE" : INDEX == 0 ? "FIRST" :
                                    INDEX == BLOCKS-1 ? "LAST" : "MIDDLE";
    localparam logic [39:0] OREG_S = OREG ? "TRUE" : "FALSE";
    localparam logic [39:0] CAS_REG_S = CAS_REG ? "TRUE" : "FALSE";
    localparam logic [10:0] SELF_MASK = BLOCKS == 1 ? 11'h7ff : 11'h7ff << $clog2(BLOCKS);
    logic [1:0][71:0] rd_word;
    assign out_data = {rd_word[1][63:0],rd_word[0][63:0]};

    // Vivado inferred READ_FIRST BRAM for the masked TDP description.
    // Select NO_CHANGE UltraRAM with a dedicated write enable for each byte.
    URAM288 #(
        .BWE_MODE_A("PARITY_INDEPENDENT"), .BWE_MODE_B("PARITY_INDEPENDENT"),
        .CASCADE_ORDER_A(ORDER), .CASCADE_ORDER_B(ORDER),
        .REG_CAS_A(CAS_REG_S), .REG_CAS_B(CAS_REG_S), .OREG_A(OREG_S), .OREG_B(OREG_S),
        .SELF_ADDR_A(11'(INDEX)), .SELF_ADDR_B(11'(INDEX)),
        .SELF_MASK_A(SELF_MASK), .SELF_MASK_B(SELF_MASK),
        .NUM_UNIQUE_SELF_ADDR_A(BLOCKS), .NUM_UNIQUE_SELF_ADDR_B(BLOCKS), .NUM_URAM_IN_MATRIX(BLOCKS)
    ) mem (
        .CLK(clk), .SLEEP(1'b0), .EN_A(en[0]), .EN_B(en[1]),
        .RDB_WR_A(wr[0]), .RDB_WR_B(wr[1]), .RST_A(1'b0), .RST_B(1'b0),
        .ADDR_A(addr[0]), .ADDR_B(addr[1]),
        .BWE_A({1'b0, wr_mask[0]}), .BWE_B({1'b0, wr_mask[1]}),
        .DIN_A({8'b0, wr_data[0]}), .DIN_B({8'b0, wr_data[1]}),
        .DOUT_A(rd_word[0]), .DOUT_B(rd_word[1]),
        .OREG_CE_A(1'b1), .OREG_CE_B(1'b1), .OREG_ECC_CE_A(1'b1), .OREG_ECC_CE_B(1'b1),
        .INJECT_DBITERR_A(1'b0), .INJECT_DBITERR_B(1'b0),
        .INJECT_SBITERR_A(1'b0), .INJECT_SBITERR_B(1'b0),
        .CAS_IN_EN_A(cas_req_in[0][105]), .CAS_IN_EN_B(cas_req_in[1][105]),
        .CAS_IN_RDB_WR_A(cas_req_in[0][104]), .CAS_IN_RDB_WR_B(cas_req_in[1][104]),
        .CAS_IN_ADDR_A(cas_req_in[0][103:81]), .CAS_IN_ADDR_B(cas_req_in[1][103:81]),
        .CAS_IN_BWE_A(cas_req_in[0][80:72]), .CAS_IN_BWE_B(cas_req_in[1][80:72]),
        .CAS_IN_DIN_A(cas_req_in[0][71:0]), .CAS_IN_DIN_B(cas_req_in[1][71:0]),
        .CAS_OUT_EN_A(cas_req_out[0][105]), .CAS_OUT_EN_B(cas_req_out[1][105]),
        .CAS_OUT_RDB_WR_A(cas_req_out[0][104]), .CAS_OUT_RDB_WR_B(cas_req_out[1][104]),
        .CAS_OUT_ADDR_A(cas_req_out[0][103:81]), .CAS_OUT_ADDR_B(cas_req_out[1][103:81]),
        .CAS_OUT_BWE_A(cas_req_out[0][80:72]), .CAS_OUT_BWE_B(cas_req_out[1][80:72]),
        .CAS_OUT_DIN_A(cas_req_out[0][71:0]), .CAS_OUT_DIN_B(cas_req_out[1][71:0]),
        .CAS_IN_RDACCESS_A(cas_rd_in[0][72]), .CAS_IN_RDACCESS_B(cas_rd_in[1][72]),
        .CAS_IN_DOUT_A(cas_rd_in[0][71:0]), .CAS_IN_DOUT_B(cas_rd_in[1][71:0]),
        .CAS_OUT_RDACCESS_A(cas_rd_out[0][72]), .CAS_OUT_RDACCESS_B(cas_rd_out[1][72]),
        .CAS_OUT_DOUT_A(cas_rd_out[0][71:0]), .CAS_OUT_DOUT_B(cas_rd_out[1][71:0]),
        .CAS_IN_DBITERR_A(1'b0), .CAS_IN_DBITERR_B(1'b0),
        .CAS_IN_SBITERR_A(1'b0), .CAS_IN_SBITERR_B(1'b0),
        .CAS_OUT_DBITERR_A(), .CAS_OUT_DBITERR_B(), .CAS_OUT_SBITERR_A(), .CAS_OUT_SBITERR_B(),
        .RDACCESS_A(), .RDACCESS_B(), .DBITERR_A(), .DBITERR_B(), .SBITERR_A(), .SBITERR_B()
    );
endmodule
