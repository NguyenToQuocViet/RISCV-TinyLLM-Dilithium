module rope_tb (
    input logic clk, rst_n, clear,
    input logic param_valid,
    input logic [15:0] param_index,
    input logic [31:0] param_data,
    input logic sat_valid,
    input logic [8:0] token,
    input logic [5:0] column,
    input logic [8:0][7:0] codes,
    output logic result_valid, cs_valid, sine,
    output logic [15:0] cs,
    output logic rotation_valid,
    output logic [9:0] rotation,
    output logic [8:0][15:0] result_data,
    output logic [8:0] result_token,
    output logic [5:0] result_column
);
    import tinyllm_pkg::*;
    compute_req_t req;
    compute_rsp_t mem;
    pp_item_t sat, result;
    logic [24:0][31:0] scales;

    assign sat.tag = '{5'd0,OP_Q,1'b0,token,8'd0};
    assign sat.col = column;
    assign sat.mask = '1;
    for (genvar lane=0; lane<9; ++lane)
        assign sat.data[lane] = 16'($signed(codes[lane]));
    always_comb begin
        scales = '0;
        scales[9] = {7'd15,9'd0,16'd32768};
    end

    logic omega_q_valid, correction_q_valid;
    logic [25:0] omega_value;
    logic [1:0] tau_q_en, correction_value;
    logic [1:0][16:0] tau_value;
    tinyllm_global_tables tables (
        .clk, .rst_n, .kill(clear), .model_ok(1'b1), .param_valid, .param_index, .param_data,
        .omega_rd_valid(req.omega_rd_valid), .omega_rd_addr(req.omega_rd_addr),
        .omega_q_valid, .omega_q_data(omega_value),
        .tau_rd_en(req.tau_rd_en), .tau_rd_addr(req.tau_rd_addr), .tau_q_en, .tau_q_data(tau_value),
        .correction_rd_valid(req.correction_rd_valid), .correction_rd_addr(req.correction_rd_addr),
        .correction_q_valid, .correction_q_data(correction_value),
        .r192_rd_valid(1'b0), .r192_rd_addr('0), .r192_q_valid(), .r192_q_data(),
        .gamma_rd_valid(1'b0), .gamma_rd_addr('0), .gamma_q_valid(), .gamma_q_data(),
        .final_scale(), .epsilon()
    );
    always_comb begin
        mem = '0;
        mem.omega_q_valid = omega_q_valid;
        mem.omega_q_data = omega_value;
        mem.tau_q_en = tau_q_en;
        mem.tau_q_data = tau_value;
        mem.correction_q_valid = correction_q_valid;
        mem.correction_q_data = correction_value;
    end

    tinyllm_rope dut (.clk, .rst_n, .clear, .sat_valid, .sat, .scale_data(scales), .mem, .req,
                      .result_valid, .result);
    assign result_data = result.data;
    assign result_token = result.tag.token;
    assign result_column = result.col;
    assign cs_valid = dut.cs_valid;
    assign sine = dut.current_cs.sine;
    assign cs = dut.cs;
    assign rotation_valid = dut.product_valid;
    assign rotation = dut.rounded;
endmodule
