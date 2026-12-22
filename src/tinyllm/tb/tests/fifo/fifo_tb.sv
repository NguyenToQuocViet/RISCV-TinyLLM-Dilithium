module fifo_tb #(
    parameter int DRAIN_DEPTH = 128
) (
    input logic clk, rst_n, kill,
    input logic issue_valid,
    output logic issue_ready,
    input logic issue_drop,
    input logic [31:0] issue_data,
    output logic done_valid,
    input logic done_ready,
    output logic [31:0] done_data,
    input logic reserve_valid,
    output logic reserve_ready,
    input tinyllm_pkg::drain_tag_t reserve_tag,
    input logic [8:0] reserve_mask,
    input logic col_valid,
    input logic [29:0] col_pattern,
    output logic drn_valid,
    input logic drn_ready,
    output logic [8:0][29:0] drn_data,
    output tinyllm_pkg::drain_tag_t drn_tag,
    output logic [8:0] drn_mask,
    output logic [5:0] drn_col,
    output logic drn_last
);
    logic returned, drop;
    logic [31:0] result;
    logic [8:0][29:0] columns;
    tinyllm_pipe #(.WIDTH(33), .LAT(3)) source_pipe (
        .clk, .rst_n, .kill, .in_valid(issue_valid && issue_ready),
        .in_data({issue_drop, issue_data}), .out_valid(returned), .out_data({drop, result})
    );
    tinyllm_reserved_fifo #(.WIDTH(32), .DEPTH(6)) result_fifo (
        .clk, .rst_n, .kill, .reserve_valid(issue_valid), .reserve_ready(issue_ready),
        .result_valid(returned && !drop), .discard_valid(returned && drop), .discard_extra(1'b0),
        .result_data(result), .out_valid(done_valid), .pipeline_empty(), .out_ready(done_ready), .out_data(done_data)
    );
    for (genvar i = 0; i < 9; ++i) begin : g_lane
        assign columns[i] = col_pattern + 30'(i * 49999991);
    end
    tinyllm_drain_fifo #(.DRN_FIFO_DEPTH(DRAIN_DEPTH)) drain_fifo (
        .clk, .rst_n, .kill, .reserve_valid, .reserve_ready, .reserve_tag, .reserve_mask,
        .col_valid, .col_data(columns), .drn_valid, .drn_ready, .drn_data,
        .drn_tag, .drn_mask, .drn_col, .drn_last
    );

    localparam int BANKS = DRAIN_DEPTH / 64;
    localparam int BANK_INDEX_W = BANKS > 1 ? $clog2(BANKS) : 1;
    int awaiting_columns;
    logic [BANK_INDEX_W-1:0] take_bank;
    logic reserve_bank, last_column_written;

    assign reserve_bank = reserve_valid && reserve_ready;
    assign last_column_written = drain_fifo.write_col && (&drain_fifo.wr_ptr[5:0]);

    always @(posedge clk) begin
        if (!rst_n || kill) begin
            awaiting_columns <= 0;
            take_bank <= '0;
        end else begin
            assert (int'(result_fifo.in_flight) + int'(issue_valid && issue_ready) >= int'(returned))
                else $fatal(1, "FIFO return without a reservation");
            assert (!drain_fifo.write_col || awaiting_columns != 0 || reserve_bank)
                else $fatal(1, "drain column without a reserved bank");
            if (drain_fifo.read_col) begin
                assert (BANK_INDEX_W'(drain_fifo.rd_ptr >> 6) ==
                        (take_bank + BANK_INDEX_W'(drain_fifo.release_bank && BANKS > 1)))
                    else $fatal(1, "drain read pointer and tag disagree");
                // All BRAM slices share these read/write addresses.
                assert (!(drain_fifo.write_col && drain_fifo.wr_ptr == drain_fifo.rd_ptr))
                    else $fatal(1, "BRAM SDP read/write address collision");
            end
            take_bank <= take_bank + BANK_INDEX_W'(drain_fifo.release_bank && BANKS > 1);
            awaiting_columns <= awaiting_columns + int'(reserve_bank) - int'(last_column_written);
        end
    end
endmodule
