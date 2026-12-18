from ...sim.case import simulate

ARITH = [
    f"rtl/common/tinyllm_{name}.sv" for name in
    ("pipe", "rshift_rne", "sat", "requant_datapath", "requant", "requant_fixed")
]


def arithmetic(out, _artifact):
    base = "tb/tests/arithmetic"
    return simulate("arithmetic", f"{base}/arithmetic_tb.sv", f"{base}/arithmetic.cpp",
                    [], out, match="PASS arithmetic", sources=ARITH)
