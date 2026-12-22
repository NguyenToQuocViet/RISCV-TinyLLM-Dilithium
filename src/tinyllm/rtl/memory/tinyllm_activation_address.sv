// Address path of one activation port. Lanes hold elements of one dimension laid out as
// ROWS (tokens first..first+8, one channel), SPLIT (tokens first..first+2 in three
// groups, group g one tile further) or HEADS (one token, lane m in tile m). Lane 0 gives
// the first element. All enabled lanes share floor(token / 9).
// Stages: divide the token and reduce the channel mod 9; row address and rotation;
// lane and tile of each bank; address and enable of each bank.
module tinyllm_activation_address #(
    localparam int BANKS = tinyllm_pkg::ARR_ROWS, BW = $clog2(BANKS),
    localparam int AW = tinyllm_pkg::ACT_ADDR_W
) (
    input logic clk, rst_n, kill,
    input logic in_valid,
    input logic [2:0] region,
    input logic heads, split,
    input logic [tinyllm_pkg::TOKEN_W-1:0] token,
    input logic [tinyllm_pkg::CHAN_W-1:0] channel,
    input logic [BANKS-1:0] mask,
    // Rotation after two stages: lane m is in bank (rotation + m) mod 9, or
    // (rotation + F(m)) mod 9 for HEADS.
    output logic [BW-1:0] rotation,
    // Lane served by each bank after three stages, and its registered request after four.
    output logic [BANKS-1:0][BW-1:0] bank_lane,
    output logic [BANKS-1:0] bank_en,
    output logic [BANKS-1:0][AW-1:0] bank_addr
);
    import tinyllm_pkg::*;
    localparam int TILE_BITS = CHAN_W - COL_W;
    localparam int ROW_WIDE = MAX_HIDDEN / 4, ROW_NARROW = MAX_HIDDEN / 8, ROW_PRODUCT = MAX_FFN / 4;
    localparam int BASE_LINEAR = ACT_BLOCKS * ROW_WIDE;
    localparam int BASE_Q = 2 * BASE_LINEAR, BASE_PRODUCT = BASE_Q;
    localparam int BASE_CONTEXT = BASE_Q + ACT_BLOCKS * ROW_NARROW;

    // F(j) = 3 (j mod 3) + floor(j / 3) mod 3, its own inverse below 9.
    function automatic logic [BW-1:0] swizzle(input int j);
        return BW'(3*(j % 3) + (j/3) % 3);
    endfunction
    function automatic logic [BW-1:0] add_mod(input logic [BW-1:0] a, b);
        logic [BW:0] sum;
        sum = {1'b0,a} + {1'b0,b};
        return BW'(sum >= (BW+1)'(BANKS) ? sum - (BW+1)'(BANKS) : sum);
    endfunction

    typedef struct packed {
        logic valid, heads, split;
        logic [BANKS-1:0] mask;
    } step_t;
    step_t s1, s2;
    logic valid_3;
    logic [BANKS-1:0] mask_3;
    logic [$clog2(ACT_BLOCKS)-1:0] block;
    logic [BW-1:0] token_rem, channel_rem;
    logic [2:0] region_1;
    logic [CHAN_W-1:0] channel_1;
    logic narrow_1, narrow_2, narrow_3;
    logic [AW-1:0] row_base, row_word, word_2, word_3;

    always_comb begin
        case (region_1)
            0: row_base = '0;
            1: row_base = AW'(BASE_LINEAR);
            2, 4: row_base = AW'(BASE_Q);
            default: row_base = AW'(BASE_CONTEXT);
        endcase
        narrow_1 = region_1 == 2;
        row_word = AW'(int'(block) * (narrow_1 ? ROW_NARROW : region_1 == 4 ? ROW_PRODUCT : ROW_WIDE));
    end
    always_ff @(posedge clk) begin
        s1.valid <= rst_n && !kill && in_valid;
        s2.valid <= rst_n && !kill && s1.valid;
        valid_3 <= rst_n && !kill && s2.valid;
        if (in_valid) begin
            {s1.heads,s1.split,s1.mask} <= {heads,split,mask};
            region_1 <= region;
            channel_1 <= channel;
            block <= $bits(block)'(int'(token) / BANKS);
            token_rem <= BW'(int'(token) % BANKS);
            channel_rem <= BW'((int'(channel[COL_W-1:0]) + int'(swizzle(int'(channel[CHAN_W-1:COL_W])))) % BANKS);
        end
        if (s1.valid) begin
            {s2.heads,s2.split,s2.mask} <= {s1.heads,s1.split,s1.mask};
            narrow_2 <= narrow_1;
            word_2 <= row_base + row_word + (AW'(channel_1) >> (narrow_1 ? 3 : 2));
            rotation <= add_mod(token_rem,channel_rem);
        end
        mask_3 <= s2.mask;
        narrow_3 <= narrow_2;
        word_3 <= word_2;
    end
    for (genvar b = 0; b < BANKS; ++b) begin : g_bank
        logic [BW-1:0] position, lane, tile_3;
        // Position b - rotation of the rotated lanes sits in this bank.
        assign position = BW'(b) >= rotation ? BW'(b) - rotation : BW'(b + BANKS) - rotation;
        assign lane = s2.heads ? swizzle(int'(position)) : position;
        always_ff @(posedge clk) begin
            bank_lane[b] <= lane;
            tile_3 <= s2.heads ? lane : s2.split ? BW'(int'(position) / ARR_GROUP_ROWS) : '0;
            bank_en[b] <= rst_n && !kill && valid_3 && mask_3[bank_lane[b]];
            bank_addr[b] <= word_3 + (narrow_3 ? AW'(tile_3) << 3 : AW'(tile_3) << 4);
        end
    end
endmodule
