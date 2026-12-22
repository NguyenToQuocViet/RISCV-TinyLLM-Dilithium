// Requantization coefficients and SiLU codes of two layers, and the LM head coefficients.
module tinyllm_coefficients #(
    parameter int COEF_RD_LAT = tinyllm_pkg::COEF_RD_LAT, SILU_LAT = 1,
    localparam int BANKS = tinyllm_pkg::ARR_ROWS, GROUPS = tinyllm_pkg::ARR_GROUPS,
    localparam int COLS = tinyllm_pkg::ARR_COLS, CW = tinyllm_pkg::COL_W,
    localparam int LAYER_CHUNKS = tinyllm_pkg::COEF_WORDS / COLS,
    localparam int AW = CW + $clog2((LAYER_CHUNKS + BANKS - 1) / BANKS),
    // Prefetched LM coefficients. The size divides by the group count and by a page.
    localparam int LM_CHUNKS = 16 * GROUPS, LM_AW = CW + 4,
    localparam int LAYER_W = tinyllm_pkg::LAYER_W, INDEX_W = tinyllm_pkg::DMA_OFFSET_W - 2
) (
    input logic clk, rst_n, kill,
    input logic param_valid, param_half,
    input logic [1:0] param_kind,
    input logic [INDEX_W-1:0] param_index,
    input logic [31:0] param_data,
    input logic [1:0] half_ok,
    input logic [1:0][LAYER_W-1:0] half_layer,
    input logic [LAYER_W-1:0] coef_rd_layer,
    input logic [BANKS-1:0] coef_rd_en,
    input logic [BANKS-1:0][AW:0] coef_rd_addr,
    output logic [BANKS-1:0] coef_q_en,
    output logic [BANKS-1:0][31:0] coef_q_data,
    input logic lm_rd_valid,
    input logic [LM_AW-1:0] lm_rd_addr,
    output logic lm_q_valid,
    output logic [GROUPS-1:0][31:0] lm_q_data,
    input logic [LAYER_W-1:0] silu_rd_layer,
    input logic silu_rd_half,
    input logic [1:0] silu_rd_en,
    input logic [1:0][11:0] silu_rd_addr,
    output logic [1:0] silu_q_en,
    output logic [1:0][11:0] silu_q_data
);
    localparam int CHUNK_W = INDEX_W - CW;
    logic [CHUNK_W-1:0] chunk, lm_chunk, layer_bank, lm_bank;
    logic [1:0][BANKS-1:0] layer_wr;
    logic [GROUPS-1:0] lm_wr, lm_valid;
    logic [1:0] silu_wr, half_hit;
    logic [AW-1:0] layer_addr;
    logic [LM_AW-1:0] lm_addr;
    logic [10:0] silu_addr;
    logic [31:0] wr_data;
    logic [1:0][1:0] silu_valid;
    logic [1:0][1:0][11:0] silu_data;
    // Bank selection divides by the bank count, so it has its own stage before the RAMs.
    assign chunk = param_index[INDEX_W-1:CW];
    assign lm_chunk = chunk % CHUNK_W'(LM_CHUNKS);
    assign layer_bank = chunk % CHUNK_W'(BANKS);
    assign lm_bank = lm_chunk % CHUNK_W'(GROUPS);
    always_ff @(posedge clk) begin
        for (int h = 0; h < 2; ++h) begin
            for (int b = 0; b < BANKS; ++b)
                layer_wr[h][b] <= rst_n && !kill && param_valid && param_kind == 1 &&
                                  param_half == 1'(h) && layer_bank == CHUNK_W'(b);
            silu_wr[h] <= rst_n && !kill && param_valid && param_kind == 2 && param_half == 1'(h);
        end
        for (int g = 0; g < GROUPS; ++g)
            lm_wr[g] <= rst_n && !kill && param_valid && param_kind == 3 && lm_bank == CHUNK_W'(g);
        if (param_valid) begin
            layer_addr <= {(AW-CW)'(chunk / CHUNK_W'(BANKS)),param_index[CW-1:0]};
            lm_addr <= {(LM_AW-CW)'(lm_chunk / CHUNK_W'(GROUPS)),param_index[CW-1:0]};
            silu_addr <= param_index[10:0];
            wr_data <= param_data;
        end
    end
    for (genvar h = 0; h < 2; ++h) begin : g_hit
        assign half_hit[h] = half_ok[h] && half_layer[h] == coef_rd_layer;
    end
    assign lm_q_valid = lm_valid[0];

    for (genvar b = 0; b < BANKS; ++b) begin : g_layer
        logic [1:0] valid;
        logic [1:0][31:0] data;
        for (genvar h = 0; h < 2; ++h) begin : g_half
            tinyllm_bram_sdp #(.WIDTH(32), .DEPTH(2**AW), .LAT(COEF_RD_LAT)) ram (
                .clk, .rst_n, .kill,
                .wr_valid(layer_wr[h][b]), .wr_addr(layer_addr), .wr_data,
                .rd_valid(coef_rd_en[b] && coef_rd_addr[b][AW] == 1'(h) && half_hit[h]),
                .rd_addr(coef_rd_addr[b][AW-1:0]), .out_valid(valid[h]), .out_data(data[h])
            );
        end
        assign coef_q_en[b] = |valid;
        assign coef_q_data[b] = valid[1] ? data[1] : data[0];
    end
    for (genvar b = 0; b < GROUPS; ++b) begin : g_lm
        tinyllm_bram_sdp #(.WIDTH(32), .DEPTH(2**LM_AW), .LAT(COEF_RD_LAT)) ram (
            .clk, .rst_n, .kill, .wr_valid(lm_wr[b]), .wr_addr(lm_addr), .wr_data,
            .rd_valid(lm_rd_valid), .rd_addr(lm_rd_addr), .out_valid(lm_valid[b]), .out_data(lm_q_data[b])
        );
    end
    for (genvar h = 0; h < 2; ++h) begin : g_silu
        logic wr;
        logic [1:0] en, valid, high_valid;
        logic [1:0][11:0] addr, input_codes;
        logic [1:0][8:0] low_data;
        logic [1:0][2:0] high_data;
        logic [1:0][11:0] rd_codes;
        assign wr = silu_wr[h];
        assign en = wr ? 2'b11 : silu_rd_en &
            {2{silu_rd_half == 1'(h) && half_ok[h] && half_layer[h] == silu_rd_layer}};
        assign addr = wr ? {silu_addr,1'b1,silu_addr,1'b0} : silu_rd_addr;
        assign input_codes = {wr_data[27:16],wr_data[11:0]};
        tinyllm_bram_tdp #(.WIDTH(9), .DEPTH(4096)) low_ram (
            .clk, .rst_n, .kill, .req_valid(en), .wr({2{wr}}), .addr,
            .wr_data({input_codes[1][8:0],input_codes[0][8:0]}), .out_valid(valid), .out_data(low_data)
        );
        tinyllm_bram_tdp #(.WIDTH(3), .DEPTH(4096)) high_ram (
            .clk, .rst_n, .kill, .req_valid(en), .wr({2{wr}}), .addr,
            .wr_data({input_codes[1][11:9],input_codes[0][11:9]}),
            .out_valid(high_valid), .out_data(high_data)
        );
        for (genvar p = 0; p < 2; ++p) begin : g_port
            assign rd_codes[p] = {high_data[p],low_data[p]};
            tinyllm_pipe #(.WIDTH(12), .LAT(SILU_LAT-1)) pipe (
                .clk, .rst_n, .kill, .in_valid(valid[p]), .in_data(rd_codes[p]),
                .out_valid(silu_valid[h][p]), .out_data(silu_data[h][p])
            );
        end
    end
    for (genvar p = 0; p < 2; ++p) begin : g_silu_result
        assign silu_q_en[p] = silu_valid[0][p] || silu_valid[1][p];
        assign silu_q_data[p] = silu_valid[1][p] ? silu_data[1][p] : silu_data[0][p];
    end
endmodule
