"""Control scheduler handshakes and check completion-window assertions."""
import subprocess

from ...sim.case import simulate

RTL = ["rtl/tinyllm_pkg.sv", "rtl/control/tinyllm_scheduler.sv"]
WINDOWS = "tb/tests/scheduler/windows.sv"


def scheduler(out, _artifact):
    result = simulate("scheduler", "tb/tests/scheduler/scheduler_tb.sv",
                      "tb/tests/scheduler/scheduler.cpp", [], out,
                      match="PASS scheduler campaign", sources=[*RTL, WINDOWS])
    result["negative"] = {}
    for fault, message in (("outside", "completion outside window"),
                           ("duplicate", "duplicate completion"),
                           ("reopen", "reopened completion window")):
        command = [result["run"][0], fault]
        log = out / f"scheduler-{fault}.log"
        run = subprocess.run(command, cwd=out, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                             text=True, timeout=30, check=False)
        log.write_text(run.stdout)
        passed = run.returncode == -6 and message in run.stdout
        result["negative"][fault] = {"command": command, "cwd": str(out), "exit": run.returncode,
                                     "expected_exit": -6, "diagnostic": run.stdout.strip(),
                                     "log": str(log), "timeout_s": 30,
                                     "acceptance": "PASS" if passed else "FAIL"}
        if not passed:
            result["acceptance"] = "FAIL"
    return result
