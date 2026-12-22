// U40 sums of squares per token. Token slot n sits in bank n mod 3, row floor(n / 3).
// Slots count from the first token of the operation that wrote them.
module tinyllm_square_sum (
    input logic clk, rst_n, clear,
    input tinyllm_pkg::square_t square,
    input tinyllm_pkg::total_t total,
    output logic sum_done,
    input logic read_valid,
    input logic [tinyllm_pkg::SUM_ROW_W-1:0] read_row,
    input logic [$clog2(tinyllm_pkg::SUM_BANKS)-1:0] read_bank,
    // One cycle after read_valid.
    output logic [39:0] read_sum
);
    import tinyllm_pkg::*;
    localparam int ROWS = (L_MAX + SUM_BANKS - 1) / SUM_BANKS;
    typedef struct packed {
        logic replace, keep, write, last;
        logic [SUM_ROW_W-1:0] row;
    } tag_t;
    tag_t [2:0] tag;
    logic [2:0] valid;
    logic [SUM_BANKS-1:0][39:0] stored;
    logic [SUM_BANKS-1:0][39:0] sums;
    logic write;
    logic [$clog2(SUM_BANKS)-1:0] bank_q;

    assign write = valid[2] && tag[2].write;
    assign read_sum = stored[bank_q];
    always_ff @(posedge clk) begin
        valid <= rst_n && !clear ? {valid[1:0],square.valid} : '0;
        tag <= {tag[1:0],{square.replace,square.keep,square.write,square.last,square.row}};
        sum_done <= rst_n && !clear && ((write && tag[2].last) || (total.valid && total.last));
        if (read_valid) bank_q <= read_bank;
    end

    // One row serves a step every second cycle, and the same row returns after six.
    // The write lands four cycles after the step, so no forwarding is needed.
    for (genvar b = 0; b < SUM_BANKS; ++b) begin : g_bank
        logic signed [15:0] code;
        logic signed [31:0] squared;
        (* use_dsp = "yes" *) logic [39:0] sum;
        logic [39:0] addend;
        assign sums[b] = sum;
        always_ff @(posedge clk) begin
            if (square.valid) code <= $signed(square.codes[b]);
            squared <= code * code;
            if (tag[0].replace) addend <= '0;
            else addend <= tag[0].keep ? sum : stored[b];
            if (valid[1]) sum <= $signed(addend) + 40'(squared);
        end
        tinyllm_bram_sdp #(.WIDTH(40), .DEPTH(ROWS)) ram (
            .clk, .rst_n, .kill(clear),
            .wr_valid(write || (total.valid && total.bank[b])),
            .wr_addr(write ? tag[2].row : total.row),
            .wr_data(write ? sum : 40'(total.sum)),
            .rd_valid(read_valid || square.valid), .rd_addr(read_valid ? read_row : square.row),
            .out_valid(), .out_data(stored[b])
        );
    end
endmodule
