"""Run a test command and check its expected exit status and diagnostic."""
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
PYTHON = sys.executable


def require(condition, message):
    if not condition:
        raise ValueError(message)


def execute(name, command, out, expected=0, match=None, timeout=360):
    result = subprocess.run(command, cwd=ROOT, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=timeout, check=False)
    log = out / (name + ".log")
    log.write_text(result.stdout)
    print(f"{name}: exit {result.returncode}", flush=True)
    require(result.returncode == expected and (match is None or match in result.stdout),
            f"{name}: expected exit {expected} and message {match!r}. See {log}")
    return {"command": command, "exit": result.returncode, "timeout_s": timeout, "log": str(log)}


def simulate(name, sv, cpp, args, out, expected_run=0, match=None, *, sources=(),
             verilator_args=(), build_timeout=180, run_timeout=120):
    directory = out / name
    command = [PYTHON, "tb/sim/run.py", "--top", Path(sv).stem, "--cpp", cpp,
               "--out", str(directory), "--build-timeout", str(build_timeout),
               "--run-timeout", str(run_timeout)]
    for source in (*sources, sv):
        command.extend(("--sv", source))
    command.extend(f"--verilator-arg={arg}" for arg in verilator_args)
    command.extend(f"--arg={arg}" for arg in args)
    result = execute(name, command, out, expected=expected_run % 256,
                     timeout=build_timeout+run_timeout+20)
    status = json.loads((directory / "result.json").read_text())
    log = (directory / "run.log").read_text()
    require(status["build_exit"] == 0 and status["run_exit"] == expected_run
            and (match is None or match in log), f"{name}: unexpected build or simulation result")
    result.update(status)
    result["build_log"] = str(directory / "build.log")
    result["run_log"] = str(directory / "run.log")
    result["tools"] = {
        "verilator": subprocess.check_output(
            [os.environ.get("VERILATOR", "verilator"), "--version"], text=True).strip(),
        "g++": subprocess.check_output(["g++", "--version"], text=True).splitlines()[0],
    }
    result["simulation_output"] = log.splitlines()[1:-1]
    return result
