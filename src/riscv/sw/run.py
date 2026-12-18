#------------------------------------------------------------------------------
# File        : run.py
# Description : Run one prog.hex on core_top (Verilator + cocotb), print the
#               result, exit 0 only on pass.
#               Usage: python run.py build/prog.hex [cycle limit]  (.venv python)
# Author      : Viet Nguyen To Quoc
# Date        : 2026-12-18
#------------------------------------------------------------------------------

import sys
from pathlib import Path

from cocotb_tools.runner import get_runner

SW = Path(__file__).resolve().parent
RISCV = SW.parent
SIM = RISCV / "build" / "sw_sim"    # outside sw/build: make clean keeps the simulator


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit("usage: run.py <prog.hex> [cycle limit]")
    hexf = Path(sys.argv[1]).resolve()
    limit = sys.argv[2] if len(sys.argv) == 3 else "50000"
    if not hexf.exists():
        sys.exit(f"{hexf} not found")
    out = hexf.parent
    result = out / "result.txt"
    result.unlink(missing_ok=True)  # never report an old run
    SIM.mkdir(parents=True, exist_ok=True)

    # 1. RTL -> simulator, skipped when no .sv changed
    sources = [RISCV / f for f in (RISCV / "core_top.f").read_text().split() if f.endswith(".sv")]
    runner = get_runner("verilator")
    runner.build(sources=sources, hdl_toplevel="core_top", build_dir=SIM,
                 build_args=["--public-flat-rw"], timescale=("1ns", "1ps"),
                 log_file=SIM / "build.log")

    # 2. run run_cocotb.py on it
    runner.test(hdl_toplevel="core_top", test_module="run_cocotb", test_dir=SW,
                results_xml=str(SIM / "results.xml"), log_file=out / "sim.log",
                extra_env={"SW_HEX": str(hexf), "SW_LIMIT": limit, "PYTHONDONTWRITEBYTECODE": "1"})

    # 3. report
    if not result.exists():
        sys.exit(f"no result, see {out / 'sim.log'}")
    text = result.read_text()
    print(text, end="")
    sys.exit(0 if text.splitlines()[0].split()[-1] == "pass" else 1)


if __name__ == "__main__":
    main()
