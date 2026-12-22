from ...sim.case import execute, simulate
from ...sim.rtl import transport_sources
from ...sim.unisim import prepare_unisim


def transport(out, _artifact):
    base = "tb/tests/transport"
    bram_vendor, bram_evidence = prepare_unisim(out, "RAMB36E2")
    image = str(out / "ddr/model.bin")
    sources = [*bram_vendor, "tb/sim/uram_functional.sv", *transport_sources()]
    common = dict(sources=sources, build_timeout=480)
    smoke = simulate("transport", f"{base}/transport_tb.sv", f"{base}/transport.cpp",
                     [image, "smoke"], out, match="PASS transport smoke",
                     verilator_args=("--timing",), **common)
    result = {
        "uram_model": "tb/sim/uram_functional.sv",
        "bram_model": bram_evidence,
        "reset_smoke": smoke,
    }
    for scenario in ("commands", "storage", "decode"):
        result[scenario] = run_variant(out, smoke, image, scenario, 1200)

    # Prefill exercises the complete DDR schedule with the activation
    # and KV stimulus ports tied low in this testbench configuration.
    prefill = simulate("transport-prefill", f"{base}/transport_tb.sv", f"{base}/transport.cpp",
                       [image, "smoke"], out, match="PASS transport smoke",
                       verilator_args=("--timing", "-GLOCAL_MEMORY=0"), **common)
    result["prefill_build"] = prefill
    for scenario in ("prefill-3", "prefill-4", "prefill-10"):
        result[scenario] = run_variant(out, prefill, image, scenario, 1200)
    return result


def run_variant(out, build, image, scenario, timeout):
    name = f"transport-{scenario}"
    result = execute(name, [build["run"][0], image, scenario], out,
                     match=f"PASS transport {scenario}", timeout=timeout)
    result["simulation_output"] = (out / f"{name}.log").read_text().splitlines()
    return result
