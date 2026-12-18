module pe_tb (
    input logic clk, rst_n, kill, row_en,
    input logic signed [11:0] activation,
    input logic signed [7:0] weight,
    input logic acc, first, cap, drain_shift,
    input logic signed [29:0] drain_next,
    output logic signed [29:0] drain_data,
    output logic cap_valid,
    output logic signed [47:0] observed_p
);
    unisim_globals glbl();
    tinyllm_pe pe (
        .clk, .rst_n, .kill, .row_en, .activation, .weight, .acc, .first, .cap,
        .drain_shift, .drain_next, .drain_data, .cap_valid
    );
    assign observed_p = pe.p;

    // Sample P at the capture edge, before the drain register narrows it.
    always @(posedge clk) if (cap_valid)
        assert (observed_p[47:30] == {18{observed_p[29]}})
            else $fatal(1, "PE accumulator exceeds S30");
endmodule
