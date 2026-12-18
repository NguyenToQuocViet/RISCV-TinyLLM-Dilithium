from ...sim.case import simulate


def residual_ffn(out, artifact):
    return simulate(
        "residual-ffn", "tb/tests/residual_ffn/residual_ffn_tb.sv",
        "tb/tests/residual_ffn/residual_ffn.cpp", [str(out / "ddr/model.bin")],
        out, match="PASS 5E-07", verilator_args=("-Wno-UNOPTFLAT",),
        sources=["rtl/tinyllm_pkg.sv", *(
            f"rtl/common/{name}.sv" for name in ("tinyllm_pipe", "tinyllm_rshift_rne",
            "tinyllm_requant_datapath", "tinyllm_sat", "tinyllm_bram_sdp", "tinyllm_bram_tdp")),
            "rtl/memory/tinyllm_coefficients.sv", "rtl/postprocess/tinyllm_residual.sv",
            "rtl/postprocess/tinyllm_square_sum.sv", "rtl/postprocess/tinyllm_ffn.sv"],
    )
