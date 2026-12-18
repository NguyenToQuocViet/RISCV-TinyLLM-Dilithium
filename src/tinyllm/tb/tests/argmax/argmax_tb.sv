module argmax_tb (
    input logic clk, rst_n, clear, enabled,
    input logic [7:0] round_index,
    input logic [5:0] column,
    input logic reserve, log_free, log_free_slot, valid,
    input logic [2:0][7:0] codes,
    output logic slot_ready, item_done, arg_done, logits_valid,
    output logic [15:0] best_id
);
    import tinyllm_pkg::*;
    pp_item_t sat;
    compute_req_t req;
    always_comb begin
        sat = '0;
        sat.tag.op = OP_HEAD;
        sat.tag.index = round_index;
        sat.col = column;
        for (int g=0; g<3; ++g) sat.data[3*g] = 16'($signed(codes[g]));
    end
    tinyllm_argmax #(.ARG_LAT(3)) dut (
        .clk, .rst_n, .clear, .logits_enabled(enabled), .vocab(16'd384),
        .round_index, .reserve, .slot_ready, .log_free, .log_free_slot,
        .sat_valid(valid), .sat, .item_done, .req
    );
    assign arg_done = req.arg_done;
    assign best_id = req.best_id;
    assign logits_valid = req.logits_valid;
endmodule
