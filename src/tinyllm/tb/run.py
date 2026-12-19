"""Run TinyLLM verification cases sequentially and record the results."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import subprocess
import sys

import numpy
import safetensors

from tools.ddr_image.source import ARTIFACT, require, sha
from .sim.case import ROOT
from .tests.arithmetic import cases as arithmetic
from .tests.argmax import cases as argmax
from .tests.attention import cases as attention
from .tests.core_interface import cases as core_interface
from .tests.core_run import cases as core_run, stage6
from .tests.ddr_image import cases as ddr_image
from .tests.ddr_port import cases as ddr_port
from .tests.execution import cases as execution
from .tests.dma_bus import cases as dma_bus
from .tests.fifo import cases as fifo
from .tests.linear_kv import cases as linear_kv
from .tests.matmul import cases as matmul
from .tests.pe import cases as pe
from .tests.performance import cases as performance
from .tests.postprocess import cases as postprocess
from .tests.ram import cases as ram
from .tests.residual_ffn import cases as residual_ffn
from .tests.rmsnorm import cases as rmsnorm
from .tests.rope import cases as rope
from .tests.scheduler import cases as scheduler
from .tests.sim_runner import cases as sim_runner
from .tests.transport import cases as transport

# A case entry names the test and, when needed, the case that prepares its input.
CASES = {
    "sim-runner": (sim_runner.pipe, None),
    "ddr-image-roundtrip": (ddr_image.roundtrip, None),
    "ddr-image-rejection": (ddr_image.rejection, "ddr-image-roundtrip"),
    "ddr-read-write": (ddr_port.read_write, "ddr-image-roundtrip"),
    "ddr-stalls-error": (ddr_port.stalls_error, "ddr-image-roundtrip"),
    "core-interface": (core_interface.interface, None),
    "arithmetic": (arithmetic.arithmetic, None),
    "pe": (pe.pe, None),
    "matmul": (matmul.matmul, None),
    "postprocess": (postprocess.postprocess, None),
    "linear-kv": (linear_kv.linear_kv, "ddr-image-roundtrip"),
    "execution": (execution.execution, "ddr-image-roundtrip"),
    "scheduler": (scheduler.scheduler, None),
    "core-build": (core_run.core_build, "ddr-image-roundtrip"),
    "core-segments": (core_run.core_segments, "core-build"),
    "core-run": (core_run.core_run, "core-build"),
    "core-6a-short": (stage6.short, "core-build"),
    "core-6a-split": (stage6.split, "core-build"),
    "core-6b-generate": (stage6.generate, "core-build"),
    "core-6ab-context": (stage6.context, "core-build"),
    "core-6c-recovery": (stage6.recover, "core-build"),
    "core-6d-calibrate": (stage6.calibrate, "core-build"),
    "core-6d-decode-short": (stage6.decode_short, "core-build"),
    "core-6d-decode-long": (stage6.decode_long, "core-build"),
    "core-6d-options": (stage6.options, "core-build"),
    "core-6d-prefill": (stage6.prefill_measure, "core-build"),
    "attention": (attention.attention, None),
    "argmax": (argmax.argmax, None),
    "rope": (rope.rope, "ddr-image-roundtrip"),
    "rmsnorm": (rmsnorm.rmsnorm, "ddr-image-roundtrip"),
    "residual-ffn": (residual_ffn.residual_ffn, "ddr-image-roundtrip"),
    "ram": (ram.ram, None),
    "ram-functional": (ram.ram_functional, None),
    "fifo": (fifo.fifo, None),
    "dma-bus": (dma_bus.bus, None),
    "performance": (performance.performance, None),
    "transport": (transport.transport, "ddr-image-roundtrip"),
}


def fingerprints():
    root_files = sorted((ROOT / "tb").glob("*.py"))
    rtl_files = sorted((ROOT / "rtl").rglob("*.sv"))
    support_files = [path for folder in ("tb/sim", "tb/tests", "tb/golden", "tools/ddr_image")
                     for path in sorted((ROOT / folder).rglob("*"))
                     if path.suffix in (".py", ".cpp", ".hpp", ".sv", ".tcl", ".vlt", ".xdc")]
    return {str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in root_files + rtl_files + support_files}


def reuse_core_build(record, results, out, source_sha256, artifact):
    prepared = json.loads(record.read_text())
    build = prepared["cases"]["core-build"]
    image = prepared["cases"]["ddr-image-roundtrip"]
    require(build["acceptance"] == image["acceptance"] == "PASS", "prepared core or image failed")
    require(prepared["source_sha256"] == source_sha256, "prepared core source fingerprints differ")
    require(prepared["artifact"] == str(artifact), "prepared model artifact differs")
    directory = Path(prepared["output_directory"])
    files = {
        "core_run/obj_dir/sim": build["binary_sha256"],
        "ddr/model.bin": build["image_sha256"],
        **{name + ".bin": value for name, value in build["fixtures_sha256"].items()},
        **build["kv_seeds_sha256"],
    }
    for name, expected in files.items():
        source = (directory / name).resolve()
        require(sha(source) == expected, f"prepared core input changed: {source}")
        destination = out / name
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.symlink_to(source)
    (out / "ddr/model.bin.json").symlink_to((directory / "ddr/model.bin.json").resolve())
    for name, case in (("ddr-image-roundtrip", image), ("core-build", build)):
        results[name] = {**case, "reused_from": str(record)}


def run_case(name, results, out, artifact):
    if name in results:
        return
    test, dependency = CASES[name]
    if dependency:
        run_case(dependency, results, out, artifact)
        if results[dependency]["acceptance"] != "PASS":
            results[name] = {"acceptance": "BLOCKED", "dependency": dependency}
            return
    try:
        results[name] = {"acceptance": "PASS", **test(out, artifact)}
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        results[name] = {"acceptance": "FAIL", "diagnostic": str(error)}
    print(f"{name}: {results[name]['acceptance']}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=CASES, action="append",
                        help="select a testcase (repeatable); default: all")
    parser.add_argument("--artifact", type=Path, default=ARTIFACT)
    parser.add_argument("--out", type=Path, help="new output directory")
    parser.add_argument("--reuse-core-build", type=Path, metavar="RESULTS_JSON",
                        help="share verified core executable, DDR image and fixtures")
    args = parser.parse_args()
    now = datetime.now(timezone.utc)
    run_id = now.strftime("%Y%m%dT%H%M%SZ")
    out = (args.out or ROOT / "tb/out/compute-core").absolute()
    if args.out is None and out.exists():
        archive = out.parent / "archive" / run_id
        archive.parent.mkdir(parents=True, exist_ok=True)
        out.rename(archive)
    out.mkdir(parents=True)
    cases = args.case or list(CASES)
    artifact = args.artifact.resolve()
    results = {}
    report = {
        "run_utc": now.isoformat(timespec="seconds"),
        "invocation": {"cwd": str(Path.cwd()), "command": [sys.executable, "-m", "tb.run", *sys.argv[1:]]},
        "output_directory": str(out),
        "artifact": str(artifact),
        "selected_cases": cases,
        "environment": {name: os.environ[name] for name in
                        ("VERILATOR", "VERILATOR_ROOT", "VERILATOR_BIN", "MAKEFLAGS", "XILINX_VIVADO")
                        if name in os.environ},
        "source_sha256": fingerprints(),
        "cases": results,
    }
    try:
        report["git_head"] = subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        report["tools"] = {"python": platform.python_version(), "numpy": numpy.__version__,
                           "safetensors": safetensors.__version__}
        if args.reuse_core_build:
            reuse_core_build(args.reuse_core_build.resolve(), results, out, report["source_sha256"], artifact)
        for name in cases:
            run_case(name, results, out, artifact)
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        report["diagnostic"] = str(error)
        print(f"FAIL: {error}", file=sys.stderr)

    passed = bool(results) and "diagnostic" not in report and all(
        r["acceptance"] == "PASS" for r in results.values())
    report["status"] = "PASS" if passed else "FAIL"
    record = out / "results.json"
    record.write_text(json.dumps(report, indent=2) + "\n")
    print(f"{report['status']} [{record}]")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
