module pe_tb (
    input logic clk, rst_n, kill, in_valid,
    input logic signed [11:0] activation,
    input logic [7:0][7:0] weight,
    input logic acc, first, cap, drain,
    input logic [2:0] drain_col,
    output logic [7:0][63:0] observed_p,
    output logic [7:0][31:0] observed_result,
    output logic [31:0] drain_data,
    output logic capture
);
    unisim_globals glbl();
    logic signed [29:0] drain_word;
    // Weights reach AREG one stage behind the leaf input.
    logic [7:0][7:0] weight_q;
    always_ff @(posedge clk) weight_q <= weight;
    tinyllm_pe_branch branch (
        .clk, .rst_n, .kill, .in_valid, .activation, .acc, .first, .cap,
        .weight(weight_q), .drain, .drain_col, .drain_data(drain_word)
    );
    assign drain_data = 32'(drain_word);
    assign capture = branch.cap_m;
    for (genvar c = 0; c < 8; ++c) begin : g_col
        assign observed_p[c] = 64'(branch.g_col[c].pe.p[47:0]);
        assign observed_result[c] = 32'($signed(branch.result[c]));
        // Sample P at the capture edge, before the result register narrows it.
        always @(posedge clk) if (capture)
            assert (observed_p[c][47:30] == {18{observed_p[c][29]}})
                else $fatal(1, "PE accumulator exceeds S30");
    end
endmodule
