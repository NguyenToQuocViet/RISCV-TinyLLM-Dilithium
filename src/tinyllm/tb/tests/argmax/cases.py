from ...sim.case import simulate


def argmax(out, artifact):
    return simulate(
        "argmax", "tb/tests/argmax/argmax_tb.sv", "tb/tests/argmax/argmax.cpp", [],
        out, match="PASS 5E-08/09",
        sources=["rtl/tinyllm_pkg.sv", "rtl/common/tinyllm_pipe.sv",
                 "rtl/postprocess/tinyllm_argmax.sv"],
    )
