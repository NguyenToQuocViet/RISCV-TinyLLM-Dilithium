"""Build and run one C++/SystemVerilog testcase with Verilator."""
import argparse
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys


def execute(command, log, timeout):
    print(shlex.join(command), flush=True)
    with log.open("w") as stream:
        stream.write(shlex.join(command) + "\n")
        stream.flush()
        try:
            code = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT,
                                  timeout=timeout, check=False).returncode
        except subprocess.TimeoutExpired:
            code = 124
            stream.write(f"Timeout after {timeout} seconds\n")
        except OSError as error:
            code = 125
            stream.write(f"Could not execute: {error}\n")
        stream.write(f"Exit status {code}\n")
    return code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--top", required=True)
    parser.add_argument("--sv", type=Path, action="append", required=True)
    parser.add_argument("--cpp", type=Path, action="append", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--verilator-arg", action="append", default=[])
    parser.add_argument("--arg", action="append", default=[])
    parser.add_argument("--build-timeout", type=int, default=180)
    parser.add_argument("--run-timeout", type=int, default=120)
    args = parser.parse_args()
    if args.build_timeout < 1 or args.run_timeout < 1:
        parser.error("timeouts must be positive")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    verilator = os.environ.get("VERILATOR", "verilator")
    build = [shutil.which(verilator) or verilator, "--cc", "--exe", "--build", "-j", "1",
             "--assert", "-CFLAGS", "-std=c++17", "--top-module", args.top, "--Mdir", str(out / "obj_dir"), "-o", "sim",
             *args.verilator_arg, *(str(path.resolve()) for path in args.sv + args.cpp)]
    run = [str(out / "obj_dir/sim"), *args.arg]
    build_code = execute(build, out / "build.log", args.build_timeout)
    run_code = None
    if build_code == 0:
        run_code = execute(run, out / "run.log", args.run_timeout)
    else:
        (out / "run.log").unlink(missing_ok=True)
    outcome = {"backend": "Verilator", "top": args.top, "build": build, "run": run,
               "build_timeout_s": args.build_timeout, "run_timeout_s": args.run_timeout,
               "build_exit": build_code, "run_exit": run_code,
               "status": "PASS" if build_code == run_code == 0 else "FAIL"}
    (out / "result.json").write_text(json.dumps(outcome, indent=2) + "\n")
    print(f"{outcome['status']} {args.top} (build={build_code}, run={run_code}) [{out}]")
    return build_code or run_code or 0


if __name__ == "__main__":
    sys.exit(main())
