"""Control scheduler handshakes and check completion-window assertions."""
import subprocess

from ...sim.case import ROOT, require, simulate

RTL = ["rtl/tinyllm_pkg.sv", "rtl/control/tinyllm_scheduler.sv"]
WINDOWS = "tb/tests/scheduler/windows.sv"


def scheduler(out, _artifact):
    result = simulate("scheduler", "tb/tests/scheduler/scheduler_tb.sv",
                      "tb/tests/scheduler/scheduler.cpp", [], out,
                      match="PASS scheduler campaign", sources=[*RTL, WINDOWS])
    # L_MAX is a constant of the package, so this build uses a patched copy of it.
    package = (ROOT / RTL[0]).read_text()
    odd = out / "scheduler_l500_pkg.sv"
    odd.write_text(package.replace("localparam int L_MAX = 512;", "localparam int L_MAX = 500;"))
    require(odd.read_text() != package, "L_MAX definition not found in the package")
    result["l_max_500"] = simulate("scheduler-l500", "tb/tests/scheduler/scheduler_tb.sv",
                                   "tb/tests/scheduler/scheduler.cpp", [], out,
                                   match="PASS scheduler campaign",
                                   sources=[str(odd), *RTL[1:], WINDOWS])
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
