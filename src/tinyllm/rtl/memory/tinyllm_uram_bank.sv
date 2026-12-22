// Byte-writable dual-port memory built from UltraRAM depth cascades.
// A cascade carries requests and read data on its dedicated wires, so depth costs
// no fabric multiplexer. LAT 1 reads the array directly, LAT 2 adds the output
// register, and each further cycle registers the cascade once.
module tinyllm_uram_bank #(
    parameter int SLICES = 1, DEPTH_BANKS = 10, LAT = 1,
    // Set when a write always has at least one mask bit in every slice.
    parameter bit WRITE_ALWAYS = 0,
    localparam int AW = 12 + $clog2(DEPTH_BANKS)
) (
    input logic clk, rst_n, kill,
    input logic [1:0] req_valid, wr,
    input logic [1:0][AW-1:0] addr,
    input logic [1:0][SLICES*8-1:0] wr_mask,
    input logic [1:0][SLICES*64-1:0] wr_data,
    output logic [1:0] out_valid,
    output logic [1:0][SLICES*64-1:0] out_data
);
    localparam bit OREG = LAT > 1;
    localparam int CAS_REGS = LAT-2 < 0 ? 0 : LAT-2 < DEPTH_BANKS-1 ? LAT-2 : DEPTH_BANKS-1;
    localparam int EXTRA = LAT - 1 - int'(OREG) - CAS_REGS;

    logic [1:0] accept, read_valid;
    logic [1:0][SLICES*64-1:0] read_data;
    logic [DEPTH_BANKS:0][SLICES-1:0][1:0][105:0] cas_req;
    logic [DEPTH_BANKS:0][SLICES-1:0][1:0][72:0] cas_rd;
    assign accept = req_valid & {2{rst_n && !kill}};
    assign cas_req[0] = '0;
    assign cas_rd[0] = '0;

    for (genvar depth = 0; depth < DEPTH_BANKS; ++depth) begin : g_depth
        localparam bit CAS_REG = depth > 0 &&
            depth*(CAS_REGS+1)/DEPTH_BANKS != (depth-1)*(CAS_REGS+1)/DEPTH_BANKS;
        for (genvar slice = 0; slice < SLICES; ++slice) begin : g_slice
            logic [1:0] en;
            logic [1:0][22:0] block_addr;
            logic [1:0][7:0] mask;
            logic [1:0][63:0] din, dout;
            for (genvar p = 0; p < 2; ++p) begin : g_port
                if (depth == 0) begin : g_first
                    assign mask[p] = wr_mask[p][8*slice+:8];
                    assign din[p] = wr_data[p][64*slice+:64];
                    assign block_addr[p] = 23'(addr[p]);
                    assign en[p] = accept[p] && (WRITE_ALWAYS || !wr[p] || |mask[p]);
                end else begin : g_next
                    assign mask[p] = '0;
                    assign din[p] = '0;
                    assign block_addr[p] = '0;
                    assign en[p] = 1'b0;
                end
                if (depth == DEPTH_BANKS-1) assign read_data[p][64*slice+:64] = dout[p];
            end
            tinyllm_uram_tdp #(.INDEX(depth), .BLOCKS(DEPTH_BANKS), .OREG(OREG), .CAS_REG(CAS_REG)) ram (
                .clk, .en, .wr(depth == 0 ? wr : 2'b0), .addr(block_addr), .wr_mask(mask), .wr_data(din),
                .cas_req_in(cas_req[depth][slice]), .cas_req_out(cas_req[depth+1][slice]),
                .cas_rd_in(cas_rd[depth][slice]), .cas_rd_out(cas_rd[depth+1][slice]), .out_data(dout)
            );
        end
    end
    for (genvar p = 0; p < 2; ++p) begin : g_output
        tinyllm_pipe #(.LAT(LAT-EXTRA)) valid_pipe (
            .clk, .rst_n, .kill, .in_valid(accept[p] && !wr[p]), .in_data(1'b0),
            .out_valid(read_valid[p]), .out_data()
        );
        tinyllm_pipe #(.WIDTH(SLICES*64), .LAT(EXTRA)) output_pipe (
            .clk, .rst_n, .kill, .in_valid(read_valid[p]), .in_data(read_data[p]),
            .out_valid(out_valid[p]), .out_data(out_data[p])
        );
    end
endmodule
