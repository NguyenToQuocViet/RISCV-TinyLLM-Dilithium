// A word of the W buffer is never overwritten while the array still has to read it
// (DR-03-24, DR-03-26). Split mode reads each word once; common mode reads a tile once
// per token block and releases the whole tile with the last word of the last block.
module weight_buffer_checks #(
    localparam int LANES = tinyllm_pkg::ARR_GROUPS,
    localparam int DEPTH = tinyllm_pkg::PREFETCH_BYTES / (LANES * tinyllm_pkg::ARR_COLS)
) (
    input logic clk, rst_n, clear, split, last_use, wr_valid,
    input logic [$clog2(LANES)-1:0] wr_lane,
    input logic [$clog2(DEPTH)-1:0] wr_pos,
    input logic [LANES-1:0] rd_en,
    input logic [LANES-1:0][$clog2(DEPTH)-1:0] rd_pos
);
    import tinyllm_pkg::*;
    typedef bit [LANES-1:0][DEPTH-1:0] words_t;
    words_t live, in_tile, now;  // in_tile: read by the common tile that is not released yet
    longint last_read [LANES][DEPTH];
    longint cycle;
    localparam longint REUSE_GAP = 64'(W_LAT) - 64'sd2;

    always_ff @(posedge clk) begin
        cycle <= cycle + 1;
        if (!rst_n || clear) begin
            live <= '0;
            in_tile <= '0;
        end else begin
            now = '0;
            for (int lane = 0; lane < LANES; ++lane) if (rd_en[lane]) begin
                assert (live[lane][rd_pos[lane]])
                    else $fatal(1, "W read of a word that is not held, lane %0d word %0d", lane, rd_pos[lane]);
                last_read[lane][rd_pos[lane]] <= cycle;
                now[lane][rd_pos[lane]] = 1'b1;
            end
            // The write below comes after these releases and therefore wins.
            if (split) live <= live & ~now;
            else if (|rd_en && last_use) begin
                live <= live & ~(in_tile | now);
                in_tile <= '0;
            end else in_tile <= in_tile | now;
            if (wr_valid) begin
                assert (!live[wr_lane][wr_pos])
                    else $fatal(1, "W word overwritten before its last read, lane %0d word %0d", wr_lane, wr_pos);
                assert (last_read[wr_lane][wr_pos] == 0 || cycle - last_read[wr_lane][wr_pos] >= REUSE_GAP)
                    else $fatal(1, "W word rewritten too soon after a read, lane %0d word %0d", wr_lane, wr_pos);
                live[wr_lane][wr_pos] <= 1'b1;
            end
        end
    end
endmodule

bind tinyllm_transport weight_buffer_checks weight_checks (
    .clk, .rst_n, .clear(compute_rsp.kill || compute_rsp.start_valid), .split(compute_rsp.w_split),
    .last_use(compute_req.w_last_use), .wr_valid(weight_valid), .wr_lane(weight_lane), .wr_pos(weight_pos),
    .rd_en(w_rd_en), .rd_pos(w_rd_pos)
);
