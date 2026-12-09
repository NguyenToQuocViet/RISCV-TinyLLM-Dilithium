#------------------------------------------------------------------------------
# Module      : test_target_router
# Description : Pytest runner for the target router with Verilator.
# Author      : Viet Nguyen To Quoc
# Date        : 2026-12-10
#------------------------------------------------------------------------------

from pathlib import Path
from cocotb_tools.runner import get_runner

def test_target_router():
    riscv_dir = Path(__file__).resolve().parents[2]
    runner = get_runner("verilator")

    runner.build(
        sources=[
            riscv_dir / "rtl" / "riscv_pkg.sv",
            riscv_dir / "rtl" / "target_router.sv",
        ],

        hdl_toplevel="target_router",
        build_dir=riscv_dir / "tb" / "sim_build" / "target_router",
        timescale=("1ns", "1ps"),
    )

    runner.test(
        hdl_toplevel="target_router",
        test_module="target_router_cocotb",
    )
