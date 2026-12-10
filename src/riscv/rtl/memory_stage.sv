//------------------------------------------------------------------------------
// Module      : memory_stage
// Description : Compose data OBI transactions and load/store formatting.
// Author      : Viet Nguyen To Quoc
// Date        : 2026-10-22
//------------------------------------------------------------------------------

module memory_stage
    import riscv_pkg::*;
#(
    parameter int CORE_PROFILE = PROFILE_BASE
)
(
    //system
    input logic clk,
    input logic rst_n,

    //EX_MEM interface
    input logic instruction_valid,
    input logic [DATA_WIDTH-1:0] ex_result,
    input logic [DATA_WIDTH-1:0] store_data,
    input logic mem_en,
    input logic mem_write,
    input mem_type_t mem_type,

    //EX_MEM CI payload, unused in BASE
    /* verilator lint_off UNUSEDSIGNAL */
    input logic ci,
    input logic [6:0] ci_funct7,
    input logic [2:0] ci_funct3,
    /* verilator lint_on UNUSEDSIGNAL */

    //MEM_WB interface
    output logic [DATA_WIDTH-1:0] load_result,

    //HCU interface
    output logic mem_wait,

    //data OBI response
    input logic gnt,
    input logic rvalid,
    input logic [DATA_WIDTH-1:0] rdata,

    //data OBI request
    output logic req,
    output logic [ADDR_WIDTH-1:0] addr,
    output logic [DATA_WIDTH-1:0] wdata,
    output logic we,
    output logic [3:0] be,
    output logic rready,

    //Dilithium response, unused in BASE
    /* verilator lint_off UNUSEDSIGNAL */
    input logic dil_gnt,
    input logic dil_rvalid,
    input logic [DATA_WIDTH-1:0] dil_status,
    /* verilator lint_on UNUSEDSIGNAL */

    //Dilithium request
    output logic dil_req,
    output logic [6:0] dil_group,
    output logic [2:0] dil_op,
    output logic [DATA_WIDTH-1:0] dil_src,
    output logic [DATA_WIDTH-1:0] dil_dst
);
    logic [ADDR_WIDTH-1:0] aligned_address;
    logic [DATA_WIDTH-1:0] write_data;
    logic [3:0] byte_enable;

    request_formatter mem_req_formatter (
        .effective_address  (ex_result),
        .store_data         (store_data),
        .mem_type           (mem_type),

        .aligned_address    (aligned_address),
        .write_data         (write_data),
        .byte_enable        (byte_enable)
    );

    logic ctrl_req;
    logic ctrl_gnt;
    logic ctrl_rvalid;
    logic [DATA_WIDTH-1:0] ctrl_rdata;

    //target router only in BASE_CI
    if (CORE_PROFILE == PROFILE_BASE_CI) begin : g_router
        target_router mem_target_router (
            .ctrl_req           (ctrl_req),

            .ci                 (ci),
            .ci_funct3          (ci_funct3),
            .ci_funct7          (ci_funct7),
            .ex_result          (ex_result),
            .store_data         (store_data),

            .data_gnt           (gnt),
            .data_rvalid        (rvalid),
            .data_rdata         (rdata),

            .dil_gnt            (dil_gnt),
            .dil_rvalid         (dil_rvalid),
            .dil_status         (dil_status),

            .ctrl_gnt           (ctrl_gnt),
            .ctrl_rvalid        (ctrl_rvalid),
            .ctrl_rdata         (ctrl_rdata),

            .data_req           (req),

            .dil_req            (dil_req),
            .dil_group          (dil_group),
            .dil_op             (dil_op),
            .dil_src            (dil_src),
            .dil_dst            (dil_dst)
        );
    end else begin : g_no_router
        //controller drives the data port directly
        assign req         = ctrl_req;
        assign ctrl_gnt    = gnt;
        assign ctrl_rvalid = rvalid;
        assign ctrl_rdata  = rdata;

        //no CI in BASE
        assign dil_req     = 1'b0;
        assign dil_group   = '0;
        assign dil_op      = '0;
        assign dil_src     = '0;
        assign dil_dst     = '0;
    end

    logic [DATA_WIDTH-1:0] read_data;

    data_obi_controller mem_obi_controller (
        .clk                (clk),
        .rst_n              (rst_n),

        .instruction_valid  (instruction_valid),
        .mem_en             (mem_en),
        .mem_write          (mem_write),
        .aligned_address    (aligned_address),
        .byte_enable        (byte_enable),
        .write_data         (write_data),

        .read_data          (read_data),    //load formatter
        .mem_wait           (mem_wait),

        .req                (ctrl_req),
        .addr               (addr),
        .we                 (we),
        .be                 (be),
        .wdata              (wdata),
        .rready             (rready),

        .rdata              (ctrl_rdata),
        .gnt                (ctrl_gnt),
        .rvalid             (ctrl_rvalid)
    );

    load_formatter mem_load_formatter (
        .read_data          (read_data),
        .effective_address  (ex_result),
        .mem_type           (mem_type),

        .load_result        (load_result)
    );

endmodule
