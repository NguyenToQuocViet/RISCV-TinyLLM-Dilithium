from ...sim.case import simulate

RTL = ["rtl/tinyllm_pkg.sv", *(
    f"rtl/common/tinyllm_{name}.sv" for name in ("pipe", "delay", "bram_sdp", "reserved_fifo")),
    *(f"rtl/postprocess/tinyllm_{name}.sv" for name in
      ("pp_lanes", "residual", "square_sum", "ffn", "embedding"))]


def arithmetic(out, _artifact):
    base = "tb/tests/arithmetic"
    return simulate("arithmetic", f"{base}/arithmetic_tb.sv", f"{base}/arithmetic.cpp",
                    [], out, match="PASS arithmetic", sources=RTL)
