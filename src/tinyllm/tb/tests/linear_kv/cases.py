from ...sim.case import ROOT, execute, simulate
from ...sim.rtl import transport_sources, datapath_sources
from ...sim.unisim import prepare_unisim
from tools.ddr_image.source import sha


def linear_kv(out, artifact):
    from .fixture import make_fixture

    image = str(out / "ddr/model.bin")
    vectors = out / "linear_kv.bin"
    make_fixture(artifact, vectors)
    dsp = "tb/sim/dsp_mac_functional.sv"
    bram, bram_model = prepare_unisim(out, "RAMB36E2")
    # Verilator 5.022 tracks the packed transport request and response as whole
    # signals. Readiness and requests are independent at the field level.
    result = {
        "dsp_model": {"source": dsp, "sha256": sha(ROOT / dsp)},
        "bram_model": bram_model,
        "uram_model": "tb/sim/uram_functional.sv",
        "fixture_sha256": sha(vectors),
        "configuration": {"A_LAT": 12, "W_LAT": 12, "KV_LAT": 12, "H": 12, "A_TREE_LAT": 1, "D": 4,
                          "DRN_FIFO_DEPTH": 128, "COEF_RD_LAT": 2, "COEF_LAT": 8,
                          "PP_LANE_LAT": 11, "PP_OUT_DEPTH": 32},
    }
    build = simulate("linear-kv", "tb/tests/linear_kv/linear_kv_tb.sv",
                     "tb/tests/linear_kv/linear_kv.cpp", [image, str(vectors), "split"], out,
                     match="PASS QKV T=1 ", build_timeout=1100, run_timeout=360,
                     sources=[dsp, *bram, "tb/sim/uram_functional.sv", *transport_sources(), *datapath_sources(),
                              "tb/sim/weight_buffer_checks.sv"],
                     verilator_args=("--timing", "-Wno-UNOPTFLAT"))
    result["split"] = build
    for scenario, match in (("common", "PASS QKV T=10 "), ("attention", "PASS QK/PV L=512 "),
                            ("error", "PASS DDR abort and reuse of loaded model")):
        run = execute(f"linear-kv-{scenario}", [build["run"][0], image, str(vectors), scenario],
                      out, match=match, timeout=360)
        run["simulation_output"] = (out / f"linear-kv-{scenario}.log").read_text().splitlines()
        result[scenario] = run
    return result
