//------------------------------------------------------------------------------
// Module      : mldsa_ci_poly_bank
// Description : True dual-port polynomial storage bank.
// Author      : Nguyen Van Hung
// Date        : 2026-12-17
//------------------------------------------------------------------------------

`timescale 1ns/1ps
module mldsa_ci_poly_bank #(
    parameter int unsigned DATA_WIDTH = 96,
    parameter int unsigned DEPTH      = 4096,
    parameter int unsigned ADDR_WIDTH = $clog2(DEPTH)
) (
    input  logic                  clk,
    input  logic                  ena,
    input  logic                  wea,
    input  logic [ADDR_WIDTH-1:0] addra,
    input  logic [DATA_WIDTH-1:0] dina,
    output logic [DATA_WIDTH-1:0] douta,
    input  logic                  enb,
    input  logic                  web,
    input  logic [ADDR_WIDTH-1:0] addrb,
    input  logic [DATA_WIDTH-1:0] dinb,
    output logic [DATA_WIDTH-1:0] doutb
);
    (* ram_style = "block" *) logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    always_ff @(posedge clk) begin
        if (ena) begin
            if (wea)
                mem[addra] <= dina;
            douta <= mem[addra];
        end
    end

    always_ff @(posedge clk) begin
        if (enb) begin
            if (web)
                mem[addrb] <= dinb;
            doutb <= mem[addrb];
        end
    end
endmodule
