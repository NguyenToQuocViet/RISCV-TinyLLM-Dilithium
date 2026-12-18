module dma_bus_tb #(
    parameter int MEM_DW=128, RD_OUTSTANDING=1, WR_OUTSTANDING=1,
    localparam int MEM_AW=31, MEM_LEN_W=$clog2(32768/MEM_DW)
) (
    input logic clk, rst_n, kill, draining,
    output logic [7:0] bus_bytes, rd_limit, wr_limit,
    input logic [4:0] eligible,
    input logic [4:0][MEM_AW-1:0] req_addr,
    input logic [4:0][12:0] req_bytes,
    input logic [4:0][17:0] req_offset,
    input logic [4:0][1:0] req_bank,
    input logic [4:0] req_narrow,
    output logic [4:0] select_req,
    output logic stage_pop,
    output logic mem_rd_req_valid,
    input logic mem_rd_req_ready,
    output logic [MEM_AW-1:0] mem_rd_req_addr,
    output logic [MEM_LEN_W-1:0] mem_rd_req_len,
    input logic mem_rd_valid, mem_rd_last,
    input logic [MEM_DW-1:0] mem_rd_data,
    input logic [1:0] mem_rd_err,
    output logic mem_rd_ready, rd_fault, rd_quiet,
    output logic [MEM_AW-1:0] rd_addr,
    output logic word_valid,
    output logic [2:0] word_flow,
    output logic [1:0] word_bank,
    output logic [11:0] word_pos,
    output logic [511:0] word_data,
    output logic narrow_valid,
    output logic [2:0] narrow_flow,
    output logic [1:0] narrow_bank,
    output logic [15:0] narrow_index,
    output logic [31:0] narrow_data,
    input logic start_valid, start_logits,
    input logic [MEM_AW-1:0] start_logits_addr,
    input logic log_full, log_full_slot,
    output logic [1:0] log_occupied,
    output logic log_slot,
    output logic [1:0] log_word,
    input logic [511:0] log_data,
    output logic log_free, log_free_slot,
    output logic mem_wr_req_valid,
    input logic mem_wr_req_ready,
    output logic [MEM_AW-1:0] mem_wr_req_addr,
    output logic [MEM_LEN_W-1:0] mem_wr_req_len,
    output logic mem_wr_valid,
    input logic mem_wr_ready,
    output logic [MEM_DW-1:0] mem_wr_data,
    output logic mem_wr_last,
    input logic mem_wr_resp_valid,
    output logic mem_wr_resp_ready,
    input logic [1:0] mem_wr_resp_err,
    output logic wr_fault, wr_quiet, issued_all,
    output logic [MEM_AW-1:0] wr_addr
);
    assign bus_bytes = 8'(MEM_DW/8);
    assign rd_limit = 8'(RD_OUTSTANDING);
    assign wr_limit = 8'(WR_OUTSTANDING);
    assign stage_pop = reader.stage_pop;
    tinyllm_dma_read #(.MEM_DW(MEM_DW), .MEM_AW(MEM_AW), .RD_OUTSTANDING(RD_OUTSTANDING)) reader (
        .clk, .rst_n, .kill, .draining, .eligible, .req_addr, .req_bytes, .req_offset, .req_bank, .req_narrow,
        .select_req, .w_full(), .w_wait_space(1'b0),
        .mem_rd_req_valid, .mem_rd_req_ready, .mem_rd_req_addr, .mem_rd_req_len,
        .mem_rd_valid, .mem_rd_last, .mem_rd_data, .mem_rd_err, .mem_rd_ready,
        .rd_fire(), .rd_pending(), .rd_fault, .rd_addr, .quiet_after(rd_quiet),
        .word_valid, .word_flow, .word_bank, .word_pos, .word_data,
        .narrow_valid, .narrow_flow, .narrow_bank, .narrow_index, .narrow_data
    );
    always_ff @(posedge clk)
        if (rst_n && mem_rd_valid && mem_rd_ready)
            assert (reader.rd_pending &&
                    (mem_rd_last == ((reader.response_offset >> $clog2(MEM_DW/8)) ==
                                     13'(reader.head.len)))) else $fatal(1, "Read response burst framing");

    tinyllm_dma_write #(.MEM_DW(MEM_DW), .MEM_AW(MEM_AW), .WR_OUTSTANDING(WR_OUTSTANDING)) writer (
        .clk, .rst_n, .start_valid, .start_logits, .kill, .draining, .start_logits_addr, .lm_rounds(9'd256),
        .log_full, .log_full_slot, .log_occupied, .log_slot, .log_word, .log_data, .log_free, .log_free_slot,
        .mem_wr_req_valid, .mem_wr_req_ready, .mem_wr_req_addr, .mem_wr_req_len,
        .mem_wr_valid, .mem_wr_ready, .mem_wr_data, .mem_wr_last,
        .mem_wr_resp_valid, .mem_wr_resp_ready, .mem_wr_resp_err,
        .wr_fire(), .wr_fault, .wr_addr, .quiet_after(wr_quiet), .issued_all
    );
endmodule
