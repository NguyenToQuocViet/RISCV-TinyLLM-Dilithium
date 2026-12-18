from ...sim.case import simulate


def attention(out, artifact):
    return simulate(
        "attention", "tb/tests/attention/attention_tb.sv", "tb/tests/attention/attention.cpp", [],
        out, match="PASS 5E-04/05/09",
        sources=["rtl/tinyllm_pkg.sv", "rtl/common/tinyllm_pipe.sv",
                 "rtl/common/tinyllm_reserved_fifo.sv", "rtl/common/tinyllm_bram_sdp.sv",
                 "rtl/postprocess/tinyllm_attention.sv", "rtl/postprocess/tinyllm_pv_divide.sv"],
    )
