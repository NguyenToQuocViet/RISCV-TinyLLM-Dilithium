// K and V of every layer, one bank per KV head. Bank g returns its data g cycles after
// bank 0, the order in which the array groups consume it, so no data register is needed.
module tinyllm_kv_cache #(
    parameter int KV_LAT = tinyllm_pkg::KV_LAT,
    localparam int BANKS = tinyllm_pkg::ARR_GROUPS, WORD = tinyllm_pkg::ARR_COLS,
    localparam int AW = tinyllm_pkg::KV_ADDR_W
) (
    input logic clk, rst_n, kill,
    input logic [BANKS-1:0] kv_wr_valid,
    input logic [BANKS-1:0][AW-1:0] kv_wr_addr,
    input logic [BANKS-1:0][WORD-1:0] kv_wr_mask,
    input logic [BANKS-1:0][8*WORD-1:0] kv_wr_data,
    input logic kv_rd_valid,
    input logic [AW-1:0] kv_rd_addr,
    output logic kv_q_valid,
    output logic [BANKS-1:0][8*WORD-1:0] kv_q_data
);
    // Extra latency delays the address, which is far narrower than the word.
    localparam int URAM_LAT = KV_LAT > tinyllm_pkg::URAM_LAT ? tinyllm_pkg::URAM_LAT : KV_LAT;
    // The token field of the address always spans a power of two.
    localparam int DEPTH_BANKS = (tinyllm_pkg::MAX_LAYERS * 2 * 2**tinyllm_pkg::TOKEN_W + 4095) / 4096;
    localparam int BANK_AW = 12 + $clog2(DEPTH_BANKS);
    logic [BANKS-1:0] rd_valid, req_valid;
    logic [BANKS-1:0][AW-1:0] req_addr;
    assign kv_q_valid = rd_valid[0];
    for (genvar bank = 0; bank < BANKS; ++bank) begin : g_bank
        logic [1:0] ram_valid;
        logic [1:0][8*WORD-1:0] ram_data;
        if (bank == 0) begin : g_first
            tinyllm_pipe #(.WIDTH(AW), .LAT(KV_LAT-URAM_LAT)) request (
                .clk, .rst_n, .kill, .in_valid(kv_rd_valid), .in_data(kv_rd_addr),
                .out_valid(req_valid[bank]), .out_data(req_addr[bank])
            );
        end else begin : g_next
            tinyllm_pipe #(.WIDTH(AW)) request (
                .clk, .rst_n, .kill, .in_valid(req_valid[bank-1]), .in_data(req_addr[bank-1]),
                .out_valid(req_valid[bank]), .out_data(req_addr[bank])
            );
        end
        tinyllm_uram_bank #(.SLICES(WORD/8), .DEPTH_BANKS(DEPTH_BANKS), .LAT(URAM_LAT)) ram (
            .clk, .rst_n, .kill, .req_valid({kv_wr_valid[bank],req_valid[bank]}), .wr(2'b10),
            .addr({BANK_AW'(kv_wr_addr[bank]),BANK_AW'(req_addr[bank])}),
            .wr_mask({kv_wr_mask[bank],WORD'(0)}),
            .wr_data({kv_wr_data[bank],(8*WORD)'(0)}), .out_valid(ram_valid), .out_data(ram_data)
        );
        assign rd_valid[bank] = ram_valid[0];
        assign kv_q_data[bank] = ram_data[0];
    end
endmodule
