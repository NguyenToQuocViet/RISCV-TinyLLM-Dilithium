//------------------------------------------------------------------------------
// Module      : tb_mldsa_params
// Description : Tests FIPS 204 ML-DSA parameter profiles.
// Author      : Nguyen Van Hung
// Date        : 2026-11-14
//------------------------------------------------------------------------------

module tb_mldsa_params;
    import mldsa_params_pkg::*;

    initial begin
        if (MLDSA_Q != 8_380_417 || MLDSA_ZETA != 1_753 || MLDSA_D != 13)
            $fatal(1, "ML-DSA shared constants failed");
        if (profile_k(ML_DSA_44) != 4 || profile_l(ML_DSA_44) != 4 ||
            profile_tau(ML_DSA_44) != 39 || profile_ctilde_bits(ML_DSA_44) != 256)
            $fatal(1, "ML-DSA-44 profile failed");
        if (profile_k(ML_DSA_65) != 6 || profile_l(ML_DSA_65) != 5 ||
            profile_tau(ML_DSA_65) != 49 || profile_ctilde_bits(ML_DSA_65) != 384)
            $fatal(1, "ML-DSA-65 profile failed");
        if (profile_k(ML_DSA_87) != 8 || profile_l(ML_DSA_87) != 7 ||
            profile_tau(ML_DSA_87) != 60 || profile_ctilde_bits(ML_DSA_87) != 512)
            $fatal(1, "ML-DSA-87 profile failed");
        if (MLDSA_TR_BITS != 512 || MLDSA_MU_BITS != 512 || MLDSA_K_RND_BITS != 512)
            $fatal(1, "FIPS transcript lengths failed");
        $display("PASS: tb_mldsa_params");
        $finish;
    end
endmodule
