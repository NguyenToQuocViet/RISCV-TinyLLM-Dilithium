//------------------------------------------------------------------------------
// Module      : tb_mldsa_ci_wrapper
// Description : Tests CI status, configuration and SHAKE wrapper flow.
// Author      : Nguyen Van Hung
// Date        : 2026-12-17
//------------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_mldsa_ci_wrapper;
    import mldsa_ci_pkg::*;
    import mldsa_params_pkg::*;

    logic clk = 1'b0;
    logic rst = 1'b1;
    logic dil_req, dil_gnt;
    logic [6:0] dil_group;
    logic [2:0] dil_op;
    logic [31:0] dil_src, dil_dst;
    logic dil_rvalid;
    logic [31:0] dil_status;
    logic mmio_req_valid, mmio_req_ready, mmio_req_write;
    logic [1:0] mmio_req_window;
    logic [17:0] mmio_req_offset;
    logic [31:0] mmio_req_wdata;
    logic [3:0] mmio_req_wstrb;
    logic mmio_rsp_valid, mmio_rsp_ready;
    logic [31:0] mmio_rsp_rdata;
    logic [2:0] sec_lvl;
    localparam logic [1343:0] ABC128 = 1344'h5881092dd818bf5cf8a3ddb793fbcba74097d5c526a6d35f97b83351940f2cc844c50af32acd3f2cdd066568706f509bc1bdde58295dae3f891a9a0fca5783789a41f8611214ce612394df286a62d1a2252aa94db9c538956c717dc2bed4f232a0294c857c730aa16067ac1062f1201fb0d377cfb9cde4c63599b27f3462bba4a0ed296c801f9ff7f57302bb3076ee145f97a32ae68e76ab66c48d51675bd49acc29082f5647584e;
    localparam logic [1087:0] ABC256 = 1088'h483366601360a8771c6863080cc4114d8db44530f8f1e1ee4f94ea37e78b5739d5a15bef186a5386c75744c0527e1faa9f8726e462a12a4feb06bd8801e751e41385141204f329979fd3047a13c5657724ada64d2470157b3cdc288620944d78dbcddbd912993f0913f164fb2ce95131a2d09a3e6d51cbfc622720d7a75c6334e8a2d7ec71a7cc29;
    logic [31:0] expected_word;
    localparam logic [1343:0] LONG128 = 1344'h70ac9b97e891be583e08929ce4cce50d346b05f9597356d6af94d4643d2af3b67eb416f94f88a5339f507173ea86c5abff2e1d1087032ddc93e06467ef256c277bf49fc94dc03497c52864bb83f1bf4ee8569bfc78474e5f82e8c99a74d5ca2b1ec32bb54838959cd701350b3977e1e6f722884a6c701118df3e3174ad2289440852d03657dfa0b96ac86fb29d88212c19390c0502a62f71f92fc6ddf18c5baa3d66303991213d79;
    localparam logic [1087:0] LONG256 = 1088'he49647491c9d12d125a2f75826c96f6307d2fabebcbb9fb1616d76b09499380e8bcf60f72750879140e73fb7453a979b69d25efa8de613462f108ce7f2f1d7c5e444637301336604f42850beddef9434234ccc7d84196841069a7105379ca1e5c6f79db0e8a7ef1f1ac2f55a76c5c355ddcd4cbac02037a93e18b0091df839a02a53df3e5af7a281;

    always #5 clk = ~clk;

    initial begin
        #1000000;
        $fatal(1, "wrapper test timed out");
    end

    mldsa_ci_wrapper #(
        .POLY_SLOTS_PER_BANK(2),
        .SHAKE_BUF_BYTES(256),
        .ZETAS_INIT_FILE("")
    ) dut (.*);

    task automatic issue_ci(
        input logic [6:0] group,
        input logic [2:0] op,
        input logic [31:0] src,
        input logic [31:0] dst,
        input logic [31:0] expected_status
    );
        begin
            @(negedge clk);
            dil_group = group;
            dil_op = op;
            dil_src = src;
            dil_dst = dst;
            dil_req = 1'b1;
            do begin
                @(posedge clk);
            end while (!dil_gnt);
            @(negedge clk);
            dil_req = 1'b0;
            while (!dil_rvalid) @(posedge clk);
            if (dil_status !== expected_status)
                $fatal(1, "unexpected CI status: group %0d op %0d got %0d expected %0d",
                       group, op, dil_status, expected_status);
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
        dil_req = 1'b0;
        dil_group = '0;
        dil_op = '0;
        dil_src = '0;
        dil_dst = '0;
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
        issue_ci(CI_GROUP_ROUND, CI_ROUND_POWER2ROUND, 32'h0000_0000, 32'h0000_0000,
                 CI_STATUS_ERR_ALIAS);
        issue_ci(CI_GROUP_DECOMP, CI_DECOMP_DECOMPOSE, 32'h0000_0000, 32'h0000_0100,
                 CI_STATUS_ERR_ALIAS);
        mmio_write_word(CI_MMIO_SHAKE, 18'h00000, 32'h0000_0000);
        mmio_write_word(CI_MMIO_SHAKE, 18'h00004, 32'h0000_0010);
        issue_ci(CI_GROUP_SAMPLE, CI_SAMPLE_EXPANDA, 32'h0000_0000, 32'h0000_0000,
                 CI_STATUS_ERR_DESC);
        issue_ci(CI_GROUP_MKHINT, CI_MKHINT_MAKEHINT, 32'h0000_0000, '0,
                 CI_STATUS_ERR_ID);
        issue_ci(CI_GROUP_USEHINT, CI_USEHINT_USEHINT, 32'h0000_0000, 32'h0000_0000,
                 CI_STATUS_ERR_ID);
        issue_ci(CI_GROUP_CHECK, CI_CHECK_GAMMA2, 32'h0000_0000, '0,
                 CI_STATUS_ERR_ID);
        issue_ci(CI_GROUP_PACK, CI_PACK_T0, 32'h0000_0000, '0,
                 CI_STATUS_ERR_DESC);
        issue_ci(CI_GROUP_UNPACK, CI_PACK_T0, 32'h0000_0000, 32'h0000_0000,
                 CI_STATUS_ERR_DESC);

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

        // Descriptors require eight-byte alignment.
        mmio_write_word(CI_MMIO_SHAKE, 18'h00000, 32'h0003_0003);
        issue_ci(CI_GROUP_SHAKE, CI_SHAKE_INIT_ABSORB_128, '0, '0, CI_STATUS_ERR_DESC);
        mmio_write_word(CI_MMIO_SHAKE, 18'h01008, 32'h00636261);
        for (int mode = 0; mode < 2; mode++) begin
            mmio_write_word(CI_MMIO_SHAKE, 18'h00000, 32'h0003_0008);
            mmio_write_word(CI_MMIO_SHAKE, 18'h00004, 32'h0000_0018);
            issue_ci(CI_GROUP_SHAKE, mode == 0 ? CI_SHAKE_INIT_ABSORB_128 : CI_SHAKE_INIT_ABSORB_256,
                     '0, '0, CI_STATUS_OK);
            mmio_write_word(CI_MMIO_SHAKE, 18'h00000, '0);
            issue_ci(CI_GROUP_SHAKE, CI_SHAKE_FINALIZE, '0, '0, CI_STATUS_OK);
            issue_ci(CI_GROUP_SHAKE, CI_SHAKE_SQUEEZE, '0, '0, CI_STATUS_OK);
            for (int word_index = 0; word_index < (mode == 0 ? 42 : 34); word_index++) begin
                for (int b = 0; b < 4; b++)
                    expected_word[8*b +: 8] = mode == 0 ?
                        ABC128[1343-8*(4*word_index+b) -: 8] :
                        ABC256[1087-8*(4*word_index+b) -: 8];
                mmio_read_word(CI_MMIO_SHAKE, 18'h01018+4*word_index, expected_word);
            end
        end

        // Two absorb commands cross the rate boundary; reference: hashlib.
        for (int mode = 0; mode < 2; mode++) begin
            for (int w = 0; w < 50; w++)
                mmio_write_word(CI_MMIO_SHAKE, 18'h01008+4*w, 32'h61616161);
            mmio_write_word(CI_MMIO_SHAKE, 18'h00000, 32'h0008_0008);
            mmio_write_word(CI_MMIO_SHAKE, 18'h00004, 32'h0000_0018);
            issue_ci(CI_GROUP_SHAKE, mode == 0 ? CI_SHAKE_INIT_ABSORB_128 : CI_SHAKE_INIT_ABSORB_256,
                     '0, '0, CI_STATUS_OK);
            mmio_write_word(CI_MMIO_SHAKE, 18'h00000, 32'h00c0_0010);
            issue_ci(CI_GROUP_SHAKE, CI_SHAKE_ABSORB, '0, '0, CI_STATUS_OK);
            mmio_write_word(CI_MMIO_SHAKE, 18'h00000, '0);
            issue_ci(CI_GROUP_SHAKE, CI_SHAKE_FINALIZE, '0, '0, CI_STATUS_OK);
            issue_ci(CI_GROUP_SHAKE, CI_SHAKE_SQUEEZE, '0, '0, CI_STATUS_OK);
            for (int word_index = 0; word_index < (mode == 0 ? 42 : 34); word_index++) begin
                for (int b = 0; b < 4; b++)
                    expected_word[8*b +: 8] = mode == 0 ?
                        LONG128[1343-8*(4*word_index+b) -: 8] :
                        LONG256[1087-8*(4*word_index+b) -: 8];
                mmio_read_word(CI_MMIO_SHAKE, 18'h01018+4*word_index, expected_word);
            end
        end

        $display("PASS: tb_mldsa_ci_wrapper");
        $finish;
    end
endmodule
