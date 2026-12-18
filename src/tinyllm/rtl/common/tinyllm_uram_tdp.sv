// One 4096-word UltraRAM with two independently byte-masked ports.
module tinyllm_uram_tdp #(
    parameter int LAT = 1
) (
    input  logic clk, rst_n, kill,
    input  logic [1:0] req_valid, wr,
    input  logic [1:0][11:0] addr,
    input  logic [1:0][7:0] wr_mask,
    input  logic [1:0][63:0] wr_data,
    output logic [1:0] out_valid,
    output logic [1:0][63:0] out_data
);
    logic [1:0] en, pending;
    logic [1:0][71:0] rd_word;
    assign en = req_valid & {2{rst_n && !kill}};

    // Vivado inferred READ_FIRST BRAM for the masked TDP description.
    // Select NO_CHANGE UltraRAM with a dedicated write enable for each byte.
    URAM288_BASE #(
        .BWE_MODE_A("PARITY_INDEPENDENT"), .BWE_MODE_B("PARITY_INDEPENDENT"),
        .EN_ECC_RD_A("FALSE"), .EN_ECC_RD_B("FALSE"),
        .EN_ECC_WR_A("FALSE"), .EN_ECC_WR_B("FALSE"),
        .IREG_PRE_A("FALSE"), .IREG_PRE_B("FALSE"), .OREG_A("FALSE"), .OREG_B("FALSE")
    ) mem (
        .CLK(clk), .SLEEP(1'b0), .EN_A(en[0]), .EN_B(en[1]),
        .RDB_WR_A(wr[0]), .RDB_WR_B(wr[1]), .RST_A(1'b0), .RST_B(1'b0),
        .ADDR_A({11'b0, addr[0]}), .ADDR_B({11'b0, addr[1]}),
        .BWE_A({1'b0, wr_mask[0]}), .BWE_B({1'b0, wr_mask[1]}),
        .DIN_A({8'b0, wr_data[0]}), .DIN_B({8'b0, wr_data[1]}),
        .DOUT_A(rd_word[0]), .DOUT_B(rd_word[1]),
        .OREG_CE_A(1'b0), .OREG_CE_B(1'b0), .OREG_ECC_CE_A(1'b0), .OREG_ECC_CE_B(1'b0),
        .INJECT_DBITERR_A(1'b0), .INJECT_DBITERR_B(1'b0),
        .INJECT_SBITERR_A(1'b0), .INJECT_SBITERR_B(1'b0),
        .DBITERR_A(), .DBITERR_B(), .SBITERR_A(), .SBITERR_B()
    );

    always_ff @(posedge clk) pending <= en & ~wr;
    for (genvar port_id = 0; port_id < 2; ++port_id) begin : g_port
        tinyllm_pipe #(.WIDTH(64), .LAT(LAT-1)) output_pipe (
            .clk, .rst_n, .kill, .in_valid(pending[port_id]), .in_data(rd_word[port_id][63:0]),
            .out_valid(out_valid[port_id]), .out_data(out_data[port_id])
        );
    end
endmodule
