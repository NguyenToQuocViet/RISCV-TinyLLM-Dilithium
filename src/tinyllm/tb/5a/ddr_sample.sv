module ddr_sample (
    input logic clk, rst_n,
    input logic mem_rd_req_valid, mem_rd_req_ready,
    input logic [30:0] mem_rd_req_addr,
    input logic [5:0] mem_rd_req_len,
    input logic mem_rd_valid, mem_rd_ready, mem_rd_last,
    input logic [511:0] mem_rd_data,
    input logic [1:0] mem_rd_err,
    input logic mem_wr_req_valid, mem_wr_req_ready,
    input logic [30:0] mem_wr_req_addr,
    input logic [5:0] mem_wr_req_len,
    input logic mem_wr_valid, mem_wr_ready, mem_wr_last,
    input logic [511:0] mem_wr_data,
    input logic mem_wr_resp_valid, mem_wr_resp_ready,
    input logic [1:0] mem_wr_resp_err,
    output logic [4:0] fire
);
    always_ff @(posedge clk) begin
        fire <= rst_n ? {
            mem_wr_resp_valid && mem_wr_resp_ready,
            mem_rd_valid && mem_rd_ready,
            mem_wr_valid && mem_wr_ready,
            mem_wr_req_valid && mem_wr_req_ready,
            mem_rd_req_valid && mem_rd_req_ready
        } : '0;
    end

    `define HOLD(NAME, PAYLOAD) \
        NAME: assert property (@(posedge clk) \
            (rst_n && NAME``_valid && !NAME``_ready) |=> \
            (!rst_n || (NAME``_valid && $stable(PAYLOAD)))) \
            else $fatal(1, "A_DDR_HOLD %m");

    `HOLD(mem_rd_req, ({mem_rd_req_addr, mem_rd_req_len}))
    `HOLD(mem_wr_req, ({mem_wr_req_addr, mem_wr_req_len}))
    `HOLD(mem_wr, ({mem_wr_data, mem_wr_last}))
    `HOLD(mem_rd, ({mem_rd_data, mem_rd_last, mem_rd_err}))
    `HOLD(mem_wr_resp, mem_wr_resp_err)
    `undef HOLD
endmodule
