// Reads the lane coefficients of each drained column and single words of a layer record.
// Bank and row are the remainder and quotient of the segment number by the bank count.
module tinyllm_coef_read #(
    parameter int COEF_RD_LAT = tinyllm_pkg::COEF_RD_LAT,
    localparam int ROWS = tinyllm_pkg::ARR_ROWS, GROUPS = tinyllm_pkg::ARR_GROUPS,
    localparam int COL_W = tinyllm_pkg::COL_W, SEG_W = tinyllm_pkg::SEG_W,
    localparam int BANK_W = $clog2(ROWS), BROW_W = tinyllm_pkg::COEF_ROW_W
) (
    input logic clk, rst_n, clear,
    input logic item_valid,
    input tinyllm_pkg::drain_tag_t item_tag,
    input logic [COL_W-1:0] item_col,
    // Single words never coincide with items.
    input logic word_valid,
    input logic [tinyllm_pkg::LAYER_W-1:0] word_layer,
    input logic [SEG_W-1:0] word_segment,
    input logic [COL_W-1:0] word_col,
    output logic word_q_valid,
    output logic [31:0] word_q,
    output logic [tinyllm_pkg::LAYER_W-1:0] coef_rd_layer,
    output logic [ROWS-1:0] coef_rd_en,
    output logic [ROWS-1:0][tinyllm_pkg::COEF_ADDR_W-1:0] coef_rd_addr,
    input logic [ROWS-1:0][31:0] coef_q_data,
    output logic lm_rd_valid,
    output logic [COL_W+3:0] lm_rd_addr,
    input logic [GROUPS-1:0][31:0] lm_q_data,
    input logic [ROWS-1:0][22:0] qk_scale,
    output logic lane_valid,
    output logic [ROWS-1:0][15:0] lane_mul,
    output logic [ROWS-1:0][3:0] lane_shift,
    output logic prod_valid,
    output logic [GROUPS-1:0][18:0] prod
);
    import tinyllm_pkg::*;
    localparam int INNER = ROWS / GROUPS;
    localparam int A = 4 + COEF_RD_LAT;
    // Bank of lane 0 of the PV table. The other lanes follow in bank order.
    localparam int PV_BANK = SEG_PV % ROWS;
    typedef struct packed {
        logic lane, bank, lm, all, qk, spread, prod, word;
    } kind_t;
    typedef logic [2**SEG_W-1:0][BROW_W+BANK_W-1:0] divide_t;

    function automatic divide_t divide_table();
        for (int s = 0; s < 2**SEG_W; ++s)
            divide_table[s] = {BROW_W'(s / ROWS),BANK_W'(s % ROWS)};
    endfunction
    localparam divide_t DIVIDE = divide_table();

    function automatic logic [3:0] clamp_shift(input logic signed [6:0] s);
        if (s < 18) return 0;
        if (s > 33) return 15;
        return 4'(s - 7'sd18);
    endfunction
    function automatic logic [2:0] clamp_product_shift(input logic signed [6:0] s);
        if (s < 20) return 0;
        if (s > 27) return 7;
        return 3'(s - 7'sd20);
    endfunction

    kind_t next_kind, kind [1:A+1];
    logic second_read;
    logic [SEG_W-1:0] item_base, base, tile, segment;
    logic [LAYER_W-1:0] layer_1, layer_2, layer_3;
    logic [COL_W-1:0] col_1, col_2, col_3;
    logic [3:0] lm_block;
    (* rom_style = "distributed" *) logic [BROW_W+BANK_W-1:0] divided;
    logic [BROW_W-1:0] row;
    logic [BANK_W-1:0] bank;
    logic [ROWS-1:0] banks_next;
    logic [INNER-1:0][1:0] outer_next;
    logic [GROUPS-1:0][1:0] inner_next;
    // Selects of the two 3:1 levels: a bank group per inner position, then a position per group.
    logic [INNER-1:0][1:0] outer, outer_d;
    logic [GROUPS-1:0][1:0] inner, inner_d;
    logic [INNER-1:0][31:0] picked;
    logic [GROUPS-1:0][31:0] grouped, group_word;
    logic [ROWS-1:0][22:0] own_word;

    always_comb begin
        case (item_tag.op)
            OP_K: item_base = SEG_W'(SEG_K);
            OP_V: item_base = SEG_W'(SEG_V);
            OP_O: item_base = SEG_W'(SEG_O);
            OP_GATE: item_base = SEG_W'(SEG_GATE);
            OP_UP: item_base = SEG_W'(SEG_UP);
            OP_DOWN: item_base = SEG_W'(SEG_DOWN);
            OP_PV: item_base = SEG_W'(SEG_PV);
            default: item_base = '0;
        endcase
        next_kind = '0;
        next_kind.lane = item_valid;
        next_kind.qk = item_tag.op == OP_QK;
        next_kind.lm = item_valid && item_tag.op == OP_HEAD;
        next_kind.all = item_tag.op == OP_PV;
        next_kind.bank = item_valid && item_tag.op != OP_QK && item_tag.op != OP_HEAD;
        next_kind.spread = item_tag.split;
        if (word_valid) next_kind = '{bank:1'b1, word:1'b1, default:1'b0};
        if (second_read) next_kind = '{bank:1'b1, prod:1'b1, spread:kind[1].spread, default:1'b0};
    end
    // The product coefficients of an up column use the read slot after it, which is always free.
    always_ff @(posedge clk) begin
        second_read <= rst_n && !clear && item_valid && item_tag.op == OP_UP;
        kind[1] <= next_kind;
        for (int n = 2; n <= A+1; ++n) kind[n] <= kind[n-1];
        if (!rst_n || clear)
            for (int n = 1; n <= A+1; ++n)
                {kind[n].lane,kind[n].bank,kind[n].lm,kind[n].prod,kind[n].word} <= '0;
    end

    always_ff @(posedge clk) begin
        if (item_valid || word_valid) begin
            base <= word_valid ? word_segment : item_base;
            tile <= word_valid || item_tag.op == OP_PV ? '0 :
                    item_tag.split && item_tag.op != OP_HEAD ?
                    SEG_W'(item_tag.index[$clog2(FFN_TILES)-1:0]) * SEG_W'(GROUPS) :
                    SEG_W'(item_tag.index[$clog2(FFN_TILES)-1:0]);
            layer_1 <= word_valid ? word_layer : item_tag.layer;
            col_1 <= word_valid ? word_col : item_col;
        end else if (second_read) base <= SEG_W'(SEG_PRODUCT);
        segment <= base + tile;
        layer_2 <= layer_1;
        col_2 <= col_1;
        divided <= DIVIDE[segment];
        lm_block <= segment[3:0];
        layer_3 <= layer_2;
        col_3 <= col_2;
    end

    assign {row,bank} = divided;

    // Enables and selects as constant tables of the first bank and the spread flag.
    always_comb begin
        banks_next = '0;
        outer_next = '0;
        inner_next = '0;
        for (int first = 0; first < ROWS; ++first)
            if (bank == BANK_W'(first)) begin
                for (int b = 0; b < ROWS; ++b)
                    banks_next[b] = kind[3].spread ? (b + ROWS - first) % ROWS < GROUPS : b == first;
                for (int i = 0; i < INNER; ++i)
                    outer_next[i] = kind[3].spread ? 2'((first/INNER + int'(i < first%INNER)) % GROUPS) :
                                                     2'(first/INNER);
                for (int g = 0; g < GROUPS; ++g)
                    inner_next[g] = kind[3].spread ? 2'((first+g) % INNER) : 2'(first%INNER);
            end
        if (kind[3].all) banks_next = '1;
        if (kind[3].lm) inner_next = '1;
    end

    // Tables that spread over groups start at a bank that is a multiple of the inner
    // count, except the product table, whose last tile wraps into bank 0 of the next row.
    always_ff @(posedge clk) begin
        for (int b = 0; b < ROWS; ++b) begin
            coef_rd_en[b] <= rst_n && !clear && kind[3].bank && banks_next[b];
            if (kind[3].bank)
                coef_rd_addr[b] <= {layer_3[0],row + BROW_W'((kind[3].spread || (PV_BANK != 0 && kind[3].all)) &&
                                                        BANK_W'(b) < bank),col_3};
        end
        if (kind[3].bank) coef_rd_layer <= layer_3;
        lm_rd_valid <= rst_n && !clear && kind[3].lm;
        if (kind[3].lm) lm_rd_addr <= {lm_block,col_3};
        outer <= outer_next;
        inner <= inner_next;
    end
    tinyllm_delay #(.WIDTH(2*INNER+2*GROUPS), .LAT(COEF_RD_LAT)) select_delay (
        .clk, .in_data({outer,inner}), .out_data({outer_d,inner_d})
    );
    always_comb begin
        for (int i = 0; i < INNER; ++i)
            case (outer_d[i])
                2'd0: picked[i] = coef_q_data[i];
                2'd1: picked[i] = coef_q_data[INNER+i];
                default: picked[i] = coef_q_data[2*INNER+i];
            endcase
        for (int g = 0; g < GROUPS; ++g)
            case (inner_d[g])
                2'd0: grouped[g] = picked[0];
                2'd1: grouped[g] = picked[1];
                2'd2: grouped[g] = picked[2];
                default: grouped[g] = lm_q_data[g];
            endcase
    end
    always_ff @(posedge clk) begin
        if (kind[A].bank || kind[A].lm) group_word <= grouped;
        for (int m = 0; m < ROWS; ++m)
            if (kind[A].lane && (kind[A].all || kind[A].qk))
                own_word[m] <= kind[A].qk ? qk_scale[m] :
                               {coef_q_data[(m+PV_BANK)%ROWS][31:25],
                                coef_q_data[(m+PV_BANK)%ROWS][15:0]};
    end
    assign word_q_valid = kind[A+1].word;
    assign word_q = group_word[0];

    for (genvar m = 0; m < ROWS; ++m) begin : g_lane
        logic [22:0] word;
        assign word = kind[A+1].all || kind[A+1].qk ? own_word[m] :
                      {group_word[m/INNER][31:25],group_word[m/INNER][15:0]};
        always_ff @(posedge clk)
            if (kind[A+1].lane) begin
                lane_mul[m] <= word[15:0];
                lane_shift[m] <= clamp_shift($signed(word[22:16]));
            end
    end
    always_ff @(posedge clk) begin
        lane_valid <= rst_n && !clear && kind[A+1].lane;
        prod_valid <= rst_n && !clear && kind[A+1].prod;
        if (kind[A+1].prod)
            for (int g = 0; g < GROUPS; ++g)
                prod[g] <= {clamp_product_shift($signed(group_word[g][31:25])),group_word[g][15:0]};
    end
endmodule
