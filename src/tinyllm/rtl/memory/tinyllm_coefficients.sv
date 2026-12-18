module tinyllm_coefficients #(
    parameter int COEF_RD_LAT = 1, SILU_LAT = 1
) (
    input logic clk, rst_n, kill,
    input logic param_valid, param_half,
    input logic [1:0] param_kind,
    input logic [15:0] param_index,
    input logic [31:0] param_data,
    input logic [1:0] half_ok,
    input logic [1:0][4:0] half_layer,
    input logic [4:0] coef_rd_layer,
    input logic [8:0] coef_rd_en,
    input logic [8:0][10:0] coef_rd_addr,
    output logic [8:0] coef_q_en,
    output logic [8:0][31:0] coef_q_data,
    input logic lm_rd_valid,
    input logic [9:0] lm_rd_addr,
    output logic lm_q_valid,
    output logic [2:0][31:0] lm_q_data,
    input logic [4:0] silu_rd_layer,
    input logic silu_rd_half,
    input logic [1:0] silu_rd_en,
    input logic [1:0][11:0] silu_rd_addr,
    output logic [1:0] silu_q_en,
    output logic [1:0][11:0] silu_q_data
);
    logic [7:0] layer_chunk;
    logic [3:0] layer_bank, layer_group;
    logic [9:0] layer_addr, lm_addr;
    logic [1:0] lm_bank;
    logic [8:0] lm_chunk;
    logic [2:0] lm_valid;
    logic [1:0][1:0] silu_valid;
    logic [1:0][1:0][11:0] silu_data;
    assign layer_chunk = param_index[13:6];
    assign layer_bank = 4'(layer_chunk % 8'd9);
    assign layer_group = 4'(layer_chunk / 8'd9);
    assign layer_addr = {layer_group,param_index[5:0]};
    // 3072 = 16 * 3 * 64, so bank selection can use the absolute chunk.
    assign lm_chunk = 9'(param_index[15:6] % 10'd48);
    assign lm_bank = 2'(lm_chunk % 9'd3);
    assign lm_addr = {4'(lm_chunk / 9'd3),param_index[5:0]};
    assign lm_q_valid = lm_valid[0];

    for (genvar b = 0; b < 9; ++b) begin : g_layer
        logic [1:0] valid;
        logic [1:0][31:0] data;
        for (genvar h = 0; h < 2; ++h) begin : g_half
            tinyllm_bram_sdp #(.WIDTH(32), .DEPTH(1024), .LAT(COEF_RD_LAT)) ram (
                .clk, .rst_n, .kill,
                .wr_valid(param_valid && param_kind == 1 && layer_bank == 4'(b) && param_half == 1'(h)),
                .wr_addr(layer_addr), .wr_data(param_data),
                .rd_valid(coef_rd_en[b] && coef_rd_addr[b][10] == 1'(h)
                                        && half_ok[h] && half_layer[h] == coef_rd_layer),
                .rd_addr(coef_rd_addr[b][9:0]), .out_valid(valid[h]), .out_data(data[h])
            );
        end
        assign coef_q_en[b] = |valid;
        assign coef_q_data[b] = valid[1] ? data[1] : data[0];
    end
    for (genvar b = 0; b < 3; ++b) begin : g_lm
        tinyllm_bram_sdp #(.WIDTH(32), .DEPTH(1024), .LAT(COEF_RD_LAT)) ram (
            .clk, .rst_n, .kill, .wr_valid(param_valid && param_kind == 3 && lm_bank == 2'(b)),
            .wr_addr(lm_addr), .wr_data(param_data),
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
        assign wr = param_valid && param_kind == 2 && param_half == 1'(h);
        assign en = wr ? 2'b11 : silu_rd_en &
            {2{silu_rd_half == 1'(h) && half_ok[h] && half_layer[h] == silu_rd_layer}};
        assign addr = wr ? {param_index[10:0],1'b1,param_index[10:0],1'b0} : silu_rd_addr;
        assign input_codes = {param_data[27:16],param_data[11:0]};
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
