//------------------------------------------------------------------------------
// Module      : tb_mldsa_ci_func
// Description : Script driven functional testbench for mldsa_ci_wrapper.
//               Executes a command script produced by verif/gen_*.py and checks
//               every status word and every MMIO read against the FIPS 204
//               reference model.  Script commands (all numbers are hex):
//                 C group op src dst exp_status   issue one CI, check status
//                 W window offset data            MMIO write
//                 R window offset expected        MMIO read and compare
//                 E                               end of script
//               An expected value of ffffffff disables the comparison and the
//               observed value is only printed.
//------------------------------------------------------------------------------
`timescale 1ns/1ps

module tb_mldsa_ci_func;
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

    always #5 clk = ~clk;

    mldsa_ci_wrapper dut (.*);

    int unsigned errors = 0;
    int unsigned checks = 0;
    int unsigned cycle_count = 0;
    always @(posedge clk) cycle_count <= cycle_count + 1;

    task automatic issue_ci(
        input logic [6:0] group,
        input logic [2:0] op,
        input logic [31:0] src,
        input logic [31:0] dst,
        input logic [31:0] expected_status
    );
        int unsigned t0;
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
            t0 = cycle_count;
            @(negedge clk);
            dil_req = 1'b0;
            while (!dil_rvalid) @(posedge clk);
            checks++;
            $display("CI group=%0d op=%0d status=%0d cycles=%0d", group, op, dil_status, cycle_count - t0);
            if (expected_status !== 32'hffffffff && dil_status !== expected_status) begin
                errors++;
                $display("MISMATCH CI group=%0d op=%0d src=%08x dst=%08x got status %0d expected %0d",
                         group, op, src, dst, dil_status, expected_status);
            end
            @(posedge clk);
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
            checks++;
            if (expected_data === 32'hffffffff)
                $display("DUMP window=%0d offset=%05x data=%08x", window, offset, mmio_rsp_rdata);
            else if (mmio_rsp_rdata !== expected_data) begin
                errors++;
                if (errors < 40)
                    $display("MISMATCH MMIO window=%0d offset=%05x got %08x expected %08x",
                             window, offset, mmio_rsp_rdata, expected_data);
            end
            @(posedge clk);
        end
    endtask

    reg [8*128-1:0] script_name;
    integer fd;
    integer rc;
    reg [8*16-1:0] cmd;
    logic [31:0] a0, a1, a2, a3, a4;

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
        if (!$value$plusargs("script=%s", script_name))
            script_name = "script.txt";
        fd = $fopen(script_name, "r");
        if (fd == 0) begin
            $display("FAIL: cannot open script %s", script_name);
            $finish;
        end
        repeat (4) @(posedge clk);
        rst = 1'b0;
        repeat (2) @(posedge clk);
        forever begin
            rc = $fscanf(fd, "%s", cmd);
            if (rc != 1) break;
            if (cmd == "C") begin
                rc = $fscanf(fd, "%h %h %h %h %h", a0, a1, a2, a3, a4);
                issue_ci(a0[6:0], a1[2:0], a2, a3, a4);
            end else if (cmd == "W") begin
                rc = $fscanf(fd, "%h %h %h", a0, a1, a2);
                mmio_write_word(a0[1:0], a1[17:0], a2);
            end else if (cmd == "R") begin
                rc = $fscanf(fd, "%h %h %h", a0, a1, a2);
                mmio_read_word(a0[1:0], a1[17:0], a2);
            end else if (cmd == "E") begin
                break;
            end else begin
                $display("FAIL: unknown script command %s", cmd);
                errors++;
                break;
            end
        end
        $fclose(fd);
        if (errors == 0)
            $display("PASS: tb_mldsa_ci_func (%0d checks)", checks);
        else
            $display("FAIL: tb_mldsa_ci_func, %0d errors in %0d checks", errors, checks);
        $finish;
    end

    initial begin
        #2000000000;
        $display("FAIL: tb_mldsa_ci_func timed out");
        $finish;
    end
endmodule
