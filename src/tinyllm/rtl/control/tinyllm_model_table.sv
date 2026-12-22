module tinyllm_model_table #(
    parameter int MEM_AW = tinyllm_pkg::MEM_AW,
    localparam int LAYER_W = tinyllm_pkg::LAYER_W,
    localparam int PAGE_W = (MEM_AW < 64 ? MEM_AW : 64) - 12,
    localparam int CMP_W = (MEM_AW > 64 ? MEM_AW : 64) - 11
) (
    input logic clk, rst_n, cmd_fire, reload,
    input logic [MEM_AW-1:0] model_addr,
    input logic desc_valid,
    input logic [31:0] desc_data,
    output logic desc_ok, desc_bad,
    output tinyllm_pkg::model_params_t model,
    output logic [3:0][MEM_AW-1:0] root_addr,
    input logic lookup_valid,
    input logic [LAYER_W+2:0] lookup_u,
    output logic page_valid,
    output logic [MEM_AW-1:0] page_addr
);
    import tinyllm_pkg::*;
    localparam int ENTRIES = 8*MAX_LAYERS + 4;
    localparam int ENTRY_BEGIN = 16;
    localparam int ENTRY_END = ENTRY_BEGIN + 4*ENTRIES;
    localparam int HIDDEN_PAGES = MAX_HIDDEN / 64;
    localparam logic [CMP_W-1:0] LIMIT = {{(CMP_W-1){1'b0}}, 1'b1} << (MEM_AW - 12);
    if (ENTRY_END > PAGE_WORDS) $error("descriptor format 1 holds at most 31 layers");

    logic [9:0] index;
    logic invalid, header_word, header_bad, last_word;
    logic [31:0] header_expected;

    // One entry spans four words. Its checks take the two cycles after its last
    // word, while the next entry overwrites these registers one word at a time.
    logic [3:0] kind;
    logic [LAYER_W-1:0] layer;
    logic [51:0] page;
    logic [PAGE_W-1:0] size_pages;
    logic [CMP_W-1:0] first, entry_end, previous_end, table_first, table_last;
    logic table_split, format_bad, align_bad, range_bad, size_bad;
    logic entry_done, entry_checked, entry_bad, entry_ok;
    logic [LAYER_W+2:0] entry_u;
    logic entry_global;
    logic [MAX_LAYERS-1:0][7:0] seen;
    logic [3:0] global_seen;
    logic [3:0][PAGE_W-1:0] global_page;
    logic [PAGE_W-1:0] layer_page;

    always_comb begin
        case (index)
            0: header_expected = 32'h4d4c4c54;
            1: header_expected = 1;
            2: header_expected = PAGE_BYTES;
            3: header_expected = ENTRIES;
            4: header_expected = MAX_LAYERS;
            5: header_expected = MAX_HIDDEN;
            6: header_expected = MAX_FFN;
            7: header_expected = MAX_HEADS;
            8: header_expected = MAX_KV_HEADS;
            9: header_expected = HEAD_DIM;
            10: header_expected = MAX_VOCAB;
            default: header_expected = 0;
        endcase
        case (kind)
            0, 3: size_pages = PAGE_W'(MAX_HEADS * HIDDEN_PAGES);
            1, 2: size_pages = PAGE_W'(MAX_KV_HEADS * HIDDEN_PAGES);
            4, 5, 6: size_pages = PAGE_W'(MAX_FFN / 64 * HIDDEN_PAGES);
            7: size_pages = PAGE_W'(COEF_PAGES);
            8: size_pages = PAGE_W'(HEAD_PAGES);
            9: size_pages = PAGE_W'(LM_COEF_PAGES);
            10: size_pages = PAGE_W'(MAX_VOCAB / 64 * EMB_BYTES / 64);
            default: size_pages = PAGE_W'(GLOBAL_WORDS / PAGE_WORDS);
        endcase
    end
    assign header_word = index < 10'(ENTRY_BEGIN) || index >= 10'(ENTRY_END);
    assign first = CMP_W'(page[PAGE_W-1:0]);
    assign entry_ok = entry_checked && !entry_bad;

    assign page_addr = MEM_AW'({layer_page,12'b0});
    for (genvar i = 0; i < 4; ++i) begin : g_root
        assign root_addr[i] = MEM_AW'({global_page[i],12'b0});
    end

    tinyllm_bram_sdp #(.DEPTH(2**(LAYER_W+3)), .WIDTH(PAGE_W)) addresses (
        .clk, .rst_n, .kill(1'b0), .wr_valid(entry_ok && !entry_global),
        .wr_addr(entry_u), .wr_data(page[PAGE_W-1:0]),
        .rd_valid(lookup_valid), .rd_addr(lookup_u), .out_valid(page_valid), .out_data(layer_page)
    );

    always_ff @(posedge clk) begin
        // The table may start inside a page and then touches two pages.
        if (cmd_fire) begin
            table_first <= CMP_W'(model_addr[MEM_AW-1:12]);
            table_split <= model_addr[11:0] != 0;
        end
        if (reload) table_last <= table_first + CMP_W'(1) + CMP_W'(table_split);

        if (!rst_n || reload) begin
            index <= '0;
            seen <= '0;
            global_seen <= '0;
            invalid <= 1'b0;
            previous_end <= '0;
            header_bad <= 1'b0;
            last_word <= 1'b0;
            entry_done <= 1'b0;
            entry_checked <= 1'b0;
            desc_ok <= 1'b0;
            desc_bad <= 1'b0;
        end else begin
            header_bad <= desc_valid && header_word && desc_data != header_expected;
            last_word <= desc_valid && index == 10'(PAGE_WORDS - 1);
            entry_done <= desc_valid && !header_word && index[1:0] == 3;
            entry_checked <= entry_done;
            if (header_bad || (entry_checked && entry_bad)) invalid <= 1'b1;
            // Exactly ENTRIES records with distinct legal types cover every item.
            desc_ok <= last_word && !invalid && !header_bad;
            desc_bad <= last_word && (invalid || header_bad);
            if (desc_valid) index <= index + 1'b1;
            if (entry_ok) begin
                previous_end <= entry_end;
                if (entry_global) global_seen[entry_u[1:0]] <= 1'b1;
                else seen[entry_u[3+:LAYER_W]][entry_u[2:0]] <= 1'b1;
            end
        end

        if (desc_valid) begin
            case (index)
                4: model.layers <= $bits(model.layers)'(desc_data);
                5: model.hidden <= $bits(model.hidden)'(desc_data);
                6: model.ffn <= $bits(model.ffn)'(desc_data);
                7: model.heads <= $bits(model.heads)'(desc_data);
                8: model.kv_heads <= $bits(model.kv_heads)'(desc_data);
                9: model.dim <= $bits(model.dim)'(desc_data);
                10: model.vocab <= $bits(model.vocab)'(desc_data);
                default: ;
            endcase
            if (!header_word)
                case (index[1:0])
                    0: begin
                        kind <= desc_data[3:0];
                        layer <= desc_data[8+:LAYER_W];
                        format_bad <= desc_data[31:16] != 0 || desc_data[7:0] > 11 ||
                            (desc_data[3] ? desc_data[15:8] != 8'hff : desc_data[15:8] >= 8'(MAX_LAYERS));
                    end
                    1: begin
                        page[19:0] <= desc_data[31:12];
                        align_bad <= desc_data[11:0] != 0;
                    end
                    2: begin
                        page[51:20] <= desc_data;
                        range_bad <= (52'({desc_data,page[19:0]}) >> PAGE_W) != 0;
                    end
                    3: begin
                        size_bad <= desc_data != 32'({size_pages,12'b0});
                        entry_end <= first + CMP_W'(size_pages);
                    end
                endcase
        end
        if (entry_done) begin
            entry_u <= {layer,kind[2:0]};
            entry_global <= kind[3];
            entry_bad <= format_bad || align_bad || range_bad || size_bad || entry_end > LIMIT
                || first < previous_end || (entry_end > table_first && first < table_last)
                || (kind[3] ? global_seen[kind[1:0]] : seen[layer][kind[2:0]]);
        end
        if (entry_ok && entry_global) global_page[entry_u[1:0]] <= page[PAGE_W-1:0];
    end
endmodule
