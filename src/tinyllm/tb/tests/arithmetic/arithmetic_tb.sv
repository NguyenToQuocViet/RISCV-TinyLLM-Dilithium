// The arithmetic of the block paths that rounds or saturates a code: the requant lanes
// with PV normalization, the residual add, the FFN gate and product, and the embedding.
module arithmetic_tb import tinyllm_pkg::*; (
    input logic clk, rst_n, clear,
    output logic [7:0] b_lat, lane_lat,
    // lanes
    input logic l_valid, input logic [3:0] l_op,
    input logic [31:0] l_acc[9], input logic [15:0] l_mul[9], input logic [3:0] l_shift[9],
    input logic [16:0] l_recip[9], input logic [4:0] l_power[9],
    output logic l_sat_valid, output logic [15:0] l_sat[9],
    // branch items
    input logic s_valid, s_last, input logic [3:0] s_op, input logic s_split,
    input logic [8:0] s_token, input logic [7:0] s_index, input logic [5:0] s_col,
    input logic [15:0] s_data[9], input logic [15:0] s_old[9],
    input logic sc_valid, input logic [8:0] sc_index, input logic [31:0] sc_data,
    input logic p_valid, input logic [18:0] p_data[3],
    output logic r_valid, f_valid, output logic [15:0] r_data[9], f_data[9],
    output logic sum_done, input logic rd_valid, input logic [7:0] rd_row, input logic [1:0] rd_bank,
    output logic [39:0] rd_sum,
    output logic [1:0] silu_en, output logic [11:0] silu_addr[2], input logic [11:0] silu_q[2],
    // embedding
    input logic e_start, input logic [9:0] e_count, input logic e_write_ready,
    output logic e_rd, output logic [9:0] e_rd_index, output logic e_rd_slot,
    input logic e_q_valid, input logic [7:0] e_q, input logic [31:0] e_scale,
    output logic e_wr, output logic [15:0] e_wr_data, output logic [8:0] e_wr_t, output logic [10:0] e_wr_k,
    output logic e_done, e_total_valid, output logic [31:0] e_total
);
    logic [8:0][29:0] acc; logic [8:0][15:0] mul, sat_o; logic [8:0][3:0] sh; logic [8:0][16:0] rec; logic [8:0][4:0] pw;
    assign b_lat=8'(B_LAT); assign lane_lat=8'(PP_LANE_LAT);
    pp_item_t sat; compute_rsp_t mem, emem; compute_req_t rq, fq, eq; square_t square; total_t total;
    logic [8:0][15:0] rres, fres, old_in, old_q;
    logic bv;
    for (genvar m=0;m<9;++m) begin : g
        assign acc[m]=l_acc[m][29:0]; assign mul[m]=l_mul[m]; assign sh[m]=l_shift[m];
        assign rec[m]=l_recip[m]; assign pw[m]=l_power[m]; assign l_sat[m]=sat_o[m];
        assign sat.data[m]=s_data[m]; assign old_in[m]=s_old[m];
        assign r_data[m]=rres[m]; assign f_data[m]=fres[m];
    end
    tinyllm_pp_lanes lanes(.clk,.rst_n,.clear,.valid(l_valid),.op(op_t'(l_op)),.acc,.mul,.shift(sh),.recip(rec),.power(pw),
        .sat_valid(l_sat_valid),.sat(sat_o));
    assign sat.tag='{5'd1,op_t'(s_op),s_split,s_token,s_index};
    assign sat.mask='1; assign sat.col=s_col;
    wire isr = s_op==OP_O||s_op==OP_DOWN;
    tinyllm_pipe #(.WIDTH(144),.LAT(B_LAT)) old(.clk,.rst_n,.kill(clear),.in_valid(rq.act_b_valid||fq.act_b_valid),.in_data(old_in),.out_valid(bv),.out_data(old_q));
    always_comb begin mem='0; mem.old_data=old_q; mem.old_valid=bv; mem.silu_q_data={silu_q[1],silu_q[0]}; end
    tinyllm_residual #(.B_LAT(B_LAT)) residual(.clk,.rst_n,.clear,.sat_valid(s_valid&&isr),.sat_last(s_last),.sat,
        .scale_wr_valid(sc_valid),.scale_wr_index(sc_index),.scale_wr_data(sc_data),.mem,.req(rq),.result_valid(r_valid),.result(rres),.square);
    tinyllm_ffn #(.B_LAT(B_LAT)) ffn(.clk,.rst_n,.clear,.sat_valid(s_valid&&!isr),.sat,.prod_valid(p_valid),
        .prod({p_data[2],p_data[1],p_data[0]}),.mem,.req(fq),.result_valid(f_valid),.result(fres));
    assign silu_en=fq.silu_rd_en; assign silu_addr[0]=fq.silu_rd_addr[0]; assign silu_addr[1]=fq.silu_rd_addr[1];
    tinyllm_square_sum totals(.clk,.rst_n,.clear,.square,.total,.sum_done,.read_valid(rd_valid),.read_row(rd_row),.read_bank(rd_bank),.read_sum(rd_sum));
    always_comb begin emem='0; emem.model_ok=1; emem.emb_valid=e_start; emem.start_count=e_count; emem.record_ready=2'b11;
        emem.record_q_valid=e_q_valid; emem.record_q_data=e_q; emem.record_q_scale=e_scale; emem.write_ready=e_write_ready; end
    tinyllm_embedding emb(.clk,.rst_n,.clear,.mem(emem),.req(eq),.total,.sum_done,.busy());
    assign e_rd=eq.record_rd_valid; assign e_rd_index=eq.record_rd_index; assign e_rd_slot=eq.record_rd_slot;
    assign e_wr=eq.write_valid; assign e_wr_data=eq.write_data[0]; assign e_wr_t=eq.write_t[0]; assign e_wr_k=eq.write_k[0];
    assign e_done=eq.emb_done; assign e_total_valid=total.valid; assign e_total=total.sum;
endmodule
