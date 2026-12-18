module tinyllm_kv_cache #(
    parameter int KV_LAT = 1
) (
    input logic clk, rst_n, kill,
    input logic [2:0] kv_wr_valid,
    input logic [2:0][14:0] kv_wr_addr,
    input logic [2:0][63:0] kv_wr_mask,
    input logic [2:0][511:0] kv_wr_data,
    input logic kv_rd_valid,
    input logic [14:0] kv_rd_addr,
    output logic kv_q_valid,
    output logic [2:0][511:0] kv_q_data
);
    logic [2:0] rd_valid;
    assign kv_q_valid = rd_valid[0];
    for (genvar bank = 0; bank < 3; ++bank) begin : g_bank
        logic [1:0] ram_valid;
        logic [1:0][511:0] ram_data;
        tinyllm_uram_bank #(.SLICES(8), .DEPTH_BANKS(8), .LAT(KV_LAT)) ram (
            .clk, .rst_n, .kill, .req_valid({kv_wr_valid[bank],kv_rd_valid}), .wr(2'b10),
            .addr({kv_wr_addr[bank],kv_rd_addr}), .wr_mask({kv_wr_mask[bank],64'b0}),
            .wr_data({kv_wr_data[bank],512'b0}), .out_valid(ram_valid), .out_data(ram_data)
        );
        assign rd_valid[bank] = ram_valid[0];
        assign kv_q_data[bank] = ram_data[0];
    end
endmodule
