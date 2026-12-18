// Each transaction contributes at most one sum to each token bank.
module tinyllm_square_sum #(
    parameter int SUM_LAT = 1
) (
    input logic clk, rst_n, clear,
    input tinyllm_pkg::square_t square,
    output logic sum_done,
    input logic read_valid,
    input logic [8:0] read_token,
    output logic [39:0] read_sum
);
    import tinyllm_pkg::*;
    square_t update;
    logic pending;
    logic [8:0][39:0] bank_read;
    logic [3:0] read_bank;

    tinyllm_pipe #(.WIDTH($bits(square_t)), .LAT(SUM_LAT)) pending_update (
        .clk, .rst_n, .kill(clear), .in_valid(square.valid), .in_data(square),
        .out_valid(pending), .out_data(update)
    );
    assign sum_done = pending && update.last;
    assign read_sum = bank_read[read_bank];
    always_ff @(posedge clk)
        if (read_valid) read_bank <= 4'(read_token % 9'd9);

    for (genvar b = 0; b < 9; ++b) begin : g_bank
        (* ram_style = "distributed" *) logic [39:0] sums [57];
        logic write_en;
        logic [5:0] write_addr, read_addr;
        logic [31:0] contribution;
        logic [39:0] next_sum;

        always_comb begin
            write_en = 0;
            write_addr = 0;
            contribution = 0;
            for (int m = 0; m < 9; ++m) begin
                if (update.mask[m] && update.token[m] % 9'd9 == 9'(b)) begin
                    write_en = pending;
                    write_addr = 6'(update.token[m] / 9'd9);
                    contribution = update.data[m];
                end
            end
        end
        assign read_addr = 6'(read_token / 9'd9);
        assign next_sum = (update.replace ? 40'd0 : sums[write_addr]) + 40'(contribution);
        always_ff @(posedge clk) begin
            if (write_en) sums[write_addr] <= next_sum;
            if (read_valid && read_token % 9'd9 == 9'(b))
                bank_read[b] <= write_en && read_addr == write_addr ? next_sum : sums[read_addr];
        end
    end
endmodule
