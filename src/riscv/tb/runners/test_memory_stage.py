#------------------------------------------------------------------------------
# Module      : test_memory_stage
# Description : Pytest runner for directed MEM composition tests.
# Author      : Viet Nguyen To Quoc
# Date        : 2026-10-24
#------------------------------------------------------------------------------

from pathlib import Path

import pytest
from cocotb_tools.runner import get_runner

#CORE_PROFILE is fixed at elaboration, so each profile has its own build
@pytest.mark.parametrize("profile", [0, 1], ids=["base", "base_ci"])
def test_memory_stage(profile):
    riscv_dir = Path(__file__).resolve().parents[2]
    build_dir = riscv_dir / "tb" / "sim_build" / f"memory_stage_p{profile}"
    runner = get_runner("verilator")

    runner.build(
        sources=[
            riscv_dir / "rtl" / "riscv_pkg.sv",
            riscv_dir / "rtl" / "request_formatter.sv",
            riscv_dir / "rtl" / "data_obi_controller.sv",
            riscv_dir / "rtl" / "load_formatter.sv",
            riscv_dir / "rtl" / "target_router.sv",
            riscv_dir / "rtl" / "memory_stage.sv",
        ],

        hdl_toplevel="memory_stage",
        build_dir=build_dir,
        parameters={"CORE_PROFILE": profile},
        timescale=("1ns", "1ps"),
    )
    runner.test(
        hdl_toplevel="memory_stage",
        test_module="memory_stage_cocotb",
        build_dir=build_dir,
        extra_env={"CORE_PROFILE": str(profile)},
    )
