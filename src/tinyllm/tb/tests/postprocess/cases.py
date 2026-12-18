from ...sim.case import simulate


def postprocess(out, _artifact):
    return simulate("postprocess", "tb/tests/postprocess/postprocess_tb.sv",
                    "tb/tests/postprocess/postprocess.cpp", [], out, match="PASS postprocess",
                    sources=["rtl/tinyllm_pkg.sv", "rtl/common/tinyllm_pipe.sv",
                             "rtl/common/tinyllm_rshift_rne.sv", "rtl/common/tinyllm_reserved_fifo.sv",
                             "rtl/postprocess/tinyllm_pp_lane.sv", "rtl/postprocess/tinyllm_postprocess.sv"])
