module tinyllm_bram_sdp #(
    parameter int WIDTH = 72,
    parameter int DEPTH = 512,
    parameter int LAT = 1,
    localparam int AW = DEPTH > 1 ? $clog2(DEPTH) : 1
) (
    input  logic clk, rst_n, kill,
    input  logic wr_valid,
    input  logic [AW-1:0] wr_addr,
    input  logic [WIDTH-1:0] wr_data,
    input  logic rd_valid,
    input  logic [AW-1:0] rd_addr,
    output logic out_valid,
    output logic [WIDTH-1:0] out_data
);
    (* ram_style = "block" *) logic [WIDTH-1:0] mem [DEPTH];
    logic rd_pending;
    logic [WIDTH-1:0] rd_word;

    always_ff @(posedge clk) begin
        if (rst_n && !kill && wr_valid) mem[wr_addr] <= wr_data;
        if (rst_n && !kill && rd_valid) rd_word <= mem[rd_addr];
        rd_pending <= rst_n && !kill && rd_valid;
    end

    tinyllm_pipe #(.WIDTH(WIDTH), .LAT(LAT-1)) output_pipe (
        .clk, .rst_n, .kill, .in_valid(rd_pending), .in_data(rd_word), .out_valid, .out_data
    );
endmodule
