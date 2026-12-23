from ...sim.case import simulate
from ...sim.case import ROOT
from tools.ddr_image.source import sha


def matmul(out, _artifact):
    model = "tb/sim/dsp_mac_functional.sv"
    sources = [model, "tb/sim/unisim_globals.sv", "rtl/tinyllm_pkg.sv", "rtl/common/tinyllm_pipe.sv",
               "rtl/common/tinyllm_bram_sdp.sv", "rtl/matmul/tinyllm_pe.sv", "rtl/matmul/tinyllm_pe_branch.sv",
               "rtl/matmul/tinyllm_drain_fifo.sv", "rtl/matmul/tinyllm_matmul.sv"]
    result = {"dsp_model": {"source": model, "sha256": sha(ROOT / model)}}
    # The default configuration takes every parameter from tinyllm_pkg.
    for name, parameters, tree, fifo in (
        ("default", {}, 1, 128),
        ("deep-tree-single-bank",
         {"A_LAT": 3, "W_LAT": 2, "KV_LAT": 4, "A_TREE_LAT": 2, "DRN_FIFO_DEPTH": 64}, 2, 64),
    ):
        args = tuple(f"-G{key}={value}" for key, value in parameters.items())
        result[name] = simulate(f"matmul-{name}", "tb/tests/matmul/matmul_tb.sv",
                                "tb/tests/matmul/matmul.cpp", [str(tree+3), str(fifo)],
                                out, match="PASS matmul H=", sources=sources,
                                verilator_args=("--timing", *args), build_timeout=720, run_timeout=360)
    return result
