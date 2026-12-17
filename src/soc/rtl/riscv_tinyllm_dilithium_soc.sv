//------------------------------------------------------------------------------
// Module      : riscv_tinyllm_dilithium_soc
// Description : Connects the BASE_CI core to the Dilithium CI wrapper. Memory
//               and MMIO buses stay at the top-level ports for synthesis.
// Author      : Viet Nguyen To Quoc
// Date        : 2026-12-17
//------------------------------------------------------------------------------

module riscv_tinyllm_dilithium_soc
    import riscv_pkg::*;
(
    //system
    input  logic clk,
    input  logic rst_n,

    //instruction OBI
    input  logic                    instr_gnt,
    input  logic                    instr_rvalid,
    input  logic [INSTR_WIDTH-1:0]  instr_rdata,
    output logic                    instr_req,
    output logic [ADDR_WIDTH-1:0]   instr_addr,
    output logic                    instr_we,
    output logic [3:0]              instr_be,
    output logic [DATA_WIDTH-1:0]   instr_wdata,
    output logic                    instr_rready,

    //data OBI
    input  logic                  data_gnt,
    input  logic                  data_rvalid,
    input  logic [DATA_WIDTH-1:0] data_rdata,
    output logic                  data_req,
    output logic [ADDR_WIDTH-1:0] data_addr,
    output logic                  data_we,
    output logic [3:0]            data_be,
    output logic [DATA_WIDTH-1:0] data_wdata,
    output logic                  data_rready,

    //Dilithium MMIO
    input  logic        mmio_req_valid,
    output logic        mmio_req_ready,
    input  logic        mmio_req_write,
    input  logic [1:0]  mmio_req_window,
    input  logic [17:0] mmio_req_offset,
    input  logic [31:0] mmio_req_wdata,
    input  logic [3:0]  mmio_req_wstrb,
    output logic        mmio_rsp_valid,
    input  logic        mmio_rsp_ready,
    output logic [31:0] mmio_rsp_rdata,

    //Dilithium status
    output logic [2:0] sec_lvl,

    //interrupt source
    input  logic irq_external
);
    //core to Dilithium CI
    logic                  dil_req;
    logic                  dil_gnt;
    logic [6:0]            dil_group;
    logic [2:0]            dil_op;
    logic [DATA_WIDTH-1:0] dil_src;
    logic [DATA_WIDTH-1:0] dil_dst;
    logic                  dil_rvalid;
    logic [DATA_WIDTH-1:0] dil_status;

    //RISC-V core
    core_top #(
        .CORE_PROFILE       (PROFILE_BASE_CI)
    ) riscv_core (
        .clk                (clk),
        .rst_n              (rst_n),

        .instr_gnt          (instr_gnt),
        .instr_rvalid       (instr_rvalid),
        .instr_rdata        (instr_rdata),
        .instr_req          (instr_req),
        .instr_addr         (instr_addr),
        .instr_we           (instr_we),
        .instr_be           (instr_be),
        .instr_wdata        (instr_wdata),
        .instr_rready       (instr_rready),

        .data_gnt           (data_gnt),
        .data_rvalid        (data_rvalid),
        .data_rdata         (data_rdata),
        .data_req           (data_req),
        .data_addr          (data_addr),
        .data_we            (data_we),
        .data_be            (data_be),
        .data_wdata         (data_wdata),
        .data_rready        (data_rready),

        .dil_gnt            (dil_gnt),
        .dil_rvalid         (dil_rvalid),
        .dil_status         (dil_status),
        .dil_req            (dil_req),
        .dil_group          (dil_group),
        .dil_op             (dil_op),
        .dil_src            (dil_src),
        .dil_dst            (dil_dst),

        .irq_external       (irq_external)
    );

    //Dilithium CI wrapper, reset is active-high
    mldsa_ci_wrapper dilithium_ci (
        .clk                (clk),
        .rst                (~rst_n),

        .dil_req            (dil_req),
        .dil_gnt            (dil_gnt),
        .dil_group          (dil_group),
        .dil_op             (dil_op),
        .dil_src            (dil_src),
        .dil_dst            (dil_dst),
        .dil_rvalid         (dil_rvalid),
        .dil_status         (dil_status),

        .mmio_req_valid     (mmio_req_valid),
        .mmio_req_ready     (mmio_req_ready),
        .mmio_req_write     (mmio_req_write),
        .mmio_req_window    (mmio_req_window),
        .mmio_req_offset    (mmio_req_offset),
        .mmio_req_wdata     (mmio_req_wdata),
        .mmio_req_wstrb     (mmio_req_wstrb),
        .mmio_rsp_valid     (mmio_rsp_valid),
        .mmio_rsp_ready     (mmio_rsp_ready),
        .mmio_rsp_rdata     (mmio_rsp_rdata),

        .sec_lvl            (sec_lvl)
    );
endmodule
