//------------------------------------------------------------------------------
// Module      : target_router
// Description : Routes the MEM transaction to the data OBI port or the dil_*
//               port by the EX/MEM ci.
// Author      : Viet Nguyen To Quoc
// Date        : 2026-12-10
//------------------------------------------------------------------------------

module target_router
    import riscv_pkg::*;
(
    //controller request
    input logic ctrl_req,

    //EX/MEM payload
    input logic ci,
    input logic [2:0] ci_funct3,
    input logic [6:0] ci_funct7,
    input logic [DATA_WIDTH-1:0] ex_result,
    input logic [DATA_WIDTH-1:0] store_data,

    //data OBI response
    input logic data_gnt,
    input logic data_rvalid,
    input logic [DATA_WIDTH-1:0] data_rdata,

    //Dilithium response
    input logic dil_gnt,
    input logic dil_rvalid,
    input logic [DATA_WIDTH-1:0] dil_status,

    //controller response
    output logic ctrl_gnt,
    output logic ctrl_rvalid,
    output logic [DATA_WIDTH-1:0] ctrl_rdata,

    //data OBI request
    output logic data_req,

    //Dilithium request
    output logic dil_req,
    output logic [6:0] dil_group,
    output logic [2:0] dil_op,
    output logic [DATA_WIDTH-1:0] dil_src,
    output logic [DATA_WIDTH-1:0] dil_dst
);
    always_comb begin : target_mux
        //default
        ctrl_gnt    = data_gnt;
        ctrl_rvalid = data_rvalid;
        ctrl_rdata  = data_rdata;

        data_req    = 1'b0;
        dil_req     = 1'b0;

        //CI payload
        dil_group   = ci_funct7;
        dil_op      = ci_funct3;
        dil_src     = ex_result;
        dil_dst     = store_data;

        //response route by ci only
        if (ci) begin
            ctrl_gnt    = dil_gnt;
            ctrl_rvalid = dil_rvalid;
            ctrl_rdata  = dil_status;
        end

        //request route
        if (ctrl_req) begin
            if (ci) begin
                dil_req = 1'b1;
            end else begin
                data_req = 1'b1;
            end
        end
    end
endmodule
