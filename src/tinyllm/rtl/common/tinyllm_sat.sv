module tinyllm_sat #(
    parameter int IN_W = 32,
    parameter int OUT_W = 8,
    parameter int LAT = 0
) (
    input  logic clk, rst_n, kill,
    input  logic in_valid,
    input  logic signed [IN_W-1:0] in_data,
    output logic out_valid,
    output logic signed [OUT_W-1:0] out_data
);
    localparam logic signed [OUT_W-1:0] MIN_CODE = {1'b1, {(OUT_W-1){1'b0}}};
    localparam logic signed [OUT_W-1:0] MAX_CODE = {1'b0, {(OUT_W-1){1'b1}}};
    logic signed [OUT_W-1:0] clipped;

    if (OUT_W >= IN_W) begin : g_extend
        assign clipped = OUT_W'(in_data);
    end else begin : g_clip
        always_comb begin
            if (in_data < IN_W'(MIN_CODE)) clipped = MIN_CODE;
            else if (in_data > IN_W'(MAX_CODE)) clipped = MAX_CODE;
            else clipped = OUT_W'(in_data);
        end
    end

    tinyllm_pipe #(.WIDTH(OUT_W), .LAT(LAT)) delay_result (
        .clk, .rst_n, .kill, .in_valid, .in_data(clipped), .out_valid, .out_data
    );
endmodule
