from ...sim.case import simulate


def performance(out, _artifact):
    base = "tb/tests/performance"
    return simulate("performance", f"{base}/perf_tb.sv", f"{base}/perf.cpp", [], out,
                    match="PASS performance", sources=["rtl/tinyllm_pkg.sv",
                    "rtl/common/tinyllm_pipe.sv", "rtl/common/tinyllm_bram_sdp.sv",
                    "rtl/control/tinyllm_perf.sv"])
