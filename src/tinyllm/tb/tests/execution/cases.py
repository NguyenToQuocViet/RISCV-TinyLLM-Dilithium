from ...sim.case import ROOT, execute, simulate
from ...sim.rtl import transport_sources, datapath_sources
from ...sim.unisim import prepare_unisim
from tools.ddr_image.source import sha

CASE_DIR = "tb/tests/execution"


def execution(out, artifact):
    from .fixture import make_fixture

    image = str(out / "ddr/model.bin")
    split, common = out / "execution-split.bin", out / "execution-common.bin"
    make_fixture(artifact, split, 1)
    make_fixture(artifact, common, 10)
    retry = out / "execution-retry.bin"
    make_fixture(artifact, retry, 1, first_id=6)
    prefixes = [(4,62), (1,510), (1,511)]
    prefix_fixtures = [out / f"execution-prefix-{previous}.bin" for _, previous in prefixes]
    for path, (count, previous) in zip(prefix_fixtures, prefixes):
        make_fixture(artifact, path, count, previous)
    bram, bram_model = prepare_unisim(out, "RAMB36E2")
    dsp = "tb/sim/dsp_mac_functional.sv"
    result = {
        "configuration": {"A_LAT": 12, "B_LAT": 12, "W_LAT": 12, "KV_LAT": 12, "A_TREE_LAT": 1,
                          "DRN_FIFO_DEPTH": 128, "COEF_RD_LAT": 2, "COEF_LAT": 8,
                          "PP_LANE_LAT": 11, "PP_OUT_DEPTH": 32, "EG_FIFO_DEPTH": 32},
        "bram_model": bram_model,
        "dsp_model": {"source": dsp, "sha256": sha(ROOT / dsp)},
        "uram_model": "tb/sim/uram_functional.sv",
        "fixtures": {str(path): sha(path) for path in (split, common, retry, *prefix_fixtures)},
    }
    build = simulate("execution", f"{CASE_DIR}/execution_tb.sv", f"{CASE_DIR}/execution.cpp",
                     [image, str(common), "off"], out, match="PASS execution campaign",
                     build_timeout=1100, run_timeout=360,
                     sources=[dsp, *bram, "tb/sim/uram_functional.sv", *transport_sources(), *datapath_sources(),
                              "tb/sim/weight_buffer_checks.sv"],
                     verilator_args=("--timing", "-Wno-UNOPTFLAT"))
    result["common"] = build
    for path, (_, previous) in zip(prefix_fixtures, prefixes):
        label = f"append-{previous}"
        name = f"execution-{label}"
        run = execute(name, [build["run"][0], image, str(path), "prefix"], out,
                      timeout=360, match="PASS execution campaign")
        run["simulation_output"] = (out / f"{name}.log").read_text().splitlines()
        result[label] = run
    label = "append-rope-fault"
    run = execute(label, [build["run"][0], image, str(prefix_fixtures[0]), "rope-fault"],
                  out, timeout=360, match="PASS execution campaign")
    run["simulation_output"] = (out / f"{label}.log").read_text().splitlines()
    result[label] = run
    for label, write in (("split-head-fault", "fault"), ("split-head-off", "off"),
                         ("split-head-logits", "logits")):
        command = [build["run"][0], image, str(split), write]
        if write == "fault":
            command.append(str(retry))
        run = execute(label, command, out,
                      timeout=360, match="PASS execution campaign")
        run["simulation_output"] = (out / f"{label}.log").read_text().splitlines()
        result[label] = run
    return result
