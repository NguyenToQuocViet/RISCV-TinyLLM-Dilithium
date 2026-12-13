//------------------------------------------------------------------------------
// Module      : tb_mldsa_ci_wrapper
// Description : Tests CI status, configuration and SHAKE wrapper flow.
// Author      : Nguyen Van Hung
// Date        : 2026-12-13
//------------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_mldsa_ci_wrapper;
    import mldsa_ci_pkg::*;
    import mldsa_params_pkg::*;

    logic clk = 1'b0;
    logic rst = 1'b1;
    logic dil_req_valid;
    logic [2:0] dil_req_funct3;
    logic [6:0] dil_req_funct7;
    logic [31:0] dil_req_rs1, dil_req_rs2;
    logic dil_rsp_ready;
    logic [31:0] dil_rsp_result;
    logic dil_busy;
    logic mmio_req_valid, mmio_req_ready, mmio_req_write;
    logic [1:0] mmio_req_window;
    logic [17:0] mmio_req_offset;
    logic [31:0] mmio_req_wdata;
    logic [3:0] mmio_req_wstrb;
    logic mmio_rsp_valid, mmio_rsp_ready;
    logic [31:0] mmio_rsp_rdata;
    logic [2:0] sec_lvl;

    always #5 clk = ~clk;

    mldsa_ci_wrapper #(
        .POLY_SLOTS_PER_BANK(2),
        .SHAKE_BUF_BYTES(256),
        .ZETAS_INIT_FILE("")
    ) dut (.*);

    task automatic issue_ci(
        input logic [6:0] funct7,
        input logic [2:0] funct3,
        input logic [31:0] rs1,
        input logic [31:0] rs2,
        input logic [31:0] expected_status
    );
        begin
            while (dil_busy) @(posedge clk);
            @(negedge clk);
            dil_req_funct7 = funct7;
            dil_req_funct3 = funct3;
            dil_req_rs1 = rs1;
            dil_req_rs2 = rs2;
            dil_req_valid = 1'b1;
            while (!dil_rsp_ready) @(posedge clk);
            if (dil_rsp_result !== expected_status)
                $fatal(1, "unexpected CI status: got %0d expected %0d",
                       dil_rsp_result, expected_status);
            @(negedge clk);
            dil_req_valid = 1'b0;
        end
    endtask

    task automatic mmio_write_word(
        input logic [1:0] window,
        input logic [17:0] offset,
        input logic [31:0] data
    );
        begin
            while (!mmio_req_ready) @(posedge clk);
            @(negedge clk);
            mmio_req_window = window;
            mmio_req_offset = offset;
            mmio_req_wdata = data;
            mmio_req_wstrb = 4'hf;
            mmio_req_write = 1'b1;
            mmio_req_valid = 1'b1;
            @(negedge clk);
            mmio_req_valid = 1'b0;
            mmio_req_write = 1'b0;
            while (!mmio_rsp_valid) @(posedge clk);
            @(posedge clk);
        end
    endtask

    task automatic mmio_read_word(
        input logic [1:0] window,
        input logic [17:0] offset,
        input logic [31:0] expected_data
    );
        begin
            while (!mmio_req_ready) @(posedge clk);
            @(negedge clk);
            mmio_req_window = window;
            mmio_req_offset = offset;
            mmio_req_wdata = '0;
            mmio_req_wstrb = '0;
            mmio_req_write = 1'b0;
            mmio_req_valid = 1'b1;
            @(negedge clk);
            mmio_req_valid = 1'b0;
            while (!mmio_rsp_valid) @(posedge clk);
            if (mmio_rsp_rdata !== expected_data)
                $fatal(1, "unexpected MMIO data: got %08x expected %08x",
                       mmio_rsp_rdata, expected_data);
            @(posedge clk);
        end
    endtask

    initial begin
        dil_req_valid = 1'b0;
        dil_req_funct3 = '0;
        dil_req_funct7 = '0;
        dil_req_rs1 = '0;
        dil_req_rs2 = '0;
        mmio_req_valid = 1'b0;
        mmio_req_write = 1'b0;
        mmio_req_window = '0;
        mmio_req_offset = '0;
        mmio_req_wdata = '0;
        mmio_req_wstrb = '0;
        mmio_rsp_ready = 1'b1;

        repeat (2) @(posedge clk);
        rst = 1'b0;

        if (sec_lvl != ML_DSA_44)
            $fatal(1, "SETCFG reset value is not ML-DSA-44");
        issue_ci(CI_GROUP_CFG, CI_CFG_SETCFG, 32'd3, '0, CI_STATUS_OK);
        if (sec_lvl != ML_DSA_65)
            $fatal(1, "SETCFG did not update sec_lvl");
        issue_ci(CI_GROUP_CFG, CI_CFG_SETCFG, 32'd4, '0, CI_STATUS_ERR_OP);
        if (sec_lvl != ML_DSA_65)
            $fatal(1, "invalid SETCFG modified sec_lvl");

        issue_ci(CI_GROUP_POLY, CI_POLY_NTT, 32'h0000_0000, 32'h0000_0001,
                 CI_STATUS_ERR_ALIAS);
        issue_ci(CI_GROUP_POLY, CI_POLY_ADD, 32'h0000_0100, 32'h0000_0080,
                 CI_STATUS_ERR_BANK);

        mmio_write_word(CI_MMIO_SHAKE, 18'h00000, 32'h0000_0000);
        mmio_write_word(CI_MMIO_SHAKE, 18'h00004, 32'h0000_0010);
        issue_ci(CI_GROUP_SHAKE, CI_SHAKE_INIT_ABSORB_128, 32'h0000_0000, '0,
                 CI_STATUS_OK);
        issue_ci(CI_GROUP_SHAKE, CI_SHAKE_FINALIZE, 32'h0000_0000, '0,
                 CI_STATUS_OK);
        issue_ci(CI_GROUP_SHAKE, CI_SHAKE_SQUEEZE, 32'h0000_0000, '0,
                 CI_STATUS_OK);

        mmio_read_word(CI_MMIO_SHAKE, 18'h01010, 32'ha42b_9c7f);
        mmio_read_word(CI_MMIO_SHAKE, 18'h01014, 32'h7d82_8fe8);
        issue_ci(CI_GROUP_SHAKE, CI_SHAKE_SQUEEZE, 32'h0000_0001, '0,
                 CI_STATUS_ERR_OP);

        $display("PASS: tb_mldsa_ci_wrapper");
        $finish;
    end
endmodule
