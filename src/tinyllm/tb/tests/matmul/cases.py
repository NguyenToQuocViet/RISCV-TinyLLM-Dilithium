from ...sim.case import simulate
from ...sim.case import ROOT
from tools.ddr_image.source import sha


def matmul(out, _artifact):
    model = "tb/sim/dsp_mac_functional.sv"
    sources = [model, "tb/sim/unisim_globals.sv", "rtl/tinyllm_pkg.sv", "rtl/common/tinyllm_pipe.sv",
               "rtl/common/tinyllm_bram_sdp.sv", "rtl/matmul/tinyllm_pe.sv", "rtl/matmul/tinyllm_pe_branch.sv",
               "rtl/matmul/tinyllm_drain_fifo.sv", "rtl/matmul/tinyllm_matmul.sv"]
    result = {"dsp_model": {"source": model, "sha256": sha(ROOT / model)}}
    for name, config in {
        "default": (10, 10, 10, 1, 128),
        "deep-tree-single-bank": (3, 2, 4, 2, 64),
    }.items():
        a, w, kv, tree, fifo = config
        args = tuple(f"-G{key}={value}" for key, value in zip(
            ("A_LAT", "W_LAT", "KV_LAT", "A_TREE_LAT", "DRN_FIFO_DEPTH"), config))
        result[name] = simulate(f"matmul-{name}", "tb/tests/matmul/matmul_tb.sv",
                                "tb/tests/matmul/matmul.cpp", list(map(str, (max(a, w, kv), tree+3, fifo))),
                                out, match="PASS matmul H=", sources=sources,
                                verilator_args=("--timing", *args), build_timeout=720, run_timeout=360)
    return result
