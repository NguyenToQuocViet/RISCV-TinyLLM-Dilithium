// Running maximum over the logits. A tie keeps the smallest token ID.
module tinyllm_argmax #(
    parameter int ARG_LAT = 1
) (
    input logic clk, rst_n, clear,
    input logic logits_enabled,
    input logic [$clog2(tinyllm_pkg::MAX_VOCAB+1)-1:0] vocab,
    input logic [tinyllm_pkg::TILE_W-1:0] round_index,
    input logic reserve,
    output logic slot_ready,
    input logic log_free, log_free_slot,
    input logic sat_valid,
    input tinyllm_pkg::pp_item_t sat,
    output logic item_done,
    output tinyllm_pkg::compute_req_t req
);
    import tinyllm_pkg::*;
    localparam int GW = $clog2(ARR_GROUPS);
    localparam int ID_TILE_W = ID_W - COL_W;
    logic item_valid, slot, first, round_start, last;
    logic [COL_W-1:0] item_col, col;
    logic [TILE_W-1:0] index;
    logic [ARR_GROUPS-1:0][7:0] sat_scores, item_scores, scores;
    logic [1:0] occupied;
    logic signed [7:0] winner, best, next_winner;
    logic [GW-1:0] group, best_group, next_group;
    logic [ID_TILE_W-1:0] first_tile, tile;
    logic same_round, replace;
    logic [ID_W-1:0] best_id;

    assign slot_ready = !logits_enabled || !occupied[round_index[0]];
    for (genvar g = 0; g < ARR_GROUPS; ++g) assign sat_scores[g] = sat.data[ARR_GROUP_ROWS*g][7:0];
    tinyllm_pipe #(.WIDTH(TILE_W+COL_W+8*ARR_GROUPS), .LAT(ARG_LAT-1)) update_delay (
        .clk, .rst_n, .kill(clear), .in_valid(sat_valid),
        .in_data({sat.tag.index,sat.col,sat_scores}),
        .out_valid(item_valid), .out_data({index,item_col,item_scores})
    );

    // The best group of the column first. The update compares it with the running best.
    always_comb begin
        next_winner = $signed(item_scores[0]);
        next_group = 0;
        for (int g = 1; g < ARR_GROUPS; ++g)
            if ($signed(item_scores[g]) > next_winner) begin
                next_winner = $signed(item_scores[g]);
                next_group = GW'(g);
            end
    end
    assign first_tile = ID_TILE_W'(index) * ID_TILE_W'(ARR_GROUPS);
    always_ff @(posedge clk) begin
        item_done <= rst_n && !clear && item_valid;
        if (item_valid) begin
            winner <= next_winner;
            group <= next_group;
            scores <= item_scores;
            tile <= first_tile;
            col <= item_col;
            slot <= index[0];
            round_start <= item_col == 0;
            first <= index == 0 && item_col == 0;
            last <= (&item_col) && $bits(vocab)'({first_tile,COL_W'(0)}) +
                    $bits(vocab)'(ARR_GROUPS*ARR_COLS) == vocab;
        end
    end

    // IDs grow with the round, the group and the column in that order, so only a
    // lower group in the round of the current best can tie with a smaller ID.
    assign replace = first || winner > best ||
        (winner == best && same_round && !round_start && group < best_group);
    always_ff @(posedge clk) begin
        if (!rst_n || clear) begin
            occupied <= 0;
            best_id <= 0;
        end else begin
            if (log_free) occupied[log_free_slot] <= 0;
            if (reserve && logits_enabled) occupied[round_index[0]] <= 1;
            if (item_done && replace) best_id <= {tile + ID_TILE_W'(group),col};
        end
        if (item_done) begin
            if (replace) begin
                best <= winner;
                best_group <= group;
            end
            same_round <= replace || (same_round && !round_start);
        end
    end
    always_comb begin
        req = '0;
        req.best_id = best_id;
        req.logits_valid = logits_enabled && item_done;
        req.logits_slot = slot;
        req.logits_col = col;
        req.logits_data = scores;
        req.arg_done = item_done && last;
    end
endmodule
