module tinyllm_argmax #(
    parameter int ARG_LAT = 1
) (
    input logic clk, rst_n, clear,
    input logic logits_enabled,
    input logic [15:0] vocab,
    input logic [7:0] round_index,
    input logic reserve,
    output logic slot_ready,
    input logic log_free, log_free_slot,
    input logic sat_valid,
    input tinyllm_pkg::pp_item_t sat,
    output logic item_done,
    output tinyllm_pkg::compute_req_t req
);
    import tinyllm_pkg::*;
    pp_item_t item;
    logic [1:0] occupied;
    logic signed [7:0] best, next_best;
    logic [15:0] best_id, next_id;

    assign slot_ready = !logits_enabled || !occupied[round_index[0]];
    tinyllm_pipe #(.WIDTH($bits(pp_item_t)), .LAT(ARG_LAT)) update_delay (
        .clk, .rst_n, .kill(clear), .in_valid(sat_valid), .in_data(sat),
        .out_valid(item_done), .out_data(item)
    );
    always_comb begin
        next_best = best;
        next_id = best_id;
        req = '0;
        req.best_id = best_id;
        req.logits_valid = logits_enabled && item_done;
        req.logits_slot = item.tag.index[0];
        req.logits_col = item.col;
        req.arg_done = item_done && item.col == 63 && (16'(item.tag.index)+16'd1)*16'd192 == vocab;
        for (int g = 0; g < 3; ++g) begin
            logic [15:0] id;
            logic signed [7:0] score;
            id = 16'(item.tag.index)*16'd192 + 16'(g*64) + 16'(item.col);
            score = $signed(item.data[3*g][7:0]);
            req.logits_data[g] = score;
            if ((item.tag.index == 0 && item.col == 0 && g == 0) ||
                score > next_best || (score == next_best && id < next_id)) begin
                next_best = score;
                next_id = id;
            end
        end
    end
    always_ff @(posedge clk) begin
        if (!rst_n || clear) begin
            occupied <= 0;
            best_id <= 0;
            best <= -128;
        end else begin
            if (log_free) occupied[log_free_slot] <= 0;
            if (reserve && logits_enabled) occupied[round_index[0]] <= 1;
            if (item_done) begin
                best <= next_best;
                best_id <= next_id;
            end
        end
    end
endmodule
