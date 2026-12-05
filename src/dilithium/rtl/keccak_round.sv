//------------------------------------------------------------------------------
// Module      : keccak_round
// Description : Implements one Keccak-f[1600] round.
// Author      : Nguyen Van Hung
// Date        : 2026-09-24
//------------------------------------------------------------------------------

// SystemVerilog port of the Keccak-f[1600] round.  The lane ordering follows
// the original VHDL gbertoni_round architecture exactly.
module keccak_round (
    input  logic [1599:0] rin,
    input  logic [63:0]   rc,
    output logic [1599:0] rout
);
    logic [63:0] a     [0:4][0:4];
    logic [63:0] theta [0:4][0:4];
    logic [63:0] rho   [0:4][0:4];
    logic [63:0] pi    [0:4][0:4];
    logic [63:0] chi   [0:4][0:4];
    logic [63:0] c     [0:4];

    localparam int RHO [0:4][0:4] = '{
        '{ 0,  1, 62, 28, 27},
        '{36, 44,  6, 55, 20},
        '{ 3, 10, 43, 25, 39},
        '{41, 45, 15, 21,  8},
        '{18,  2, 61, 56, 14}
    };

    function automatic logic [63:0] rol64(input logic [63:0] value, input int amount);
        if (amount == 0)
            return value;
        return (value << amount) | (value >> (64 - amount));
    endfunction

    always_comb begin
        rout = '0;
        for (int y = 0; y < 5; y++)
            for (int x = 0; x < 5; x++)
                a[y][x] = rin[1599 - 320*y - 64*x -: 64];
        for (int x = 0; x < 5; x++)
            c[x] = a[0][x] ^ a[1][x] ^ a[2][x] ^ a[3][x] ^ a[4][x];

        for (int y = 0; y < 5; y++)
            for (int x = 0; x < 5; x++)
                theta[y][x] = a[y][x] ^ c[(x + 4) % 5] ^ rol64(c[(x + 1) % 5], 1);

        for (int y = 0; y < 5; y++)
            for (int x = 0; x < 5; x++)
                rho[y][x] = rol64(theta[y][x], RHO[y][x]);

        for (int y = 0; y < 5; y++)
            for (int x = 0; x < 5; x++)
                pi[(2*x + 3*y) % 5][y] = rho[y][x];

        for (int y = 0; y < 5; y++)
            for (int x = 0; x < 5; x++)
                chi[y][x] = pi[y][x] ^ ((~pi[y][(x + 1) % 5]) & pi[y][(x + 2) % 5]);

        chi[0][0] = chi[0][0] ^ rc;
        for (int y = 0; y < 5; y++)
            for (int x = 0; x < 5; x++)
                rout[1599 - 320*y - 64*x -: 64] = chi[y][x];
    end
endmodule
