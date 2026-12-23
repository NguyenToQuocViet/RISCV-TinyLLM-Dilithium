"""Run 5F against the scheduler, real core ports and numerical v2.0."""
from ...sim.case import simulate
from ...sim.rtl import core_sources
from ...sim.run import execute
from ...sim.unisim import prepare_unisim
from ..scheduler.cases import WINDOWS
from tools.ddr_image.source import sha


def core_build(out, artifact):
    from .fixture import make_fixtures

    image = out / "ddr/model.bin"
    fixtures = make_fixtures(artifact, image, out)
    bram, bram_model = prepare_unisim(out, "RAMB36E2")
    dsp = "tb/sim/dsp_mac_functional.sv"
    sim = simulate("core_run", "tb/tests/core_run/core_run_tb.sv", "tb/tests/core_run/core_run.cpp",
                   [str(image), "layer", str(fixtures["one"])], out,
                   match="PASS scheduled core campaign", sources=[
                       dsp, *bram, "tb/sim/uram_functional.sv", *core_sources(), WINDOWS,
                       "tb/sim/weight_buffer_checks.sv",
                   ], verilator_args=("--timing", "-Wno-UNOPTFLAT", "-Wno-MULTIDRIVEN", "-CFLAGS", "-O3"),
                   build_timeout=1100, run_timeout=500)
    return {
        "configuration": {"MEM_DW": 512, "MEM_AW": 31, "RD_OUTSTANDING": 8, "WR_OUTSTANDING": 2,
                          "A_TREE_LAT": 1, "DRN_FIFO_DEPTH": 128, "EG_FIFO_DEPTH": 32, "PP_OUT_DEPTH": 32},
        "image_sha256": sha(image),
        "binary_sha256": sha(out / "core_run/obj_dir/sim"),
        "fixtures_sha256": {name: sha(path) for name, path in fixtures.items()},
        "kv_seeds_sha256": {str(path.relative_to(out)): sha(path)
                            for path in sorted(out.glob("*.bin-kv/*.hex"))},
        "bram": bram_model,
        "cohort": {"layer-1": {"cases": ["5F-02"], **sim}},
    }


def damage_image(image, target):
    """Keep the descriptor intact. Change numeric payloads only, without bus errors."""
    import shutil
    import struct

    shutil.copyfile(image, target)
    with target.open("r+b") as stream:
        entries = {}
        stream.seek(64)
        for _ in range(244):
            field, address, _size = struct.unpack("<IQI", stream.read(16))
            entries[field] = address - 65536

        def shift(block, index, value):
            stream.seek(block + 4*index)
            word, = struct.unpack("<I", stream.read(4))
            stream.seek(block + 4*index)
            stream.write(struct.pack("<I", (word & 0x1ffffff) | ((value & 127) << 25)))

        embedding = entries[0xff0a]
        stream.seek(embedding)
        stream.write(bytes(576))  # ID 0, zero sum of squares
        shift(embedding, 144, -64)
        stream.seek(entries[0xff0b] + 4*2241)
        stream.write(bytes(4))  # epsilon
        layer = entries[7]
        stream.seek(layer + 4*5824)
        stream.write(bytes(9*128))
        for i in range(5769, 5781):
            shift(layer, i, -64 if i < 5778 else 63)
        for i in range(6144, 7296):
            shift(layer, i, -64 if i % 2 == 0 else 63)
        for i in (7296, 7297, 7298, 7300):
            shift(layer, i, -64)
        for i in (7299, 7301):
            shift(layer, i, 63)


def core_segments(out, _artifact):
    damaged = out / "damaged.bin"
    damage_image(out / "ddr/model.bin", damaged)
    jobs = [
        ("invalid-numerics", ["5E-11"], "guards", ["one", "damaged"]),
        *[(mode, ["5F-05"], mode, ["one"]) for mode in NEGATIVE],
        ("layer-3", ["5F-02"], "layer", ["three"]),
        ("layer-10", ["5F-02"], "layer", ["ten"]),
        ("append-62", ["5F-03"], "segment", ["prefix"]),
        *[(f"timing-{n}", ["5F-08"], "timing", ["one" if n == 1 else f"length-{n}"])
          for n in (1, 63, 64, 65, 511, 512)],
    ]
    try:
        result = run_jobs(out, jobs)
        result["damaged_sha256"] = sha(damaged)
        return result
    finally:
        damaged.unlink()


def core_run(out, _artifact):
    jobs = [
        ("short-commands", ["5F-04", "5F-05", "5F-06", "5F-07", "5F-09"],
         "short", ["one", "decode", "retry"]),
        ("four-logits", ["5F-04", "5F-05"], "logits", ["four"]),
        ("three-and-append", ["5F-04", "5F-05", "5F-07", "5F-08"], "append", ["three", "append"]),
    ]
    return run_jobs(out, jobs)


NEGATIVE = {
    "wrong-q": "FAIL model.layers.0.self_attn.q_proj.output[0] expected 999",
    "wrong-k": "FAIL model.layers.0.self_attn.k_proj.output[0] expected 999",
    "missing": "FAIL missing k.0[192]",
    "duplicate": "FAIL duplicate or unexpected ram.k.0[192]",
    "overwrite": "FAIL duplicate or unexpected ram.k.0[0]",
}


def run_jobs(out, jobs):
    image = out / "ddr/model.bin"
    binary = out / "core_run/obj_dir/sim"
    acceptance = "PASS"
    cohort = {}
    for label, case_ids, mode, inputs in jobs:
        command = [str(binary), str(image), mode, *(str(out / f"{key}.bin") for key in inputs)]
        log = out / f"{label}.log"
        timeout = 2400 if mode in ("append", "short") else 900
        if mode.startswith("6"):
            timeout = {"6A-03": 7200, "6B-03": 43200, "6D-03": 43200, "6D-04": 7200, "6D-05": 43200}.get(mode, 2400)
        status = execute(command, log, timeout)
        output = log.read_text()
        expected = 1 if mode in NEGATIVE else 0
        message = NEGATIVE.get(mode, "PASS scheduled core campaign")
        passed = status == expected and message in output
        print(f"{label}: exit {status}", flush=True)
        cohort[label] = {"cases": case_ids, "command": command, "exit": status,
                                   "expected_exit": expected, "expected_message": message,
                                   "timeout_s": timeout, "log": str(log), "simulation_output": output.splitlines(),
                                   "acceptance": "PASS" if passed else "FAIL"}
        if not passed:
            acceptance = "FAIL"
    return {"acceptance": acceptance, "cohort": cohort}
