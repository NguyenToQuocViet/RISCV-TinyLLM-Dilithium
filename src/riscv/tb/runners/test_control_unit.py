#------------------------------------------------------------------------------
# Module      : test_control_unit
# Description : Pytest runner for directed control unit leaf tests.
# Author      : Viet Nguyen To Quoc
# Date        : 2026-10-31
#------------------------------------------------------------------------------

from pathlib import Path

import pytest
from cocotb_tools.runner import get_runner


#CORE_PROFILE is fixed at elaboration, so each profile has its own build
@pytest.mark.parametrize("profile", [0, 1], ids=["base", "base_ci"])
def test_control_unit(profile):
    riscv_dir = Path(__file__).resolve().parents[2]
    build_dir = riscv_dir / "tb" / "sim_build" / f"control_unit_p{profile}"
    runner = get_runner("verilator")

    runner.build(
        sources=[
            riscv_dir / "rtl" / "riscv_pkg.sv",
            riscv_dir / "rtl" / "control_unit.sv",
        ],

        hdl_toplevel="control_unit",
        build_dir=build_dir,
        parameters={"CORE_PROFILE": profile},
        timescale=("1ns", "1ps"),
    )

    runner.test(
        hdl_toplevel="control_unit",
        test_module="control_unit_cocotb",
        build_dir=build_dir,
        extra_env={"CORE_PROFILE": str(profile)},
    )
