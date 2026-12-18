from ...sim.case import simulate
from ...sim.unisim import prepare_unisim


def ram(out, _artifact):
    base = "tb/tests/ram"
    rtl = [f"rtl/common/tinyllm_{name}.sv" for name in
           ("pipe", "bram_sdp", "bram_tdp", "bram_rope_bits", "uram_tdp")]
    vendor, evidence = prepare_unisim(out, "URAM288_BASE")
    return {
        "uram_model": evidence,
        **simulate("ram", f"{base}/ram_tb.sv", f"{base}/ram.cpp", [], out,
                   match="PASS RAM", sources=[*vendor, *rtl], verilator_args=("--timing",)),
    }


def ram_functional(out, _artifact):
    base = "tb/tests/ram"
    rtl = [f"rtl/common/tinyllm_{name}.sv" for name in
           ("pipe", "bram_sdp", "bram_tdp", "bram_rope_bits", "uram_tdp")]
    return simulate("ram-functional", f"{base}/ram_tb.sv", f"{base}/ram.cpp", [], out,
                    match="PASS RAM", sources=["tb/sim/unisim.vlt", "tb/sim/unisim_globals.sv",
                                              "tb/sim/uram_functional.sv", *rtl])
