module tinyllm_model_table #(
    parameter int MEM_AW = tinyllm_pkg::MEM_AW,
    localparam int PAGE_W = (MEM_AW < 64 ? MEM_AW : 64) - 12,
    localparam int END_W = (MEM_AW > 64 ? MEM_AW : 64) + 1
) (
    input logic clk, rst_n, reload,
    input logic [MEM_AW-1:0] model_addr,
    input logic desc_valid,
    input logic [31:0] desc_data,
    output logic desc_ok, desc_bad,
    output tinyllm_pkg::model_params_t model,
    output logic [3:0][MEM_AW-1:0] root_addr,
    input logic lookup_valid,
    input logic [7:0] lookup_u,
    output logic page_valid,
    output logic [MEM_AW-1:0] page_addr
);
    localparam logic [END_W-1:0] LIMIT = ({{(END_W-1){1'b0}}, 1'b1} << MEM_AW);

    logic [9:0] index;
    logic invalid;
    logic [243:0] seen;
    logic [15:0] entry_type;
    logic [63:0] entry_addr;
    logic [7:0] kind, layer;
    logic [7:0] entry_index;
    logic [31:0] size_expected, header_expected;
    logic [END_W-1:0] table_begin, table_end, entry_end, previous_end;
    logic entry_last, entry_ok, header_word, word_bad;
    logic [3:0][PAGE_W-1:0] global_page;
    logic [PAGE_W-1:0] layer_page;

    always_comb begin
        case (index)
            0: header_expected = 32'h4d4c4c54;
            1: header_expected = 1;
            2: header_expected = 4096;
            3: header_expected = 244;
            4: header_expected = 30;
            5: header_expected = 576;
            6: header_expected = 1536;
            7: header_expected = 9;
            8: header_expected = 3;
            9: header_expected = 64;
            10: header_expected = 49152;
            default: header_expected = 0;
        endcase
        kind = entry_type[7:0];
        layer = entry_type[15:8];
        entry_index = kind < 8 ? {layer[4:0],kind[2:0]} : 8'd240 + kind - 8'd8;
        case (kind)
            0, 3: size_expected = 331776;
            1, 2: size_expected = 110592;
            4, 5, 6: size_expected = 884736;
            7: size_expected = 45056;
            8: size_expected = 28311552;
            9: size_expected = 196608;
            10: size_expected = 31457280;
            11: size_expected = 12288;
            default: size_expected = 0;
        endcase
        entry_end = END_W'(entry_addr) + END_W'(desc_data);
        entry_ok = kind <= 11 && (kind < 8 ? layer < 30 : layer == 255)
            && !seen[entry_index] && entry_addr[11:0] == 0
            && desc_data == size_expected && entry_end <= LIMIT
            && END_W'(entry_addr) >= previous_end
            && (entry_end <= table_begin || END_W'(entry_addr) >= table_end);
        header_word = index < 16 || index >= 992;
        entry_last = !header_word && index[1:0] == 3;
        word_bad = header_word ? desc_data != header_expected
                 : index[1:0] == 0 ? desc_data[31:16] != 0
                 : entry_last && !entry_ok;
    end

    assign desc_ok = desc_valid && index == 1023 && !invalid && !word_bad && (&seen);
    assign desc_bad = desc_valid && index == 1023 && !desc_ok;
    assign page_addr = MEM_AW'({layer_page,12'b0});
    for (genvar i = 0; i < 4; ++i) begin : g_root
        assign root_addr[i] = MEM_AW'({global_page[i],12'b0});
    end

    tinyllm_bram_sdp #(.DEPTH(256), .WIDTH(PAGE_W)) addresses (
        .clk, .rst_n, .kill(1'b0),
        .wr_valid(desc_valid && entry_last && entry_ok && kind < 8),
        .wr_addr(entry_index), .wr_data(entry_addr[12+:PAGE_W]),
        .rd_valid(lookup_valid), .rd_addr(lookup_u), .out_valid(page_valid), .out_data(layer_page)
    );

    always_ff @(posedge clk) begin
        if (!rst_n || reload) begin
            index <= '0;
            seen <= '0;
            invalid <= 1'b0;
            previous_end <= '0;
            if (reload) begin
                table_begin <= END_W'(model_addr);
                table_end <= END_W'(model_addr) + 4096;
            end
        end else if (desc_valid) begin
            index <= index + 1'b1;
            invalid <= invalid || word_bad;
            case (index)
                4: model.layers <= desc_data[4:0];
                5: model.hidden <= desc_data[9:0];
                6: model.ffn <= desc_data[10:0];
                7: model.heads <= desc_data[3:0];
                8: model.kv_heads <= desc_data[1:0];
                9: model.dim <= desc_data[6:0];
                10: model.vocab <= desc_data[15:0];
                default: ;
            endcase
            if (!header_word) begin
                case (index[1:0])
                    0: entry_type <= desc_data[15:0];
                    1: entry_addr[31:0] <= desc_data;
                    2: entry_addr[63:32] <= desc_data;
                    3: if (entry_ok) begin
                        previous_end <= entry_end;
                        seen[entry_index] <= 1'b1;
                        if (kind >= 8) global_page[entry_index[1:0]] <= entry_addr[12+:PAGE_W];
                    end
                endcase
            end
        end
    end
endmodule
