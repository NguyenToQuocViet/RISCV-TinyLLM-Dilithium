// Depth cascade made from the byte-write UltraRAM used in the foundation.
module tinyllm_uram_bank #(
    parameter int SLICES = 1, DEPTH_BANKS = 10, LAT = 1,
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
    logic [DEPTH_BANKS-1:0][1:0] selected;
    logic [DEPTH_BANKS-1:0][1:0][SLICES*64-1:0] bank_data;
    for (genvar depth = 0; depth < DEPTH_BANKS; ++depth) begin : g_depth
        logic [1:0] en;
        logic [SLICES-1:0][1:0] row_valid;
        for (genvar port_id = 0; port_id < 2; ++port_id)
            assign en[port_id] = req_valid[port_id] && (addr[port_id] >> 12) == AW'(depth);
        for (genvar slice = 0; slice < SLICES; ++slice) begin : g_slice
            logic [1:0][63:0] data;
            tinyllm_uram_tdp #(.LAT(LAT)) ram (
                .clk, .rst_n, .kill, .req_valid(en), .wr, .addr({addr[1][11:0],addr[0][11:0]}),
                .wr_mask({wr_mask[1][8*slice+:8],wr_mask[0][8*slice+:8]}),
                .wr_data({wr_data[1][64*slice+:64],wr_data[0][64*slice+:64]}),
                .out_valid(row_valid[slice]), .out_data(data)
            );
            for (genvar port_id = 0; port_id < 2; ++port_id)
                assign bank_data[depth][port_id][64*slice+:64] = data[port_id];
        end
        assign selected[depth] = row_valid[0];
    end
    always_comb begin
        out_valid = '0;
        out_data = '0;
        for (int depth = 0; depth < DEPTH_BANKS; ++depth)
            for (int port_id = 0; port_id < 2; ++port_id)
                if (selected[depth][port_id]) begin
                    out_valid[port_id] = 1'b1;
                    out_data[port_id] |= bank_data[depth][port_id];
                end
    end
endmodule
