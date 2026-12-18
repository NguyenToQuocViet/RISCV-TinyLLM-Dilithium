// Each 32-bit write packs sixteen consecutive correction pairs.
module tinyllm_bram_rope_bits (
    input  logic clk, rst_n, kill,
    input  logic wr_valid,
    input  logic [9:0] wr_addr,
    input  logic [31:0] wr_data,
    input  logic rd_valid,
    input  logic [13:0] rd_addr,
    output logic out_valid,
    output logic [1:0] out_data
);
    (* ram_style = "block" *) logic [1:0] mem [16384];
    logic pending;

    always @(posedge clk) begin
        if (rst_n && !kill && wr_valid)
            for (int pair_index = 0; pair_index < 16; ++pair_index)
                mem[{wr_addr, 4'(pair_index)}] <= wr_data[2*pair_index +: 2];
        if (rst_n && !kill && rd_valid) out_data <= mem[rd_addr];
        pending <= rst_n && !kill && rd_valid;
    end
    assign out_valid = pending && rst_n && !kill;
endmodule
