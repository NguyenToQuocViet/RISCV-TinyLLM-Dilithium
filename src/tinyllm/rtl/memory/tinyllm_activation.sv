// Nine-bank activation memory. Port A reads; port B reads back or writes, reads first.
// Both ports use the same request depth, so accesses take effect in request order.
module tinyllm_activation #(
    parameter int A_LAT = tinyllm_pkg::A_LAT, B_LAT = tinyllm_pkg::B_LAT,
    localparam int LANES = tinyllm_pkg::ARR_ROWS,
    localparam int TW = tinyllm_pkg::TOKEN_W, KW = tinyllm_pkg::CHAN_W
) (
    input logic clk, rst_n, kill,
    input logic act_a_valid,
    output logic act_a_ready,
    input logic [2:0] act_a_region,
    input logic [TW-1:0] act_a_first,
    input logic [LANES-1:0] act_a_mask,
    input logic [KW-1:0] act_a_k,
    output logic act_q_valid,
    output logic [LANES-1:0][15:0] act_q_data,
    input logic act_b_valid,
    input logic [2:0] act_b_region,
    input logic [LANES-1:0] act_b_mask,
    input logic [LANES-1:0][TW-1:0] act_b_t,
    input logic [LANES-1:0][KW-1:0] act_b_k,
    output logic old_valid,
    output logic [LANES-1:0][15:0] old_data,
    input logic write_valid,
    output logic write_ready,
    input logic [2:0] write_region,
    input logic [LANES-1:0] write_mask,
    input logic [LANES-1:0][TW-1:0] write_t,
    input logic [LANES-1:0][KW-1:0] write_k,
    input logic [LANES-1:0][15:0] write_data
);
    localparam int URAM_LAT = tinyllm_pkg::URAM_LAT;
    localparam int REQ_LAT = 5;                 // request register and address path
    localparam int BW = $clog2(LANES);
    localparam int DEPTH_BANKS = tinyllm_pkg::ACT_BANKS, BANK_AW = tinyllm_pkg::ACT_ADDR_W;

    typedef struct packed {
        logic wr, heads, split;
        logic [2:0] region;
        logic [LANES-1:0] mask;
        logic [TW-1:0] token;
        logic [KW-1:0] channel;
    } request_t;
    request_t request[2], held[2];
    logic [1:0] request_valid, held_valid;
    logic [LANES-1:0][1:0] bank_en;
    logic [LANES-1:0][1:0][BANK_AW-1:0] bank_addr;
    logic [LANES-1:0][1:0][63:0] ram_data;
    logic [1:0][LANES-1:0][15:0] lanes;
    logic [LANES-1:0][BW-1:0] write_lane;
    logic [1:0] is_write;

    assign act_a_ready = 1'b1;
    assign write_ready = !act_b_valid;
    assign request_valid = {act_b_valid || write_valid,act_a_valid};
    assign request[0] = '{wr: 1'b0, heads: act_a_region == 2, split: 1'b0, region: act_a_region,
                          mask: act_a_mask, token: act_a_first, channel: act_a_k};
    // Neighbouring lanes in different tiles identify the layout (one head per lane, or
    // one tile per group). Lane 0 carries the first token and channel.
    always_comb begin
        request[1].wr = !act_b_valid;
        request[1].region = act_b_valid ? act_b_region : write_region;
        request[1].mask = act_b_valid ? act_b_mask : write_mask;
        request[1].token = act_b_valid ? act_b_t[0] : write_t[0];
        request[1].channel = act_b_valid ? act_b_k[0] : write_k[0];
        request[1].heads = act_b_valid ? act_b_k[1][tinyllm_pkg::COL_W] != act_b_k[0][tinyllm_pkg::COL_W] :
                                         write_k[1][tinyllm_pkg::COL_W] != write_k[0][tinyllm_pkg::COL_W];
        request[1].split = act_b_valid ?
            act_b_k[tinyllm_pkg::ARR_GROUP_ROWS][tinyllm_pkg::COL_W] != act_b_k[0][tinyllm_pkg::COL_W] :
            write_k[tinyllm_pkg::ARR_GROUP_ROWS][tinyllm_pkg::COL_W] != write_k[0][tinyllm_pkg::COL_W];
    end

    for (genvar p = 0; p < 2; ++p) begin : g_port
        logic [BW-1:0] rotation, rotation_q;
        logic [LANES-1:0][BW-1:0] bank_lane;
        logic [LANES-1:0] en;
        logic [LANES-1:0][BANK_AW-1:0] addr;
        always_ff @(posedge clk) begin
            held_valid[p] <= rst_n && !kill && request_valid[p];
            if (request_valid[p]) held[p] <= request[p];
        end
        tinyllm_activation_address address (
            .clk, .rst_n, .kill, .in_valid(held_valid[p]), .region(held[p].region),
            .heads(held[p].heads), .split(held[p].split), .token(held[p].token),
            .channel(held[p].channel), .mask(held[p].mask),
            .rotation, .bank_lane, .bank_en(en), .bank_addr(addr)
        );
        for (genvar b = 0; b < LANES; ++b) begin : g_request
            assign bank_en[b][p] = en[b];
            assign bank_addr[b][p] = addr[b];
        end
        if (p == 1) assign write_lane = bank_lane;
        tinyllm_pipe #(.LAT(REQ_LAT-1)) direction (
            .clk, .rst_n, .kill, .in_valid(held_valid[p]), .in_data(held[p].wr),
            .out_valid(), .out_data(is_write[p])
        );

        // Return path: one code from each bank word, then banks back to lanes. The banks
        // span the die, so the rotation takes two steps: by threes, then by 0 to 2.
        localparam int LAT = p == 0 ? A_LAT : B_LAT;
        localparam int EXTRA = LAT - REQ_LAT - URAM_LAT - 3;
        typedef struct packed {
            logic narrow, heads;
            logic [2:0] byte_sel;
            logic [LANES-1:0] mask;
        } return_t;
        return_t back;
        logic back_valid, code_valid, turned_valid, lanes_valid;
        logic [LANES-1:0][15:0] codes, turned;
        logic [1:0] threes, ones, ones_t;
        return_t held_c, held_t;
        tinyllm_pipe #(.WIDTH($bits(return_t)), .LAT(REQ_LAT-1+URAM_LAT)) back_pipe (
            .clk, .rst_n, .kill, .in_valid(held_valid[p] && !held[p].wr),
            .in_data({held[p].region == 3'd2,held[p].heads,
                      held[p].region == 3'd2 ? held[p].channel[2:0] : {held[p].channel[1:0],1'b0},
                      held[p].mask}),
            .out_valid(back_valid), .out_data(back)
        );
        tinyllm_pipe #(.WIDTH(BW), .LAT(URAM_LAT+2)) rotation_pipe (
            .clk, .rst_n, .kill, .in_valid(1'b1), .in_data(rotation),
            .out_valid(), .out_data(rotation_q)
        );
        for (genvar m = 0; m < LANES; ++m) begin : g_lane
            localparam int SWIZZLED = 3*(m % 3) + (m/3) % 3;
            logic [15:0] code;
            assign code = turned[((held_t.heads ? SWIZZLED : m) + int'(ones_t)) % LANES];
            always_ff @(posedge clk) begin
                if (back_valid) codes[m] <= 16'(ram_data[m][p] >> {back.byte_sel,3'b0});
                if (code_valid) turned[m] <= codes[(m + 3*int'(threes)) % LANES];
                if (turned_valid)
                    lanes[p][m] <= !held_t.mask[m] ? '0 : held_t.narrow ? 16'($signed(code[7:0])) : code;
            end
        end
        always_ff @(posedge clk) begin
            code_valid <= rst_n && !kill && back_valid;
            turned_valid <= rst_n && !kill && code_valid;
            lanes_valid <= rst_n && !kill && turned_valid;
            if (back_valid) begin
                held_c <= back;
                threes <= 2'(int'(rotation_q) / 3);
                ones <= 2'(int'(rotation_q) % 3);
            end
            if (code_valid) {held_t,ones_t} <= {held_c,ones};
        end
        if (p == 0) begin : g_a
            tinyllm_pipe #(.WIDTH(16*LANES), .LAT(EXTRA)) result (
                .clk, .rst_n, .kill, .in_valid(lanes_valid), .in_data(lanes[p]),
                .out_valid(act_q_valid), .out_data(act_q_data)
            );
        end else begin : g_b
            tinyllm_pipe #(.WIDTH(16*LANES), .LAT(EXTRA)) result (
                .clk, .rst_n, .kill, .in_valid(lanes_valid), .in_data(lanes[p]),
                .out_valid(old_valid), .out_data(old_data)
            );
        end
    end

    // Write data waits for the address path, then each bank picks its lane.
    logic [LANES-1:0][15:0] data_0, data_1, data_2, data_3;
    logic [2:0] byte_0, byte_1, byte_2, byte_3;
    logic narrow_0, narrow_1, narrow_2, narrow_3;
    logic [7:0] bank_mask;
    assign narrow_0 = held[1].region == 2;
    assign byte_0 = narrow_0 ? held[1].channel[2:0] : {held[1].channel[1:0],1'b0};
    always_ff @(posedge clk) begin
        if (write_valid && write_ready) data_0 <= write_data;
        {data_3,data_2,data_1} <= {data_2,data_1,data_0};
        {narrow_3,byte_3,narrow_2,byte_2,narrow_1,byte_1} <=
            {narrow_2,byte_2,narrow_1,byte_1,narrow_0,byte_0};
        bank_mask <= (narrow_3 ? 8'b1 : 8'b11) << byte_3;
    end
    for (genvar b = 0; b < LANES; ++b) begin : g_bank
        logic [15:0] code;
        always_ff @(posedge clk) begin
            code <= data_3[write_lane[b]];
            if (narrow_3) code[15:8] <= data_3[write_lane[b]][7:0];
        end
        tinyllm_uram_bank #(.DEPTH_BANKS(DEPTH_BANKS), .LAT(URAM_LAT), .WRITE_ALWAYS(1)) ram (
            .clk, .rst_n, .kill, .req_valid(bank_en[b]), .wr({is_write[1],1'b0}),
            .addr(bank_addr[b]), .wr_mask({bank_mask,8'b0}), .wr_data({{4{code}},64'b0}),
            .out_valid(), .out_data(ram_data[b])
        );
    end
endmodule
