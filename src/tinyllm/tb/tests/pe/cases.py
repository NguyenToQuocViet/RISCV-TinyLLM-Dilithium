import signal

from ...sim.case import simulate
from ...sim.unisim import prepare_unisim


def pe(out, _artifact):
    base = "tb/tests/pe"
    vendor, evidence = prepare_unisim(out, "DSP48E2")
    args = f"{base}/pe_tb.sv", f"{base}/pe.cpp"
    sources = [*vendor, "rtl/matmul/tinyllm_pe.sv"]
    options = {"sources": sources, "verilator_args": ("--timing",)}
    return {
        "dsp_model": evidence,
        "normal": simulate("pe-normal", *args, ["normal"], out, match="PASS PE", **options),
        "functional_mac": simulate("pe-functional-mac", *args, ["normal"], out, match="PASS PE",
                                   sources=["tb/sim/dsp_mac_functional.sv", "tb/sim/unisim_globals.sv",
                                            "rtl/matmul/tinyllm_pe.sv"]),
        "overflow": simulate("pe-overflow", *args, ["overflow"], out, expected_run=-signal.SIGABRT,
                             match="PE accumulator exceeds S30", **options),
    }
