module tinyllm_dma_write #(
    parameter int MEM_DW = 512, MEM_AW = 31, WR_OUTSTANDING = 2,
    localparam int MEM_LEN_W = $clog2(32768/MEM_DW)
) (
    input logic clk, rst_n, start_valid, start_logits, kill, draining,
    input logic [MEM_AW-1:0] start_logits_addr,
    input logic [8:0] lm_rounds,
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
    output logic wr_fire, wr_fault, quiet_after, issued_all,
    output logic [MEM_AW-1:0] wr_addr
);
    localparam int BEAT_BYTES = MEM_DW/8;
    localparam int PTR_W = WR_OUTSTANDING == 1 ? 1 : $clog2(WR_OUTSTANDING);
    localparam int COUNT_W = $clog2(WR_OUTSTANDING + 1);
    localparam int ALIGN = $clog2(BEAT_BYTES);
    localparam int SUB_W = MEM_DW == 512 ? 1 : $clog2(512/MEM_DW);

    logic enabled;
    logic [8:0] round;
    logic [MEM_AW-1:0] next_addr, addr_queue[WR_OUTSTANDING];
    logic [7:0] byte_pos, last_byte, segment_bytes;
    logic [12:0] page_left;
    logic [PTR_W-1:0] head, tail;
    logic [COUNT_W-1:0] count, count_next;
    logic [SUB_W-1:0] subword;
    logic select_req, addr_fire, data_end, resp_fire, round_last;

    assign page_left = 13'd4096 - {1'b0,next_addr[11:0]};
    assign segment_bytes = page_left < 13'd192 - 13'(byte_pos) ? 8'(page_left) : 8'd192 - byte_pos;
    assign select_req = rst_n && !kill && !draining && enabled && round < lm_rounds
        && log_occupied[round[0]] && !mem_wr_req_valid && !mem_wr_valid
        && count < COUNT_W'(WR_OUTSTANDING);

    assign log_slot = round[0];
    assign log_word = byte_pos[7:6];
    assign subword = MEM_DW == 512 ? '0 : SUB_W'(byte_pos[5:0] >> ALIGN);
    assign mem_wr_data = log_data[subword*MEM_DW+:MEM_DW];
    assign mem_wr_last = byte_pos == last_byte;
    assign addr_fire = mem_wr_req_valid && mem_wr_req_ready;
    assign wr_fire = mem_wr_valid && mem_wr_ready && rst_n;
    assign data_end = wr_fire && mem_wr_last;
    assign round_last = wr_fire && byte_pos == 8'(192 - BEAT_BYTES);
    assign log_free = round_last && !kill && !draining;
    assign log_free_slot = log_slot;
    assign mem_wr_resp_ready = rst_n;
    assign resp_fire = mem_wr_resp_valid && mem_wr_resp_ready;
    assign wr_fault = resp_fire && mem_wr_resp_err != 0;
    assign wr_addr = addr_queue[head];
    assign count_next = count + COUNT_W'(select_req) - COUNT_W'(resp_fire);
    assign quiet_after = count_next == 0 && (!mem_wr_req_valid || addr_fire)
                                        && (!mem_wr_valid || data_end);
    assign issued_all = !enabled || round == lm_rounds || (round == lm_rounds - 9'd1 && round_last);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            enabled <= 1'b0;
            round <= '0;
            byte_pos <= '0;
            log_occupied <= '0;
            count <= '0;
            head <= '0;
            tail <= '0;
            mem_wr_req_valid <= 1'b0;
            mem_wr_valid <= 1'b0;
        end else begin
            count <= count_next;
            if (start_valid) begin
                enabled <= start_logits;
                next_addr <= start_logits_addr;
                round <= '0;
                byte_pos <= '0;
                log_occupied <= '0;
            end else if (kill || draining) begin
                log_occupied <= '0;
                if (mem_wr_valid && !data_end) log_occupied[log_slot] <= 1'b1;
            end else begin
                if (log_full && enabled) log_occupied[log_full_slot] <= 1'b1;
                if (round_last) log_occupied[log_slot] <= 1'b0;
            end
            if (select_req) begin
                addr_queue[tail] <= next_addr;
                tail <= tail == PTR_W'(WR_OUTSTANDING-1) ? '0 : tail + 1'b1;
                mem_wr_req_addr <= next_addr;
                mem_wr_req_len <= MEM_LEN_W'((segment_bytes >> ALIGN) - 1'b1);
                last_byte <= byte_pos + segment_bytes - 8'(BEAT_BYTES);
                next_addr <= next_addr + MEM_AW'(segment_bytes);
                mem_wr_req_valid <= 1'b1;
                mem_wr_valid <= 1'b1;
            end
            if (addr_fire) mem_wr_req_valid <= 1'b0;
            if (data_end) mem_wr_valid <= 1'b0;
            if (wr_fire) begin
                byte_pos <= round_last ? '0 : byte_pos + 8'(BEAT_BYTES);
                if (round_last) round <= round + 1'b1;
            end
            if (resp_fire) head <= head == PTR_W'(WR_OUTSTANDING-1) ? '0 : head + 1'b1;
        end
    end
endmodule
