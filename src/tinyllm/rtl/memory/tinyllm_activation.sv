module tinyllm_activation #(
    parameter int A_LAT = 1, B_LAT = 1
) (
    input logic clk, rst_n, kill,
    input logic act_a_valid,
    output logic act_a_ready,
    input logic [2:0] act_a_region,
    input logic [8:0] act_a_first, act_a_mask,
    input logic [10:0] act_a_k,
    output logic act_q_valid,
    output logic [8:0][15:0] act_q_data,
    input logic act_b_valid,
    input logic [2:0] act_b_region,
    input logic [8:0] act_b_mask,
    input logic [8:0][8:0] act_b_t,
    input logic [8:0][10:0] act_b_k,
    output logic old_valid,
    output logic [8:0][15:0] old_data,
    input logic write_valid,
    output logic write_ready,
    input logic [2:0] write_region,
    input logic [8:0] write_mask,
    input logic [8:0][8:0] write_t,
    input logic [8:0][10:0] write_k,
    input logic [8:0][15:0] write_data
);
    typedef struct packed {
        logic [15:0] word_addr;
        logic [2:0] byte_sel;
        logic [3:0] bank;
    } location_t;
    typedef struct packed {
        logic [8:0] mask;
        logic narrow;
        logic [8:0][3:0] bank;
        logic [8:0][2:0] byte_sel;
    } read_tag_t;

    function automatic location_t locate(input logic [2:0] region, input logic [8:0] t,
                                         input logic [10:0] k);
        int base_word, row_words, byte_idx, tile, f;
        logic narrow;
        narrow = region == 2;
        case (region)
            0: base_word = 0;
            1: base_word = 8208;
            2, 4: base_word = 16416;
            default: base_word = 20520;
        endcase
        row_words = region == 4 ? 384 : narrow ? 72 : 144;
        tile = int'(k[10:6]);
        f = 3*(tile%3)+(tile/3)%3;
        byte_idx = narrow ? int'(k[2:0]) : 2*int'(k[1:0]);
        return '{word_addr:16'(base_word+(int'(t)/9)*row_words+(int'(k)>>(narrow ? 3 : 2))),
                 byte_sel:3'(byte_idx), bank:4'((int'(t)+int'(k[5:0])+f)%9)};
    endfunction

    logic [8:0][1:0] bank_en;
    logic [8:0][1:0][15:0] bank_addr;
    logic [8:0][1:0][7:0] bank_mask;
    logic [8:0][1:0][63:0] bank_write, ram_data;
    logic [8:0][1:0] ram_valid;
    location_t a_loc[9], b_loc[9];
    read_tag_t a_tag, b_tag, a_result, b_result;
    logic b_wr;

    assign act_a_ready = 1'b1;
    assign write_ready = !act_b_valid;
    assign b_wr = write_valid && write_ready;

    always_comb begin
        bank_en = '0;
        bank_addr = '0;
        bank_mask = '0;
        bank_write = '0;
        a_tag.mask = act_a_mask;
        a_tag.narrow = act_a_region == 2;
        b_tag.mask = act_b_mask;
        b_tag.narrow = act_b_region == 2;
        for (int m = 0; m < 9; ++m) begin
            a_loc[m] = locate(act_a_region,
                a_tag.narrow ? act_a_first : act_a_first + 9'(m),
                a_tag.narrow ? {5'(m),act_a_k[5:0]} : act_a_k);
            b_loc[m] = act_b_valid ? locate(act_b_region,act_b_t[m],act_b_k[m])
                                   : locate(write_region,write_t[m],write_k[m]);
            a_tag.bank[m] = a_loc[m].bank;
            a_tag.byte_sel[m] = a_loc[m].byte_sel;
            b_tag.bank[m] = b_loc[m].bank;
            b_tag.byte_sel[m] = b_loc[m].byte_sel;
            if (act_a_valid && act_a_mask[m]) begin
                bank_en[a_loc[m].bank][0] = 1'b1;
                bank_addr[a_loc[m].bank][0] = a_loc[m].word_addr;
            end
            if ((act_b_valid && act_b_mask[m]) || (b_wr && write_mask[m])) begin
                bank_en[b_loc[m].bank][1] = 1'b1;
                bank_addr[b_loc[m].bank][1] = b_loc[m].word_addr;
                bank_mask[b_loc[m].bank][1] = (write_region == 2 ? 8'b1 : 8'b11) << b_loc[m].byte_sel;
                bank_write[b_loc[m].bank][1] = 64'(write_data[m]) << (8*b_loc[m].byte_sel);
            end
        end
    end

    // Each physical port delivers one cycle; align the lane map separately.
    logic a_map_valid, b_map_valid;
    logic [8:0][15:0] a_words, b_words;
    tinyllm_pipe #(.WIDTH($bits(read_tag_t)), .LAT(1)) a_map (
        .clk, .rst_n, .kill, .in_valid(act_a_valid), .in_data(a_tag),
        .out_valid(a_map_valid), .out_data(a_result)
    );
    tinyllm_pipe #(.WIDTH($bits(read_tag_t)), .LAT(1)) b_map (
        .clk, .rst_n, .kill, .in_valid(act_b_valid), .in_data(b_tag),
        .out_valid(b_map_valid), .out_data(b_result)
    );
    for (genvar b = 0; b < 9; ++b) begin : g_bank
        tinyllm_uram_bank #(.DEPTH_BANKS(10)) ram (
            .clk, .rst_n, .kill, .req_valid(bank_en[b]), .wr({b_wr,1'b0}),
            .addr(bank_addr[b]), .wr_mask(bank_mask[b]), .wr_data(bank_write[b]),
            .out_valid(ram_valid[b]), .out_data(ram_data[b])
        );
    end
    for (genvar m = 0; m < 9; ++m) begin : g_lane
        logic [15:0] a_raw, b_raw;
        assign a_raw = 16'(ram_data[a_result.bank[m]][0] >> (8*a_result.byte_sel[m]));
        assign b_raw = 16'(ram_data[b_result.bank[m]][1] >> (8*b_result.byte_sel[m]));
        assign a_words[m] = !a_result.mask[m] ? '0 :
            a_result.narrow ? {{8{a_raw[7]}},a_raw[7:0]} : a_raw;
        assign b_words[m] = !b_result.mask[m] ? '0 :
            b_result.narrow ? {{8{b_raw[7]}},b_raw[7:0]} : b_raw;
    end
    tinyllm_pipe #(.WIDTH(144), .LAT(A_LAT-1)) a_output (
        .clk, .rst_n, .kill, .in_valid(a_map_valid), .in_data(a_words),
        .out_valid(act_q_valid), .out_data(act_q_data)
    );
    tinyllm_pipe #(.WIDTH(144), .LAT(B_LAT-1)) b_output (
        .clk, .rst_n, .kill, .in_valid(b_map_valid), .in_data(b_words),
        .out_valid(old_valid), .out_data(old_data)
    );
endmodule
