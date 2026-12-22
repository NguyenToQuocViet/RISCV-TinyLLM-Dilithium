// One leaf of the activation broadcast tree: the leaf register, the control stages
// that follow the DSP pipeline, COLS cells, and the first stage of the drain multiplexer.
module tinyllm_pe_branch #(
    parameter int COLS = 8
) (
    input  logic clk, rst_n, kill,
    input  logic in_valid,
    input  logic signed [11:0] activation,
    input  logic acc, first, cap,
    input  logic [COLS-1:0][7:0] weight,
    // Column select, one cycle ahead of the result registers it reads.
    input  logic drain,
    input  logic [$clog2(COLS)-1:0] drain_col,
    output logic signed [29:0] drain_data
);
    (* keep = "true" *) logic signed [11:0] leaf;
    logic acc_l, first_l, cap_l;
    logic acc_a, first_a, cap_a;
    logic update_m, cap_m;
    logic read;
    (* keep = "true" *) logic [$clog2(COLS)-1:0] col;
    logic signed [COLS-1:0][29:0] result;

    // Only these control bits need reset or kill. With them clear every enable is off.
    always_ff @(posedge clk) begin
        if (!rst_n || kill) begin
            {acc_l, first_l, cap_l} <= '0;
            {acc_a, first_a, cap_a} <= '0;
            {update_m, cap_m} <= '0;
            read <= 1'b0;
        end else begin
            {acc_l, first_l, cap_l} <= {3{in_valid}} & {acc, first, cap};
            {acc_a, first_a, cap_a} <= {acc_l, first_l, cap_l};
            {update_m, cap_m} <= {acc_a || first_a, cap_a};
            read <= drain;
        end
        if (in_valid && acc) leaf <= activation;
        if (drain) col <= drain_col;
        if (read) drain_data <= result[col];
    end
    for (genvar c = 0; c < COLS; ++c) begin : g_col
        tinyllm_pe pe (
            .clk, .activation(leaf), .weight(weight[c]), .load(acc_l), .acc(acc_a), .first(first_a),
            .update(update_m), .cap(cap_m), .result(result[c])
        );
    end
endmodule
