// Reserve at issue, before the item enters an unstallable pipeline.
// A return settles the oldest in-flight reservation. Discards settle a
// reservation without writing an item; they may coincide with a return.
module tinyllm_reserved_fifo #(
    parameter int WIDTH = 32,
    parameter int DEPTH = 32
) (
    input  logic clk, rst_n, kill,
    input  logic reserve_valid,
    output logic reserve_ready,
    input  logic result_valid, discard_valid, discard_extra,
    input  logic [WIDTH-1:0] result_data,
    output logic out_valid,
    input  logic out_ready,
    output logic pipeline_empty,
    output logic [WIDTH-1:0] out_data
);
    localparam int AW = DEPTH > 1 ? $clog2(DEPTH) : 1;
    localparam int CW = $clog2(DEPTH+1);
    logic [AW-1:0] rd_ptr, wr_ptr;
    logic [CW-1:0] in_flight, queued;
    (* ram_style = "distributed" *) logic [WIDTH-1:0] mem [DEPTH];
    logic active, reserve, take;

    assign active = rst_n && !kill;
    assign reserve_ready = active && ({1'b0, in_flight} + {1'b0, queued} < (CW+1)'(DEPTH));
    assign pipeline_empty = in_flight == 0;
    assign reserve = reserve_valid && reserve_ready;
    assign out_valid = active && queued != 0;
    assign take = out_valid && out_ready;
    assign out_data = mem[rd_ptr];

    always_ff @(posedge clk) begin
        if (!active) begin
            rd_ptr <= '0;
            wr_ptr <= '0;
            in_flight <= '0;
            queued <= '0;
        end else begin
            in_flight <= in_flight + CW'(reserve) - CW'(result_valid) - CW'(discard_valid) - CW'(discard_extra);
            queued <= queued + CW'(result_valid) - CW'(take);
            if (result_valid) begin
                mem[wr_ptr] <= result_data;
                wr_ptr <= wr_ptr == AW'(DEPTH-1) ? '0 : wr_ptr + 1'b1;
            end
            if (take) rd_ptr <= rd_ptr == AW'(DEPTH-1) ? '0 : rd_ptr + 1'b1;
        end
    end
endmodule
