module tinyllm_rshift_rne #(
    parameter int WIDTH = 32,
    parameter int SHIFT_W = 7,
    parameter int LAT = 0
) (
    input  logic clk, rst_n, kill,
    input  logic in_valid,
    input  logic signed [WIDTH-1:0] in_data,
    input  logic [SHIFT_W-1:0] shift,
    output logic out_valid,
    output logic signed [WIDTH-1:0] out_data
);
    localparam int CMP_W = SHIFT_W > 32 ? SHIFT_W : 32;
    logic signed [WIDTH:0] rounded;
    logic signed [WIDTH:0] bias;
    int unsigned amount;

    always_comb begin
        amount = int'(shift);
        bias = '0;
        if (amount == 0) rounded = {in_data[WIDTH-1], in_data};
        else if (CMP_W'(shift) >= CMP_W'(WIDTH)) rounded = '0;
        else begin
            bias = (({{WIDTH{1'b0}}, 1'b1} << (amount - 1)) - 1'b1);
            rounded = ($signed({in_data[WIDTH-1], in_data})
                       + bias + $signed({{WIDTH{1'b0}}, in_data[amount]})) >>> amount;
        end
    end

    tinyllm_pipe #(.WIDTH(WIDTH), .LAT(LAT)) delay_result (
        .clk, .rst_n, .kill, .in_valid, .in_data(rounded[WIDTH-1:0]),
        .out_valid, .out_data
    );
endmodule
