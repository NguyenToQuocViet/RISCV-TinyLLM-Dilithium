//------------------------------------------------------------------------------
// Module      : mldsa_params_pkg
// Description : FIPS 204 ML-DSA parameter profiles and shared constants.
// Author      : Nguyen Van Hung
// Date        : 2026-10-21
//------------------------------------------------------------------------------

package mldsa_params_pkg;
    // Keep the existing three-bit transport encoding until the CI wrapper owns
    // the architectural parameter-set field.
    localparam logic [2:0] ML_DSA_44 = 3'd2;
    localparam logic [2:0] ML_DSA_65 = 3'd3;
    localparam logic [2:0] ML_DSA_87 = 3'd5;

    localparam int unsigned MLDSA_N                = 256;
    localparam int unsigned MLDSA_Q                = 8_380_417;
    localparam int unsigned MLDSA_ZETA             = 1_753;
    localparam int unsigned MLDSA_D                = 13;
    localparam int unsigned MLDSA_TR_BITS          = 512;
    localparam int unsigned MLDSA_MU_BITS          = 512;
    localparam int unsigned MLDSA_RND_BITS         = 256;
    localparam int unsigned MLDSA_K_RND_BITS       = 512;
    localparam int unsigned MLDSA_RHO_PRIME_BITS   = 512;

    function automatic logic profile_valid(input logic [2:0] profile);
        return profile == ML_DSA_44 || profile == ML_DSA_65 || profile == ML_DSA_87;
    endfunction

    function automatic int unsigned profile_k(input logic [2:0] profile);
        case (profile)
            ML_DSA_44: return 4;
            ML_DSA_65: return 6;
            ML_DSA_87: return 8;
            default:    return 0;
        endcase
    endfunction

    function automatic int unsigned profile_l(input logic [2:0] profile);
        case (profile)
            ML_DSA_44: return 4;
            ML_DSA_65: return 5;
            ML_DSA_87: return 7;
            default:    return 0;
        endcase
    endfunction
    
    function automatic int unsigned profile_eta(input logic [2:0] profile);
        return profile == ML_DSA_65 ? 4 : 2;
    endfunction

    function automatic int unsigned profile_tau(input logic [2:0] profile);
        case (profile)
            ML_DSA_44: return 39;
            ML_DSA_65: return 49;
            ML_DSA_87: return 60;
            default:    return 0;
        endcase
    endfunction

    function automatic int unsigned profile_lambda_bits(input logic [2:0] profile);
        case (profile)
            ML_DSA_44: return 128;
            ML_DSA_65: return 192;
            ML_DSA_87: return 256;
            default:    return 0;
        endcase
    endfunction

    function automatic int unsigned profile_ctilde_bits(input logic [2:0] profile);
        case (profile)
            ML_DSA_44: return 256;
            ML_DSA_65: return 384;
            ML_DSA_87: return 512;
            default:    return 0;
        endcase
    endfunction

    function automatic int unsigned profile_gamma1(input logic [2:0] profile);
        return profile == ML_DSA_44 ? (1 << 17) : (1 << 19);
    endfunction

    function automatic int unsigned profile_gamma2(input logic [2:0] profile);
        return profile == ML_DSA_44 ? 95_232 : 261_888;
    endfunction

    function automatic int unsigned profile_beta(input logic [2:0] profile);
        case (profile)
            ML_DSA_44: return 78;
            ML_DSA_65: return 196;
            ML_DSA_87: return 120;
            default:    return 0;
        endcase
    endfunction

    function automatic int unsigned profile_omega(input logic [2:0] profile);
        case (profile)
            ML_DSA_44: return 80;
            ML_DSA_65: return 55;
            ML_DSA_87: return 75;
            default:    return 0;
        endcase
    endfunction

    function automatic int unsigned profile_w1_words(input logic [2:0] profile);
        case (profile)
            ML_DSA_44: return 96;
            ML_DSA_65: return 96;
            ML_DSA_87: return 128;
            default:    return 0;
        endcase
    endfunction

    function automatic int unsigned profile_hint_bytes(input logic [2:0] profile);
        return profile_omega(profile) + profile_k(profile);
    endfunction

    function automatic int unsigned profile_w1_modulus(input logic [2:0] profile);
        return profile == ML_DSA_44 ? 44 : 16;
    endfunction
endpackage
