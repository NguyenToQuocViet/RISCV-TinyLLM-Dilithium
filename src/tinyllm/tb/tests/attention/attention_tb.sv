module attention_tb (
    input logic clk, rst_n, clear,
    input logic [9:0] previous,
    input logic lut_wr_valid,
    input logic [8:0] lut_wr_index,
    input logic [31:0] lut_wr_data,
    input logic reserve, qk_valid,
    input logic [8:0] token,
    input logic [2:0] block_index,
    input logic [5:0] col,
    input logic [8:0][7:0] scores,
    output logic score_ready, qk_done,
    input logic exp_ready, pv_free,
    output logic exp_valid, pv_ok, score_rd, score_free, den_valid, row_valid,
    output logic [8:0][7:0] exp_data, row_max,
    output logic [8:0][16:0] den, recip,
    output logic [8:0][4:0] power,
    output logic [8:0] pv_token,
    output logic [5:0] reserved, queued,
    input logic div_valid,
    input logic [16:0] div_sum,
    output logic div_ready,
    output logic div_out,
    output logic [16:0] div_recip,
    output logic [4:0] div_power
);
    import tinyllm_pkg::*;
    pp_item_t sat;
    pv_norm_t pv_norm;
    always_comb begin
        sat.tag = '{5'd5,OP_QK,1'b0,token,8'(block_index)};
        sat.col = col;
        sat.mask = '1;
        for (int h = 0; h < 9; ++h) sat.data[h] = 16'($signed(scores[h]));
    end
    tinyllm_attention #(.QK_LAT(3)) dut (
        .clk, .rst_n, .clear, .previous, .lut_wr_valid, .lut_wr_index, .lut_wr_data,
        .qk_reserve(reserve), .score_ready, .qk_valid, .sat, .qk_done,
        .exp_valid, .exp_ready, .exp_data, .pv_norm, .pv_free
    );
    tinyllm_pv_divide divider (
        .clk, .rst_n, .clear, .in_valid(div_valid), .ready(div_ready), .sum(div_sum),
        .out_valid(div_out), .recip(div_recip), .power(div_power)
    );
    assign pv_ok = pv_norm.ok;
    assign pv_token = pv_norm.token;
    assign power = pv_norm.power;
    assign recip = pv_norm.recip;
    assign score_rd = dut.score_rd;
    assign score_free = dut.score_free;
    assign den_valid = dut.den_valid;
    assign den = dut.next_sum;
    assign row_valid = dut.row_valid;
    assign row_max = dut.row.maximum;
    assign reserved = dut.exp_fifo.in_flight;
    assign queued = dut.exp_fifo.queued;
endmodule
