// Fixed-latency stage for data and any associated metadata.
// Long delays move data through a free-running shift register, which maps to SRLs.
// The last stage always loads on a valid item only, so out_data holds between items.
module tinyllm_pipe #(
    parameter int WIDTH = 1,
    parameter int LAT = 1
) (
    input  logic clk, rst_n, kill,
    input  logic in_valid,
    input  logic [WIDTH-1:0] in_data,
    output logic out_valid,
    output logic [WIDTH-1:0] out_data
);
    if (LAT == 0) begin : g_wire
        assign out_data = in_data;
        assign out_valid = in_valid && rst_n && !kill;
    end else begin : g_pipe
        localparam bit SHIFT = LAT >= 4;
        logic [LAT-1:0] valid;
        logic [WIDTH-1:0] data [LAT];
        for (genvar stage = 0; stage < LAT; ++stage) begin : g_stage
            wire source_valid;
            wire [WIDTH-1:0] source_data;
            if (stage == 0) begin : g_input
                assign source_valid = in_valid;
                assign source_data = in_data;
            end else begin : g_previous
                assign source_valid = valid[stage-1];
                assign source_data = data[stage-1];
            end
            always_ff @(posedge clk) valid[stage] <= rst_n && !kill && source_valid;
            if (SHIFT && stage < LAT-1) begin : g_shift
                always_ff @(posedge clk) data[stage] <= source_data;
            end else begin : g_hold
                always_ff @(posedge clk) if (source_valid) data[stage] <= source_data;
            end
        end
        assign out_valid = valid[LAT-1] && rst_n && !kill;
        assign out_data = data[LAT-1];
    end
endmodule
