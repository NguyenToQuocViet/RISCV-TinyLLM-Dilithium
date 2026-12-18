from ...sim.case import simulate
from ..core_interface.cases import PKG


def fifo(out, _artifact):
    base = "tb/tests/fifo"
    sources = [PKG, "rtl/common/tinyllm_pipe.sv", "rtl/common/tinyllm_bram_sdp.sv",
               "rtl/common/tinyllm_reserved_fifo.sv", "rtl/matmul/tinyllm_drain_fifo.sv"]
    return {
        f"{banks}-banks": simulate(
            f"fifo-{banks}-banks", f"{base}/fifo_tb.sv", f"{base}/fifo.cpp", [str(banks)],
            out, match=f"PASS drain FIFO: banks={banks}", sources=sources,
            verilator_args=(f"-GDRAIN_DEPTH={banks * 64}",),
        )
        for banks in (2, 1, 4)
    }
