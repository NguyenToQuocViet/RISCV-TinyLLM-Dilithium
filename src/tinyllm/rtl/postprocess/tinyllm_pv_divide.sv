// Restoring division with one quotient bit per stage and nearest-even rounding.
module tinyllm_pv_divide (
    input logic clk, rst_n, clear,
    input logic in_valid,
    input logic [16:0] sum,
    output logic out_valid,
    output logic [16:0] recip,
    output logic [4:0] power
);
    localparam int DIV_LAT = 19;
    typedef struct packed {
        logic [16:0] divisor, numerator, remainder, quotient;
        logic [4:0] power;
    } division_t;
    division_t stages [18];
    logic [17:0] valid;
    logic [4:0] exponent;
    logic [32:0] numerator;
    logic [17:0] twice;

    logic [16:0] divisor;
    assign divisor = (sum < 17'd255 || sum > 17'd130560) ? 17'd255 : sum;
    always_comb begin
        exponent = 0;
        for (int b = 7; b <= 16; ++b)
            if (divisor[b]) exponent = 5'(b+5);
    end
    assign numerator = 33'd4095 << exponent;
    tinyllm_pipe #(.WIDTH($bits(division_t)), .LAT(1)) initialize (
        .clk, .rst_n, .kill(clear), .in_valid,
        .in_data({divisor,numerator[16:0],1'b0,numerator[32:17],17'd0,exponent}),
        .out_valid(valid[0]), .out_data(stages[0])
    );
    for (genvar s = 0; s < 17; ++s) begin : g_bit
        division_t next_stage;
        logic [17:0] shifted;
        logic subtract;
        assign shifted = {stages[s].remainder,stages[s].numerator[16-s]};
        assign subtract = shifted >= {1'b0,stages[s].divisor};
        always_comb begin
            next_stage = stages[s];
            next_stage.quotient[16-s] = subtract;
            next_stage.remainder = subtract ? 17'(shifted - 18'(stages[s].divisor)) : 17'(shifted);
        end
        tinyllm_pipe #(.WIDTH($bits(division_t)), .LAT(1)) step (
            .clk, .rst_n, .kill(clear), .in_valid(valid[s]), .in_data(next_stage),
            .out_valid(valid[s+1]), .out_data(stages[s+1])
        );
    end
    assign twice = {stages[17].remainder,1'b0};
    tinyllm_pipe #(.WIDTH(22), .LAT(DIV_LAT-18)) rounded (
        .clk, .rst_n, .kill(clear), .in_valid(valid[17]),
        .in_data({stages[17].power,stages[17].quotient +
                  17'(twice > 18'(stages[17].divisor) ||
                      (twice == 18'(stages[17].divisor) && stages[17].quotient[0]))}),
        .out_valid, .out_data({power,recip})
    );
endmodule
