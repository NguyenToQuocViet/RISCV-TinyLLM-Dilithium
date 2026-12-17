//------------------------------------------------------------------------------
// Module      : sha3_pkg
// Description : Defines SHA3 constants and byte-order helpers.
// Author      : Nguyen Van Hung
// Date        : 2026-11-17
//------------------------------------------------------------------------------

// SystemVerilog port of rtl_src/sha3_pkg.vhd.  This package deliberately
// contains the SHA3/Keccak-facing portion of the original package; the AES
// component declarations in the VHDL source are not used by this design.
package sha3_pkg;
    localparam int SHA3_ROUND1 = 1;
    localparam int SHA3_ROUND2 = 2;
    localparam int SHA3_ROUND3 = 3;

    localparam int HASH_SIZE_224 = 224;
    localparam int HASH_SIZE_256 = 256;
    localparam int HASH_SIZE_384 = 384;
    localparam int HASH_SIZE_512 = 512;

    localparam int COUNTER_STYLE_1 = 1;
    localparam int COUNTER_STYLE_2 = 2;
    localparam int COUNTER_STYLE_3 = 3;

    localparam logic [7:0] LOOKUP_SEL_LVL2_64BIT_PAD [0:7] = '{
        8'h80, 8'h40, 8'h20, 8'h10, 8'h08, 8'h04, 8'h02, 8'h01
    };
    localparam logic [7:0] LOOKUP_SEL_LVL1_64BIT_PAD [0:7] = '{
        8'h00, 8'h80, 8'hc0, 8'he0, 8'hf0, 8'hf8, 8'hfc, 8'hfe
    };
    localparam logic [7:0] LOOKUP_SEL_LVL1_64BIT_OUT_ZEROPAD [0:7] = '{
        8'hff, 8'h80, 8'hc0, 8'he0, 8'hf0, 8'hf8, 8'hfc, 8'hfe
    };

    function automatic int log2(input int n);
        if (n == 0)
            return 0;
        if (n <= 2)
            return 1;
        if ((n % 2) == 0)
            return 1 + log2(n / 2);
        return 1 + log2((n + 1) / 2);
    endfunction

    function automatic int divceil(input int a, input int b);
        return (a + b - 1) / b;
    endfunction

    function automatic logic [31:0] switch_endian_byte32(input logic [31:0] x);
        return {x[7:0], x[15:8], x[23:16], x[31:24]};
    endfunction

    function automatic logic [63:0] switch_endian_word64(input logic [63:0] x);
        return {x[7:0], x[15:8], x[23:16], x[31:24],
                x[39:32], x[47:40], x[55:48], x[63:56]};
    endfunction
endpackage
