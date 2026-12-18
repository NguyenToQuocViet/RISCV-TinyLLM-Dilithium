// Select, reserve and route in-order read bursts.
module tinyllm_dma_read #(
    parameter int MEM_DW = 512, MEM_AW = 31, RD_OUTSTANDING = 8, DMA_STAGE_WORDS = 64,
    localparam int MEM_LEN_W = $clog2(32768/MEM_DW)
) (
    input logic clk, rst_n, kill, draining,
    input logic [4:0] eligible,
    input logic [4:0][MEM_AW-1:0] req_addr,
    input logic [4:0][12:0] req_bytes,
    input logic [4:0][17:0] req_offset,
    input logic [4:0][1:0] req_bank,
    input logic [4:0] req_narrow,
    output logic [4:0] select_req,
    output logic w_full,
    input logic w_wait_space,
    output logic mem_rd_req_valid,
    input logic mem_rd_req_ready,
    output logic [MEM_AW-1:0] mem_rd_req_addr,
    output logic [MEM_LEN_W-1:0] mem_rd_req_len,
    input logic mem_rd_valid, mem_rd_last,
    input logic [MEM_DW-1:0] mem_rd_data,
    input logic [1:0] mem_rd_err,
    output logic mem_rd_ready,
    output logic rd_fire, rd_pending, rd_fault, quiet_after,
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
    output logic [31:0] narrow_data
);
    localparam int BEAT_BYTES = MEM_DW / 8;
    localparam int SUB_BEATS = 512 / MEM_DW;
    localparam int SUB_W = SUB_BEATS == 1 ? 1 : $clog2(SUB_BEATS);
    localparam int PTR_W = RD_OUTSTANDING == 1 ? 1 : $clog2(RD_OUTSTANDING);
    localparam int COUNT_W = $clog2(RD_OUTSTANDING + 1);
    localparam int STAGE_PTR_W = $clog2(DMA_STAGE_WORDS);
    localparam int STAGE_COUNT_W = $clog2(DMA_STAGE_WORDS + 1);

    typedef struct packed {
        logic [MEM_AW-1:0] addr;
        logic [MEM_LEN_W-1:0] len;
        logic [17:0] offset;
        logic [2:0] flow;
        logic [1:0] bank;
        logic narrow;
    } request_t;
    typedef struct packed {
        logic [511:0] data;
        logic [11:0] pos;
        logic [2:0] flow;
        logic [1:0] bank;
    } word_t;

    request_t request, candidate, queue[RD_OUTSTANDING], head;
    logic [PTR_W-1:0] rd_head, rd_tail;
    logic [COUNT_W-1:0] count, count_next;
    logic pending_next, req_fire, last_fire;
    logic [12:0] response_offset;
    logic [17:0] byte_pos;
    logic [SUB_W-1:0] subword;
    logic [511:0] assembled;
    logic [511:0] partial;
    word_t assembled_word;
    logic assembled_narrow, assembled_valid, assemble;
    logic [4:0][6:0] reserve;
    logic [6:0] selected_reserve;
    logic can_select, higher_ready;

    (* ram_style = "distributed" *) word_t stage[DMA_STAGE_WORDS];
    logic [STAGE_PTR_W-1:0] stage_head, stage_tail;
    logic [STAGE_COUNT_W-1:0] stage_count, stage_held;
    logic stage_push, stage_pop, stage_empty_after;
    word_t serializer;
    logic serializer_valid;
    logic [3:0] serializer_index;

    function automatic logic [PTR_W-1:0] step_request(input logic [PTR_W-1:0] pos);
        return pos == PTR_W'(RD_OUTSTANDING-1) ? '0 : pos + 1'b1;
    endfunction

    function automatic logic [STAGE_PTR_W-1:0] step_stage(input logic [STAGE_PTR_W-1:0] pos);
        return pos == STAGE_PTR_W'(DMA_STAGE_WORDS-1) ? '0 : pos + 1'b1;
    endfunction

    assign can_select = rst_n && !kill && !draining && !mem_rd_req_valid &&
                        count < COUNT_W'(RD_OUTSTANDING);
    always_comb begin
        candidate = '0;
        selected_reserve = '0;
        select_req = '0;
        higher_ready = 1'b0;
        for (int flow = 0; flow < 5; ++flow) begin
            // The shared partial word at a descriptor page boundary was
            // already reserved by the preceding burst.
            reserve[flow] = req_narrow[flow] ?
                7'((14'(req_offset[flow][5:0]) + 14'(req_bytes[flow]) + 14'd63) >> 6)
                - 7'(req_offset[flow][5:0] != 0) : '0;
            if (!higher_ready && eligible[flow]
                    && int'(stage_held) + int'(reserve[flow]) <= DMA_STAGE_WORDS) begin
                if (can_select) select_req[flow] = 1'b1;
                higher_ready = 1'b1;
                candidate.addr = req_addr[flow];
                candidate.len = MEM_LEN_W'((req_bytes[flow] >> $clog2(BEAT_BYTES)) - 1'b1);
                candidate.offset = req_offset[flow];
                candidate.flow = 3'(flow);
                candidate.bank = req_bank[flow];
                candidate.narrow = req_narrow[flow];
                selected_reserve = reserve[flow];
            end
        end
    end

    assign w_full = can_select && !higher_ready && w_wait_space;
    assign mem_rd_req_addr = request.addr;
    assign mem_rd_req_len = request.len;
    assign req_fire = mem_rd_req_valid && mem_rd_req_ready;
    assign mem_rd_ready = rst_n;
    assign rd_fire = mem_rd_valid && mem_rd_ready;
    assign last_fire = rd_fire && mem_rd_last;
    assign head = queue[rd_head];
    assign rd_addr = head.addr;
    assign rd_pending = count != 0;
    assign rd_fault = rd_fire && mem_rd_err != 0;
    assign count_next = count + COUNT_W'(req_fire) - COUNT_W'(last_fire);
    assign pending_next = (mem_rd_req_valid && !req_fire) || (|select_req);

    assign byte_pos = head.offset + 18'(response_offset);
    assign subword = SUB_BEATS == 1 ? '0 : SUB_W'(byte_pos[5:0] >> $clog2(BEAT_BYTES));
    always_comb begin
        assembled = partial;
        assembled[subword*MEM_DW+:MEM_DW] = mem_rd_data;
    end
    assign assemble = rd_fire && !kill && !draining && subword == SUB_W'(SUB_BEATS-1);

    assign word_valid = assembled_valid && !assembled_narrow && !kill;
    assign word_flow = assembled_word.flow;
    assign word_bank = assembled_word.bank;
    assign word_pos = assembled_word.pos;
    assign word_data = assembled_word.data;
    assign stage_push = assembled_valid && assembled_narrow && !kill;
    assign stage_pop = stage_count != 0 && (!serializer_valid || serializer_index == 15);
    assign narrow_valid = serializer_valid;
    assign narrow_data = serializer.data[serializer_index*32+:32];
    assign narrow_index = {serializer.pos, serializer_index};
    assign narrow_flow = serializer.flow;
    assign narrow_bank = serializer.bank;

    assign stage_empty_after = stage_count == 0 && (!serializer_valid || serializer_index == 15);
    assign quiet_after = !pending_next && count_next == 0 &&
        (draining || (!assemble && !stage_push && stage_empty_after));

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            mem_rd_req_valid <= 1'b0;
            rd_head <= '0;
            rd_tail <= '0;
            count <= '0;
            response_offset <= '0;
        end else begin
            mem_rd_req_valid <= pending_next;
            count <= count_next;
            if (|select_req) request <= candidate;
            if (req_fire) begin
                queue[rd_tail] <= request;
                rd_tail <= step_request(rd_tail);
            end
            if (rd_fire)
                response_offset <= last_fire ? 13'd0 : response_offset + 13'(BEAT_BYTES);
            if (last_fire) rd_head <= step_request(rd_head);
        end

        if (!rst_n || kill) begin
            assembled_valid <= 1'b0;
            stage_head <= '0;
            stage_tail <= '0;
            stage_count <= '0;
            stage_held <= '0;
            serializer_valid <= 1'b0;
            serializer_index <= '0;
        end else begin
            assembled_valid <= assemble;
            if (rd_fire && !draining) partial <= assembled;
            if (assemble) begin
                assembled_word <= '{data:assembled, pos:byte_pos[17:6], flow:head.flow, bank:head.bank};
                assembled_narrow <= head.narrow;
            end
            stage_count <= stage_count + STAGE_COUNT_W'(stage_push) - STAGE_COUNT_W'(stage_pop);
            stage_held <= stage_held + (|select_req ? STAGE_COUNT_W'(selected_reserve) : '0)
                                     - STAGE_COUNT_W'(stage_pop);
            if (stage_push) begin
                stage[stage_tail] <= assembled_word;
                stage_tail <= step_stage(stage_tail);
            end
            if (stage_pop) begin
                serializer <= stage[stage_head];
                serializer_valid <= 1'b1;
                serializer_index <= '0;
                stage_head <= step_stage(stage_head);
            end else if (serializer_valid) begin
                serializer_index <= serializer_index + 1'b1;
                if (serializer_index == 15) serializer_valid <= 1'b0;
            end
        end
    end
endmodule
