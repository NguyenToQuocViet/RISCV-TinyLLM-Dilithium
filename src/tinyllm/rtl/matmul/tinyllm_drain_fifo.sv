module tinyllm_drain_fifo #(
    parameter int DRN_FIFO_DEPTH = tinyllm_pkg::DRN_FIFO_DEPTH,
    localparam int ROWS = tinyllm_pkg::ARR_ROWS, COLS = tinyllm_pkg::ARR_COLS
) (
    input  logic clk, rst_n, kill,
    input  logic reserve_valid,
    output logic reserve_ready,
    input  tinyllm_pkg::drain_tag_t reserve_tag,
    input  logic [ROWS-1:0] reserve_mask,
    // Reserved tiles return in order, each with all its columns.
    input  logic col_valid,
    input  logic [ROWS-1:0][29:0] col_data,
    output logic drn_valid,
    input  logic drn_ready,
    output logic [ROWS-1:0][29:0] drn_data,
    output tinyllm_pkg::drain_tag_t drn_tag,
    output logic [ROWS-1:0] drn_mask,
    output logic [tinyllm_pkg::COL_W-1:0] drn_col,
    output logic drn_last
);
    localparam int BANKS = DRN_FIFO_DEPTH / COLS;
    localparam int AW = $clog2(DRN_FIFO_DEPTH);
    localparam int BW = BANKS > 1 ? $clog2(BANKS) : 1;
    localparam int BCW = $clog2(BANKS+1);
    logic [BW-1:0] reserve_ptr, read_bank;
    logic [AW-1:0] wr_ptr, rd_ptr;
    logic [BCW-1:0] reserved;
    logic [AW:0] unread;
    tinyllm_pkg::drain_tag_t tags [BANKS];
    logic [ROWS-1:0] masks [BANKS];
    logic active, reserve, write_col, read_col, take, release_bank;
    logic head_valid;
    localparam int SLICES = (30*ROWS + 71) / 72;
    logic [72*SLICES-1:0] padded_write, padded_read;

    assign active = rst_n && !kill;
    assign reserve_ready = active && reserved < BCW'(BANKS);
    assign reserve = reserve_valid && reserve_ready;
    assign write_col = active && col_valid;
    assign read_col = active && unread != 0 && (!drn_valid || take);
    assign drn_valid = active && head_valid;
    assign take = drn_valid && drn_ready;
    assign drn_last = &drn_col;
    assign release_bank = take && drn_last;
    assign read_bank = BW'(rd_ptr >> tinyllm_pkg::COL_W);
    assign padded_write = (72*SLICES)'(col_data);
    assign drn_data = padded_read[30*ROWS-1:0];

    for (genvar slice = 0; slice < SLICES; ++slice) begin : g_slice
        tinyllm_bram_sdp #(.WIDTH(72), .DEPTH(DRN_FIFO_DEPTH)) ram (
            .clk, .rst_n, .kill, .wr_valid(write_col), .wr_addr(wr_ptr),
            .wr_data(padded_write[slice*72 +: 72]),
            .rd_valid(read_col), .rd_addr(rd_ptr),
            .out_valid(), .out_data(padded_read[slice*72 +: 72])
        );
    end

    always_ff @(posedge clk) begin
        if (!active) begin
            reserve_ptr <= '0;
            wr_ptr <= '0;
            rd_ptr <= '0;
            reserved <= '0;
            unread <= '0;
            head_valid <= 1'b0;
            drn_col <= '0;
        end else begin
            reserved <= reserved + BCW'(reserve) - BCW'(release_bank);
            head_valid <= (head_valid && !take) || read_col;
            unread <= unread + (AW+1)'(write_col) - (AW+1)'(read_col);
            if (reserve) begin
                tags[reserve_ptr] <= reserve_tag;
                masks[reserve_ptr] <= reserve_mask;
                if (BANKS > 1) reserve_ptr <= reserve_ptr + 1'b1;
            end
            if (write_col) wr_ptr <= wr_ptr + 1'b1;
            if (read_col) rd_ptr <= rd_ptr + 1'b1;
            if (take) drn_col <= drn_col + 1'b1;
        end
        // The tag is registered with its column: it decides drn_ready.
        if (read_col) begin
            drn_tag <= tags[read_bank];
            drn_mask <= masks[read_bank];
        end
    end
endmodule
