// The final eight bits of a W lane occupy the low bits of its fifteenth
// 1024x36 block. Inference reduces this block to RAMB18E2 on the U200.
module tinyllm_weight_tail #(
    parameter int LAT = 1
) (
    input logic clk, rst_n, kill,
    input logic wr_valid, rd_valid,
    input logic [9:0] wr_addr, rd_addr,
    input logic [7:0] wr_data,
    output logic out_valid,
    output logic [7:0] out_data
);
    logic rd_pending, read_en, write_en;
    logic [31:0] read_word;
    assign read_en = rst_n && !kill && rd_valid;
    assign write_en = rst_n && !kill && wr_valid;

    RAMB36E2 #(
        .CLOCK_DOMAINS("COMMON"), .DOA_REG(0), .DOB_REG(LAT > 1 ? 1 : 0),
        .READ_WIDTH_A(36), .READ_WIDTH_B(36), .WRITE_WIDTH_A(36), .WRITE_WIDTH_B(36),
        .WRITE_MODE_A("READ_FIRST"), .WRITE_MODE_B("WRITE_FIRST"),
        .EN_ECC_READ("FALSE"), .EN_ECC_WRITE("FALSE"), .EN_ECC_PIPE("FALSE")
    ) ram (
        .CLKARDCLK(clk), .CLKBWRCLK(clk),
        .ADDRARDADDR({wr_addr,5'b11111}), .ADDRBWRADDR({rd_addr,5'b11111}),
        .ADDRENA(1'b1), .ADDRENB(1'b1), .ENARDEN(write_en), .ENBWREN(read_en),
        .WEA({4{write_en}}), .WEBWE(8'b0),
        .DINADIN({24'b0,wr_data}), .DINPADINP(4'b0), .DINBDIN(32'b0), .DINPBDINP(4'b0),
        .DOUTADOUT(), .DOUTBDOUT(read_word), .DOUTPADOUTP(), .DOUTPBDOUTP(),
        .CASDIMUXA(1'b0), .CASDIMUXB(1'b0), .CASDINA(32'b0), .CASDINB(32'b0),
        .CASDINPA(4'b0), .CASDINPB(4'b0), .CASDOMUXA(1'b0), .CASDOMUXB(1'b0),
        .CASDOMUXEN_A(1'b1), .CASDOMUXEN_B(1'b1),
        .CASDOUTA(), .CASDOUTB(), .CASDOUTPA(), .CASDOUTPB(),
        .CASINDBITERR(1'b0), .CASINSBITERR(1'b0), .CASOUTDBITERR(), .CASOUTSBITERR(),
        .CASOREGIMUXA(1'b0), .CASOREGIMUXB(1'b0), .CASOREGIMUXEN_A(1'b1), .CASOREGIMUXEN_B(1'b1),
        .ECCPARITY(), .ECCPIPECE(1'b1), .INJECTDBITERR(1'b0), .INJECTSBITERR(1'b0),
        .DBITERR(), .SBITERR(), .RDADDRECC(), .SLEEP(1'b0),
        .REGCEAREGCE(1'b1), .REGCEB(rd_pending), .RSTRAMARSTRAM(1'b0), .RSTRAMB(1'b0),
        .RSTREGARSTREG(1'b0), .RSTREGB(1'b0)
    );
    logic word_valid;
    always_ff @(posedge clk) rd_pending <= read_en;
    if (LAT > 1) begin : g_output_register
        always_ff @(posedge clk) word_valid <= rst_n && !kill && rd_pending;
    end else begin : g_latch
        assign word_valid = rd_pending;
    end
    tinyllm_pipe #(.WIDTH(8), .LAT(LAT > 1 ? LAT-2 : 0)) output_pipe (
        .clk, .rst_n, .kill, .in_valid(word_valid), .in_data(read_word[7:0]), .out_valid, .out_data
    );
endmodule
