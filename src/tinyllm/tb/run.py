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

from tools.ddr_image.source import ARTIFACT
from .sim.case import ROOT
from .tests.ddr_image import cases as ddr_image
from .tests.ddr_port import cases as ddr_port
from .tests.sim_runner import cases as sim_runner

# A case entry names the test and, when needed, the case that prepares its input.
CASES = {
    "sim-runner": (sim_runner.pipe, None),
    "ddr-image-roundtrip": (ddr_image.roundtrip, None),
    "ddr-image-rejection": (ddr_image.rejection, "ddr-image-roundtrip"),
    "ddr-read-write": (ddr_port.read_write, "ddr-image-roundtrip"),
    "ddr-stalls-error": (ddr_port.stalls_error, "ddr-image-roundtrip"),
}


def fingerprints():
    return {
        str(path.relative_to(ROOT)): hashlib.sha256(path.read_bytes()).hexdigest()
        for folder in ("tb", "tb/sim", "tb/tests", "tools/ddr_image")
        for path in sorted((ROOT / folder).iterdir() if folder == "tb"
                           else (ROOT / folder).rglob("*"))
        if path.suffix in (".py", ".cpp", ".hpp", ".sv")
    }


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
    results = {}
    report = {
        "run_utc": now.isoformat(timespec="seconds"),
        "invocation": {"cwd": str(Path.cwd()), "command": [sys.executable, "-m", "tb.run", *sys.argv[1:]]},
        "output_directory": str(out),
        "selected_cases": cases,
        "environment": {name: os.environ[name] for name in
                        ("VERILATOR", "VERILATOR_ROOT", "VERILATOR_BIN", "MAKEFLAGS")
                        if name in os.environ},
        "source_sha256": fingerprints(),
        "cases": results,
    }
    try:
        report["git_head"] = subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        report["tools"] = {"python": platform.python_version(), "numpy": numpy.__version__,
                           "safetensors": safetensors.__version__}
        for name in cases:
            run_case(name, results, out, args.artifact.resolve())
    except (OSError, subprocess.SubprocessError) as error:
        report["diagnostic"] = str(error)
        print(f"FAIL: {error}", file=sys.stderr)

    passed = bool(results) and all(r["acceptance"] == "PASS" for r in results.values())
    report["status"] = "PASS" if passed else "FAIL"
    record = out / "results.json"
    record.write_text(json.dumps(report, indent=2) + "\n")
    print(f"{report['status']} [{record}]")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
