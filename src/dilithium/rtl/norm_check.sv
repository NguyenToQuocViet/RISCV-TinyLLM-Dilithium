//------------------------------------------------------------------------------
// Module      : norm_check
// Description : Checks coefficient norms against ML-DSA bounds.
// Author      : Nguyen Van Hung
// Date        : 2026-10-19
//------------------------------------------------------------------------------

module norm_check (
    input  logic [2:0]  sec_lvl,
    input  logic [1:0]  mode,
    input  logic        validi,
    input  logic [95:0] di,
    output logic        rej
);
    import mldsa_params_pkg::*;

    localparam logic [1:0] G2_SUB_BETA = 2'd0;
    localparam logic [1:0] G1_SUB_BETA = 2'd1;

    logic [22:0] gamma1;
    logic [22:0] gamma2;
    logic [22:0] beta;
    logic [22:0] cond_upper;
    logic [22:0] cond_lower;
    logic [3:0] rej_lane;

    always_comb begin
        gamma1 = profile_gamma1(sec_lvl);
        gamma2 = profile_gamma2(sec_lvl);
        beta = profile_beta(sec_lvl);

        case (mode)
            G2_SUB_BETA: begin
                cond_upper = gamma2 - beta;
                cond_lower = MLDSA_Q - (gamma2 - beta);
            end
            G1_SUB_BETA: begin
                cond_upper = gamma1 - beta;
                cond_lower = MLDSA_Q - (gamma1 - beta);
            end
            default: begin
                cond_upper = gamma2;
                cond_lower = MLDSA_Q - gamma2;
            end
        endcase

        rej_lane = '0;
        for (int i = 0; i < 4; i++)
            if ((di[24*i +: 24] >= cond_upper) &&
                (di[24*i +: 24] <= cond_lower))
                rej_lane[i] = validi;
        rej = |rej_lane;
    end
endmodule
