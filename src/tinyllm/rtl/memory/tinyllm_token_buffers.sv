// Two embedding records and two 192-byte logits segments, each in distributed RAM.
module tinyllm_token_buffers #(
    localparam int GROUPS = tinyllm_pkg::ARR_GROUPS, COLS = tinyllm_pkg::ARR_COLS,
    localparam int HIDDEN = tinyllm_pkg::MAX_HIDDEN, WORDS = HIDDEN / 64,
    localparam int WW = tinyllm_pkg::RECORD_WORD_W, GW = $clog2(GROUPS)
) (
    input logic clk, rst_n, kill,
    input logic record_valid, record_slot,
    input logic [WW-1:0] record_word,
    input logic [511:0] record_data,
    input logic record_rd_valid, record_rd_slot,
    input logic [tinyllm_pkg::HIDDEN_W-1:0] record_rd_index,
    output logic [1:0] record_ready,
    output logic record_q_valid,
    output logic [7:0] record_q_data,
    output logic [31:0] record_q_scale,
    output logic record_free, record_free_slot,
    input logic logits_enabled,
    input logic logits_valid, logits_slot,
    input logic [tinyllm_pkg::COL_W-1:0] logits_col,
    input logic [GROUPS-1:0][7:0] logits_data,
    output logic logits_ready,
    input logic [1:0] log_occupied,
    output logic log_full, log_full_slot,
    input logic log_slot,
    input logic [GW-1:0] log_word,
    output logic [511:0] log_data
);
    localparam int CHUNKS = COLS / 8;
    localparam int CW = tinyllm_pkg::COL_W;
    // The scale follows the codes in the last word of a record.
    (* ram_style = "distributed" *) logic [511:0] codes[2**(WW+1)];
    logic [511:0] code_word;
    logic [1:0][31:0] scale;
    logic read_fire, pending;

    assign code_word = codes[{record_rd_slot,WW'(record_rd_index >> 6)}];
    always_ff @(posedge clk)
        if (rst_n && !kill && record_valid && record_word < WW'(WORDS))
            codes[{record_slot,record_word}] <= record_data;

    assign read_fire = record_rd_valid && record_ready[record_rd_slot];
    assign record_free = read_fire && int'(record_rd_index) == HIDDEN-1 && rst_n && !kill;
    assign record_free_slot = record_rd_slot;
    assign record_q_valid = pending && rst_n && !kill;
    always_ff @(posedge clk) begin
        pending <= rst_n && !kill && read_fire;
        if (!rst_n || kill) record_ready <= '0;
        else begin
            if (record_free) record_ready[record_free_slot] <= 1'b0;
            if (record_valid && record_word == WW'(WORDS)) begin
                scale[record_slot] <= record_data[31:0];
                record_ready[record_slot] <= 1'b1;
            end
            if (read_fire) begin
                record_q_data <= code_word[8*record_rd_index[5:0]+:8];
                record_q_scale <= scale[record_rd_slot];
            end
        end
    end

    // Each group gathers eight columns into one chunk. Group g is delayed by g cycles, so
    // the chunks of a column share one write port; column 63 fills the segment.
    logic accept, wr_slot;
    logic [GROUPS:0] stage_valid, stage_slot;
    logic [GROUPS:0][CW-1:0] stage_col;
    logic [GROUPS-1:0] valid_q, slot_q;
    logic [GROUPS-1:0][CW-1:0] col_q;
    logic [GROUPS-1:0] chunk_done;
    logic [GROUPS-1:0][63:0] chunk_data;
    logic [CHUNKS-1:0] wr_chunk;
    logic [GW-1:0] wr_group;
    logic [63:0] wr_data;
    assign logits_ready = !log_occupied[logits_slot];
    assign accept = logits_enabled && logits_valid && logits_ready;
    assign stage_valid = {valid_q,accept};
    assign stage_slot = {slot_q,logits_slot};
    assign stage_col = {col_q,logits_col};
    always_ff @(posedge clk) begin
        valid_q <= rst_n && !kill ? stage_valid[GROUPS-1:0] : '0;
        slot_q <= stage_slot[GROUPS-1:0];
        col_q <= stage_col[GROUPS-1:0];
    end
    for (genvar g = 0; g < GROUPS; ++g) begin : g_group
        logic [7:0] code;
        logic [6:0][7:0] gathered;
        tinyllm_pipe #(.WIDTH(8), .LAT(g)) skew (
            .clk, .rst_n, .kill, .in_valid(accept), .in_data(logits_data[g]),
            .out_valid(), .out_data(code)
        );
        always_ff @(posedge clk) if (stage_valid[g]) gathered <= {code,gathered[6:1]};
        assign chunk_done[g] = stage_valid[g] && &stage_col[g][2:0];
        assign chunk_data[g] = {code,gathered};
    end
    always_ff @(posedge clk) begin
        wr_chunk <= '0;
        for (int g = 0; g < GROUPS; ++g)
            if (chunk_done[g]) begin
                wr_chunk <= rst_n && !kill ? CHUNKS'(1) << stage_col[g][CW-1:3] : '0;
                wr_group <= GW'(g);
                wr_slot <= stage_slot[g];
                wr_data <= chunk_data[g];
            end
    end
    for (genvar c = 0; c < CHUNKS; ++c) begin : g_chunk
        (* ram_style = "distributed" *) logic [63:0] logits[2**(GW+1)];
        always_ff @(posedge clk) if (wr_chunk[c]) logits[{wr_slot,wr_group}] <= wr_data;
        assign log_data[64*c+:64] = logits[{log_slot,log_word}];
    end
    // The last chunk is being written in this cycle.
    assign log_full = stage_valid[GROUPS] && &stage_col[GROUPS] && rst_n && !kill;
    assign log_full_slot = stage_slot[GROUPS];
endmodule
