// Free-running delay without a valid bit. Longer delays map to SRLs with a register at the end.
module tinyllm_delay #(
    parameter int WIDTH = 1,
    parameter int LAT = 1
) (
    input logic clk,
    input logic [WIDTH-1:0] in_data,
    output logic [WIDTH-1:0] out_data
);
    if (LAT == 0) begin : g_wire
        assign out_data = in_data;
    end else begin : g_shift
        (* srl_style = "srl_reg" *) logic [LAT-1:0][WIDTH-1:0] data;
        always_ff @(posedge clk) begin
            data[0] <= in_data;
            for (int n = 1; n < LAT; ++n) data[n] <= data[n-1];
        end
        assign out_data = data[LAT-1];
    end
endmodule
