module ram_tb (
    input logic clk, rst_n, kill,
    input logic s_wr, s_rd,
    input logic [8:0] s_waddr, s_raddr,
    input logic [71:0] s_word,
    output logic s_valid,
    output logic [71:0] s_data,
    input logic r_wr, r_rd,
    input logic [9:0] r_waddr,
    input logic [13:0] r_raddr,
    input logic [31:0] r_word,
    output logic r_valid,
    output logic [1:0] r_data,
    input logic [1:0] t_req, t_wr,
    input logic [9:0] t_addr_a, t_addr_b,
    input logic [35:0] t_word_a, t_word_b,
    output logic [1:0] t_valid,
    output logic [35:0] t_data_a, t_data_b,
    input logic [1:0] u_req, u_wr,
    input logic [13:0] u_addr_a, u_addr_b,
    input logic [63:0] u_word_a, u_word_b,
    input logic [7:0] u_mask_a, u_mask_b,
    output logic [1:0] u_valid,
    output logic [63:0] u_data_a, u_data_b,
    output logic [1:0] u3_valid,
    output logic [63:0] u3_data_a, u3_data_b,
    output logic [1:0] u5_valid,
    output logic [63:0] u5_data_a, u5_data_b
);
    unisim_globals glbl();
    tinyllm_bram_sdp sdp (
        .clk, .rst_n, .kill, .wr_valid(s_wr), .wr_addr(s_waddr), .wr_data(s_word),
        .rd_valid(s_rd), .rd_addr(s_raddr), .out_valid(s_valid), .out_data(s_data)
    );
    tinyllm_bram_rope_bits rope (
        .clk, .rst_n, .kill, .wr_valid(r_wr), .wr_addr(r_waddr), .wr_data(r_word),
        .rd_valid(r_rd), .rd_addr(r_raddr), .out_valid(r_valid), .out_data(r_data)
    );
    tinyllm_bram_tdp tdp (
        .clk, .rst_n, .kill, .req_valid(t_req), .wr(t_wr), .addr({t_addr_b, t_addr_a}),
        .wr_data({t_word_b, t_word_a}), .out_valid(t_valid), .out_data({t_data_b, t_data_a})
    );
    // Direct read, one cascade register, and every cascade register plus a fabric stage.
    tinyllm_uram_bank #(.DEPTH_BANKS(3), .LAT(1)) uram (
        .clk, .rst_n, .kill, .req_valid(u_req), .wr(u_wr), .addr({u_addr_b, u_addr_a}),
        .wr_data({u_word_b, u_word_a}), .wr_mask({u_mask_b, u_mask_a}),
        .out_valid(u_valid), .out_data({u_data_b, u_data_a})
    );
    tinyllm_uram_bank #(.DEPTH_BANKS(3), .LAT(3)) uram_registered (
        .clk, .rst_n, .kill, .req_valid(u_req), .wr(u_wr), .addr({u_addr_b, u_addr_a}),
        .wr_data({u_word_b, u_word_a}), .wr_mask({u_mask_b, u_mask_a}),
        .out_valid(u3_valid), .out_data({u3_data_b, u3_data_a})
    );
    tinyllm_uram_bank #(.DEPTH_BANKS(3), .LAT(5)) uram_deep (
        .clk, .rst_n, .kill, .req_valid(u_req), .wr(u_wr), .addr({u_addr_b, u_addr_a}),
        .wr_data({u_word_b, u_word_a}), .wr_mask({u_mask_b, u_mask_a}),
        .out_valid(u5_valid), .out_data({u5_data_b, u5_data_a})
    );

    always @(posedge clk) if (rst_n && !kill) begin
        assert (!(s_wr && s_rd && s_waddr == s_raddr))
            else $fatal(1, "BRAM SDP read/write address collision");
        assert (!((&t_req) && (|t_wr) && t_addr_a == t_addr_b))
            else $fatal(1, "BRAM TDP address collision");
        assert (!(r_wr && r_rd && r_waddr == r_raddr[13:4]))
            else $fatal(1, "RoPE BRAM read/write address collision");
    end
endmodule
