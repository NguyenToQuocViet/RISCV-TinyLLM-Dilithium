module tinyllm_token_buffers (
    input logic clk, rst_n, kill,
    input logic record_valid, record_slot,
    input logic [3:0] record_word,
    input logic [511:0] record_data,
    input logic record_rd_valid, record_rd_slot,
    input logic [9:0] record_rd_index,
    output logic [1:0] record_ready,
    output logic record_q_valid,
    output logic [7:0] record_q_data,
    output logic [31:0] record_q_scale,
    output logic record_free, record_free_slot,
    input logic logits_enabled,
    input logic logits_valid, logits_slot,
    input logic [5:0] logits_col,
    input logic [2:0][7:0] logits_data,
    output logic logits_ready,
    input logic [1:0] log_occupied,
    output logic log_full, log_full_slot,
    input logic log_slot,
    input logic [1:0] log_word,
    output logic [511:0] log_data
);
    (* ram_style = "distributed" *) logic [511:0] codes[32];
    logic [511:0] code_word;
    logic [1:0][31:0] scale;
    logic [1:0][2:0][63:0][7:0] logits;
    logic read_fire, pending;

    assign code_word = codes[{record_rd_slot,record_rd_index[9:6]}];
    always_ff @(posedge clk)
        if (rst_n && !kill && record_valid && record_word < 9)
            codes[{record_slot,record_word}] <= record_data;

    assign read_fire = record_rd_valid && record_ready[record_rd_slot];
    assign record_free = read_fire && record_rd_index == 575 && rst_n && !kill;
    assign record_free_slot = record_rd_slot;
    assign record_q_valid = pending && rst_n && !kill;
    assign logits_ready = !log_occupied[logits_slot];
    assign log_full = logits_enabled && logits_valid && logits_ready && logits_col == 63 && rst_n && !kill;
    assign log_full_slot = logits_slot;
    assign log_data = logits[log_slot][log_word];

    always_ff @(posedge clk) begin
        pending <= rst_n && !kill && read_fire;
        if (!rst_n || kill) record_ready <= '0;
        else begin
            if (record_free) record_ready[record_free_slot] <= 1'b0;
            if (record_valid && record_word == 9) begin
                scale[record_slot] <= record_data[31:0];
                record_ready[record_slot] <= 1'b1;
            end
            if (read_fire) begin
                record_q_data <= code_word[8*record_rd_index[5:0]+:8];
                record_q_scale <= scale[record_rd_slot];
            end
            if (logits_enabled && logits_valid && logits_ready)
                for (int g = 0; g < 3; ++g) logits[logits_slot][g][logits_col] <= logits_data[g];
        end
    end
endmodule
