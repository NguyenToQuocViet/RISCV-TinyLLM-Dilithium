module rmsnorm_tb (
    input logic clk, rst_n, clear, ports_available, norm_valid, write_ready,
    input tinyllm_pkg::norm_desc_t norm,
    input logic param_valid, param_global,
    input logic [15:0] param_index,
    input logic [31:0] param_data,
    input logic sum_write, accumulation,
    input logic [8:0] sum_index,
    input logic [31:0] sum_value,
    output logic norm_ready, norm_done, read_issue, write_valid,
    output logic [8:0] write_mask,
    output logic [8:0][8:0] write_token,
    output logic [8:0][10:0] write_channel,
    output logic [8:0][15:0] write_data
);
    import tinyllm_pkg::*;
    compute_req_t req;
    compute_rsp_t mem;
    square_t contribution;
    logic [39:0] sum_data;
    logic sum_read;
    logic [8:0] read_token;
    logic [8:0][15:0] residual, act_data;
    logic act_valid;
    logic [8:0] coef_q_en;
    logic [8:0][31:0] coef_q_data;
    logic r192_valid, gamma_valid;
    logic [1:0][13:0] nodes;
    logic [31:0] gamma, final_scale;
    logic [23:0] epsilon;

    always_comb begin
        contribution = '0;
        contribution.valid = sum_write;
        contribution.replace = !accumulation;
        contribution.mask[0] = 1;
        contribution.token[0] = sum_index;
        contribution.data[0] = sum_value;
    end
    // Use the banked sum table. Larger seed values are accumulated from
    // multiple contributions, just as consecutive residual writes would do.

    tinyllm_square_sum #(.SUM_LAT(3)) totals (
        .clk, .rst_n, .clear, .square(contribution), .sum_done(),
        .read_valid(sum_read), .read_token, .read_sum(sum_data)
    );
    always_comb begin
        for (int m=0; m<9; ++m) begin
            int t;
            t = int'(req.act_a_first)+m;
            case (t)
                0: residual[m] = 0;
                1: residual[m] = 16'h8000;
                9: residual[m] = 16'h7fff;
                default: residual[m] = 16'(327*int'(req.act_a_k) + 17321*t - 32768);
            endcase
        end
    end
    tinyllm_pipe #(.WIDTH(144), .LAT(2)) read_activation (
        .clk, .rst_n, .kill(clear), .in_valid(req.act_a_valid), .in_data(residual),
        .out_valid(act_valid), .out_data(act_data)
    );
    tinyllm_coefficients #(.COEF_RD_LAT(3)) coefficients (
        .clk, .rst_n, .kill(clear), .param_valid(param_valid && !param_global), .param_half(1'b1),
        .param_kind(2'd1), .param_index, .param_data, .half_ok(2'b10), .half_layer({5'd29,5'd0}),
        .coef_rd_layer(req.coef_rd_layer), .coef_rd_en(req.coef_rd_en), .coef_rd_addr(req.coef_rd_addr),
        .coef_q_en, .coef_q_data, .lm_rd_valid(1'b0), .lm_rd_addr('0), .lm_q_valid(), .lm_q_data(),
        .silu_rd_layer('0), .silu_rd_half(1'b0), .silu_rd_en('0), .silu_rd_addr('0),
        .silu_q_en(), .silu_q_data()
    );
    tinyllm_global_tables tables (
        .clk, .rst_n, .kill(clear), .model_ok(1'b1), .param_valid(param_valid && param_global),
        .param_index, .param_data, .omega_rd_valid(1'b0), .omega_rd_addr('0), .omega_q_valid(), .omega_q_data(),
        .tau_rd_en('0), .tau_rd_addr('0), .tau_q_en(), .tau_q_data(), .correction_rd_valid(1'b0),
        .correction_rd_addr('0), .correction_q_valid(), .correction_q_data(),
        .r192_rd_valid(req.r192_rd_valid), .r192_rd_addr(req.r192_rd_addr),
        .r192_q_valid(r192_valid), .r192_q_data(nodes), .gamma_rd_valid(req.gamma_rd_valid),
        .gamma_rd_addr(req.gamma_rd_addr), .gamma_q_valid(gamma_valid), .gamma_q_data(gamma),
        .final_scale, .epsilon
    );
    always_comb begin
        mem = '0;
        mem.model_ok = 1;
        mem.half_ok = 2'b10;
        mem.half_layer = {5'd29,5'd0};
        mem.act_a_ready = 1;
        mem.act_q_valid = act_valid;
        mem.act_q_data = act_data;
        mem.write_ready = write_ready;
        mem.coef_q_data = coef_q_data;
        mem.coef_q_en = coef_q_en;
        mem.r192_q_valid = r192_valid;
        mem.r192_q_data = nodes;
        mem.gamma_q_valid = gamma_valid;
        mem.gamma_q_data = gamma;
        mem.final_scale = final_scale;
        mem.epsilon = epsilon;
    end
    tinyllm_rmsnorm #(.A_LAT(2), .COEF_RD_LAT(3)) dut (
        .clk, .rst_n, .clear, .ports_available, .norm_valid, .norm_ready, .norm_done, .busy(),
        .norm, .mem, .req, .sum_read, .sum_token(read_token), .sum_data
    );
    assign read_issue = req.act_a_valid;
    assign write_valid = req.write_valid;
    assign write_mask = req.write_mask;
    assign write_token = req.write_t;
    assign write_channel = req.write_k;
    assign write_data = req.write_data;
endmodule
