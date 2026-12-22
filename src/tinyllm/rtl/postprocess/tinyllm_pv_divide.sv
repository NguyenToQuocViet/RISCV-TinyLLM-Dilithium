// Restoring division, one quotient bit per cycle, with nearest-even rounding.
// The last cycle reuses the subtractor to compare twice the remainder with the divisor.
module tinyllm_pv_divide (
    input logic clk, rst_n, clear,
    input logic in_valid,
    output logic ready,
    input logic [16:0] sum,
    output logic out_valid,
    output logic [16:0] recip,
    output logic [4:0] power
);
    localparam int BITS = 17;
    logic [16:0] divisor, next_divisor, remainder;
    // Numerator bits leave at the top while quotient bits enter at the bottom.
    logic [16:0] shift;
    logic [4:0] step, exponent;
    logic [32:0] numerator;
    logic busy, fits;
    logic [17:0] partial, difference;

    assign next_divisor = (sum < 17'd255 || sum > 17'd130560) ? 17'd255 : sum;
    always_comb begin
        exponent = 5'd12;
        for (int b = 7; b <= 16; ++b)
            if (next_divisor[b]) exponent = 5'(b+5);
    end
    assign numerator = 33'd4095 << exponent;
    assign out_valid = busy && step == 5'(BITS);
    assign ready = !busy || out_valid;
    assign partial = {remainder,shift[16] && !out_valid};
    assign difference = partial - {1'b0,divisor};
    assign fits = partial >= {1'b0,divisor};
    assign recip = shift + 17'(fits && (difference != 0 || shift[0]));

    always_ff @(posedge clk) begin
        if (!rst_n || clear) busy <= 0;
        else if (in_valid) busy <= 1;
        else if (out_valid) busy <= 0;
        if (in_valid) begin
            divisor <= next_divisor;
            power <= exponent;
            {remainder,shift} <= {1'b0,numerator};
            step <= 0;
        end else if (busy) begin
            remainder <= fits ? 17'(difference) : 17'(partial);
            shift <= {shift[15:0],fits};
            step <= step + 1'b1;
        end
    end
endmodule
