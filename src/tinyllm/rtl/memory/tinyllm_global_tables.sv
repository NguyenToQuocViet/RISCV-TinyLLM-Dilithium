// Tables shared by all layers. The word offsets follow the global item of the DDR image.
module tinyllm_global_tables #(
    localparam int INDEX_W = tinyllm_pkg::DMA_OFFSET_W - 2, HIDDEN_W = tinyllm_pkg::HIDDEN_W
) (
    input logic clk, rst_n, kill, model_ok,
    input logic param_valid,
    input logic [INDEX_W-1:0] param_index,
    input logic [31:0] param_data,
    input logic omega_rd_valid,
    input logic [4:0] omega_rd_addr,
    output logic omega_q_valid,
    output logic [25:0] omega_q_data,
    input logic [1:0] tau_rd_en,
    input logic [1:0][tinyllm_pkg::TAU_ADDR_W-1:0] tau_rd_addr,
    output logic [1:0] tau_q_en,
    output logic [1:0][16:0] tau_q_data,
    input logic correction_rd_valid,
    input logic [tinyllm_pkg::CORRECTION_ADDR_W-1:0] correction_rd_addr,
    output logic correction_q_valid,
    output logic [1:0] correction_q_data,
    input logic r192_rd_valid,
    input logic [7:0] r192_rd_addr,
    output logic r192_q_valid,
    output logic [1:0][13:0] r192_q_data,
    input logic gamma_rd_valid,
    input logic [HIDDEN_W-1:0] gamma_rd_addr,
    output logic gamma_q_valid,
    output logic [31:0] gamma_q_data,
    output logic [31:0] final_scale,
    output logic [23:0] epsilon
);
    import tinyllm_pkg::*;
    typedef logic [INDEX_W-1:0] index_t;
    localparam index_t TAU = 64, CORRECTION = 384, R192 = 1408;
    localparam index_t GAMMA = index_t'(GLOBAL_GAMMA), SCALARS = index_t'(GLOBAL_SCALARS);
    (* ram_style = "distributed" *) logic [25:0] omega[32];
    (* ram_style = "distributed" *) logic [13:0] even_node[97], odd_node[96];
    logic [13:0] even_q, odd_q;
    logic odd_first;
    logic omega_pending, r192_pending;
    logic tau_wr;
    logic [TAU_ADDR_W-1:0] tau_index;
    logic [1:0][16:0] tau_data;
    logic [9:0] correction_index;

    assign tau_wr = param_valid && param_index >= TAU && param_index < TAU + 257;
    assign tau_index = TAU_ADDR_W'(param_index - TAU);
    tinyllm_bram_tdp #(.WIDTH(17), .DEPTH(512)) tau (
        .clk, .rst_n, .kill, .req_valid(tau_wr ? 2'b01 : tau_rd_en & {2{model_ok}}),
        .wr({1'b0,tau_wr}), .addr(tau_wr ? {9'b0,tau_index} : tau_rd_addr),
        .wr_data({17'b0,param_data[16:0]}), .out_valid(tau_q_en), .out_data(tau_data)
    );
    assign tau_q_data = tau_data;
    assign correction_index = 10'(param_index - CORRECTION);
    tinyllm_bram_rope_bits correction (
        .clk, .rst_n, .kill, .wr_valid(param_valid && param_index >= CORRECTION && param_index < R192),
        .wr_addr(correction_index), .wr_data(param_data), .rd_valid(correction_rd_valid && model_ok),
        .rd_addr(14'(correction_rd_addr)), .out_valid(correction_q_valid), .out_data(correction_q_data)
    );
    tinyllm_bram_sdp #(.WIDTH(32), .DEPTH(2**HIDDEN_W)) gamma (
        .clk, .rst_n, .kill, .wr_valid(param_valid && param_index >= GAMMA && param_index < GAMMA + index_t'(MAX_HIDDEN)),
        .wr_addr(HIDDEN_W'(param_index - GAMMA)), .wr_data(param_data),
        .rd_valid(gamma_rd_valid && model_ok), .rd_addr(gamma_rd_addr),
        .out_valid(gamma_q_valid), .out_data(gamma_q_data)
    );

    assign omega_q_valid = omega_pending && rst_n && !kill;
    assign r192_q_valid = r192_pending && rst_n && !kill;
    assign r192_q_data = odd_first ? {even_q,odd_q} : {odd_q,even_q};
    always_ff @(posedge clk) begin
        logic [7:0] node_idx;
        node_idx = 8'(param_index - R192);
        omega_pending <= rst_n && !kill && model_ok && omega_rd_valid;
        r192_pending <= rst_n && !kill && model_ok && r192_rd_valid;
        if (rst_n && !kill) begin
            if (param_valid && param_index < 32) omega[param_index[4:0]] <= param_data[25:0];
            if (param_valid && param_index >= R192 && param_index < R192 + 193) begin
                if (node_idx[0]) odd_node[node_idx[7:1]] <= param_data[13:0];
                else even_node[node_idx[7:1]] <= param_data[13:0];
            end
            if (param_valid && param_index == SCALARS) final_scale <= param_data;
            if (param_valid && param_index == SCALARS + 1'b1) epsilon <= param_data[23:0];
            if (model_ok && omega_rd_valid) omega_q_data <= omega[omega_rd_addr];
            if (model_ok && r192_rd_valid) begin
                odd_first <= r192_rd_addr[0];
                even_q <= even_node[r192_rd_addr[7:1] + 7'(r192_rd_addr[0])];
                odd_q <= odd_node[r192_rd_addr[7:1]];
            end
        end
    end
endmodule
