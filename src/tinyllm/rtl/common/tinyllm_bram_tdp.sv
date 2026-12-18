module tinyllm_bram_tdp #(
    parameter int WIDTH = 36,
    parameter int DEPTH = 1024,
    localparam int AW = DEPTH > 1 ? $clog2(DEPTH) : 1
) (
    input  logic clk, rst_n, kill,
    input  logic [1:0] req_valid, wr,
    input  logic [1:0][AW-1:0] addr,
    input  logic [1:0][WIDTH-1:0] wr_data,
    output logic [1:0] out_valid,
    output logic [1:0][WIDTH-1:0] out_data
);
    (* ram_style = "block" *) logic [WIDTH-1:0] mem [DEPTH];
    logic [1:0] pending;
    for (genvar port_id = 0; port_id < 2; ++port_id) begin : g_port
        always @(posedge clk) begin
            if (rst_n && !kill && req_valid[port_id]) begin
                if (wr[port_id]) mem[addr[port_id]] <= wr_data[port_id];
                else out_data[port_id] <= mem[addr[port_id]];
            end
            pending[port_id] <= rst_n && !kill && req_valid[port_id] && !wr[port_id];
        end
        assign out_valid[port_id] = pending[port_id] && rst_n && !kill;
    end
endmodule
