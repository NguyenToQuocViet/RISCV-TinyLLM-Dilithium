"""Verify the primitives and pin configuration in the 5B-06 Vivado netlists."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import sys

from ...sim.case import require

BRAM_WIDTHS = {
    "tinyllm_bram_sdp": (72, 0, 0, 72),
    "tinyllm_bram_tdp": (36, 36, 36, 36),
    "tinyllm_bram_rope_bits": (36, 2, 36, 2),
}
TOPS = ("tinyllm_uram_tdp", "tinyllm_pe", *BRAM_WIDTHS)
PRIMITIVE = re.compile(
    r"^\s*(DSP48E2|RAMB(?:18|36)E2|URAM288(?:_BASE)?)\s*#\(\s*"
    r"(.*?)\)\s+(\S+)\s+\((.*?)\);", re.M | re.S
)
ATTR = re.compile(r"\.(\w+)\(([^()]*)\)")


def connections(expr):
    return expr.strip("{}").split(",")


def constant_pins(expr, value):
    return all(re.fullmatch(r"\d+'[bh]" + value + "+", pin) for pin in connections(expr))


def one_primitive(netlist):
    cells = PRIMITIVE.findall(netlist.read_text())
    require(len(cells) == 1, f"{netlist.name}: expected exactly one primitive, got "
            f"{[cell[0] for cell in cells]}")
    kind, params, cell, pins = cells[0]
    return kind, cell, dict(ATTR.findall(params)), dict(ATTR.findall(pins))


def expect_params(actual, expected):
    for name, value in expected.items():
        require(actual.get(name) == str(value), f"{name}: expected {value}, got {actual.get(name)}")


def pe(kind, params, pins):
    require(kind == "DSP48E2", f"expected DSP48E2, got {kind}")
    expected = dict(AREG=1, ACASCREG=1, BREG=1, BCASCREG=1, MREG=1, PREG=1, OPMODEREG=1,
                    ADREG=0, CREG=0, DREG=0, INMODEREG=0, ALUMODEREG=0,
                    CARRYINREG=0, CARRYINSELREG=0, A_INPUT='"DIRECT"', B_INPUT='"DIRECT"',
                    USE_MULT='"MULTIPLY"', USE_SIMD='"ONE48"')
    expect_params(params, expected)
    controls = ("CEA2", "CEB2", "CEM", "CECTRL")
    require(pins["CLK"] == "clk" and len({pins[pin] for pin in controls}) == 1
            and not constant_pins(pins["CEA2"], "0") and not constant_pins(pins["CEP"], "0"),
            "DSP clock and enables")
    for name in ("A", "B"):
        signal, width, extend = ("weight", 8, 22) if name == "A" else ("activation", 12, 6)
        require(connections(pins[name]) == [f"{signal}[{width-1}]"] * extend + [signal],
                f"DSP {name} sign extension")
    opmode = connections(pins["OPMODE"])
    require(len(opmode) == 9 and all(opmode[i] == "1'b0" for i in (0, 1, 2, 4, 5, 7))
            and opmode[6] == opmode[8] and opmode[6] not in ("1'b0", "1'b1")
            and not constant_pins(opmode[3], "0"), "DSP OPMODE routing")
    zero_pins = ("ACIN", "BCIN", "PCIN", "C", "D", "ALUMODE", "INMODE", "CARRYIN",
                 "CARRYINSEL", "CARRYCASCIN", "MULTSIGNIN", "CEA1", "CEB1", "CEAD",
                 "CEC", "CED", "CEALUMODE", "CECARRYIN", "CEINMODE")
    zero_pins += tuple(name for name in pins if name.startswith("RST"))
    require(all(constant_pins(pins[name], "0") for name in zero_pins),
            "DSP cascade, carry, mode and reset ties")
    return {"parameters": expected, "pins": {name: pins[name] for name in
            (*controls, "CEP", "A", "B", "OPMODE", "P", *zero_pins)}}


def bram(top, kind, params, pins):
    require(kind == "RAMB36E2", f"expected RAMB36E2, got {kind}")
    expected = dict(zip(("READ_WIDTH_A", "READ_WIDTH_B", "WRITE_WIDTH_A", "WRITE_WIDTH_B"),
                        BRAM_WIDTHS[top]))
    expected.update(DOA_REG=0, DOB_REG=0, EN_ECC_READ='"FALSE"', EN_ECC_WRITE='"FALSE"')
    expect_params(params, expected)
    expect_params(pins, {"CLKARDCLK": "clk", "CLKBWRCLK": "clk"})
    mapping = {"tinyllm_bram_sdp": ("rd_addr", "wr_addr"),
               "tinyllm_bram_tdp": ("addr[0]", "addr[1]"),
               "tinyllm_bram_rope_bits": ("wr_addr", "rd_addr")}
    address_a, address_b = mapping[top]
    require(address_a in pins["ADDRARDADDR"] and address_b in pins["ADDRBWRADDR"]
            and not constant_pins(pins["ENARDEN"], "0")
            and not constant_pins(pins["ENBWREN"], "0"), "BRAM port address and enable wiring")
    write_counts = {"tinyllm_bram_sdp": (0, 8), "tinyllm_bram_tdp": (4, 4),
                    "tinyllm_bram_rope_bits": (4, 0)}
    for pin, n_writes in zip(("WEA", "WEBWE"), write_counts[top]):
        active = [net for net in connections(pins[pin]) if not constant_pins(net, "0")]
        require(len(active) == n_writes and len(set(active)) <= 1, f"BRAM full-word enable {pin}")

    if top == "tinyllm_bram_sdp":
        expect_params(pins, {"DINPADINP": "wr_data[67:64]", "DINPBDINP": "wr_data[71:68]",
                             "DOUTPADOUTP": "out_data[67:64]", "DOUTPBDOUTP": "out_data[71:68]"})
    elif top == "tinyllm_bram_tdp":
        expect_params(pins, {r"DINPADINP": r"\wr_data[0] [35:32]",
                             r"DINPBDINP": r"\wr_data[1] [35:32]",
                             r"DOUTPADOUTP": r"\out_data[0] [35:32]",
                             r"DOUTPBDOUTP": r"\out_data[1] [35:32]"})
    else:
        require(pins["DINADIN"] == "wr_data" and "out_data" in pins["DOUTBDOUT"]
                and constant_pins(pins["DINPADINP"], "0"), "RoPE BRAM data routing")
    return {"parameters": expected, "pins": {name: pins[name] for name in
            ("ADDRARDADDR", "ADDRBWRADDR", "ENARDEN", "ENBWREN", "WEA", "WEBWE",
             "DINADIN", "DINBDIN", "DINPADINP", "DINPBDINP",
             "DOUTADOUT", "DOUTBDOUT", "DOUTPADOUTP", "DOUTPBDOUTP")}}


def uram(kind, params, pins):
    require(kind in ("URAM288", "URAM288_BASE"), f"expected URAM288, got {kind}")
    expected = {f"BWE_MODE_{port}": '"PARITY_INDEPENDENT"' for port in "AB"}
    expected.update({f"{attr}_{port}": '"FALSE"' for port in "AB"
                     for attr in ("EN_ECC_RD", "EN_ECC_WR", "IREG_PRE", "OREG")})
    expect_params(params, expected)
    expect_params(pins, {"CLK": "clk"})
    for index, port in enumerate("AB"):
        mask = connections(pins[f"BWE_{port}"])
        require(mask == ["1'b0", rf"\wr_mask[{index}] "], f"URAM {port} byte-enable mapping")
        for pin, zeroes, signal in (("ADDR", 11, "addr"), ("DIN", 8, "wr_data")):
            require(connections(pins[f"{pin}_{port}"]) == ["1'b0"] * zeroes + [rf"\{signal}[{index}] "],
                    f"URAM {port} {pin} wiring")
        require(pins[f"RDB_WR_{port}"] == f"wr[{index}]" and
                not constant_pins(pins[f"EN_{port}"], "0") and
                not constant_pins(pins[f"EN_{port}"], "1") and
                rf"\out_data[{index}]" in pins[f"DOUT_{port}"], f"URAM {port} read/write wiring")
    return {"parameters": expected, "pins": {name: pins[name] for name in
            ("BWE_A", "BWE_B", "RDB_WR_A", "RDB_WR_B", "EN_A", "EN_B",
             "ADDR_A", "ADDR_B", "DIN_A", "DIN_B", "DOUT_A", "DOUT_B")}}


def verify(directory, part):
    results = {}
    for top in TOPS:
        try:
            netlist = directory / f"{top}.netlist.v"
            utilization = directory / f"{top}.utilization.rpt"
            ram = directory / f"{top}.ram.rpt"
            kind, cell, params, pins = one_primitive(netlist)
            resource = utilization.read_text()
            require(part in resource and kind.removesuffix("_BASE") in resource,
                    f"{top}: part or primitive missing from utilization report")
            if top in BRAM_WIDTHS or top == "tinyllm_uram_tdp":
                summary = ram.read_text()
                require(kind in summary, f"{top}: primitive missing from RAM utilization")
                if top == "tinyllm_uram_tdp":
                    require("A:A:4096x64" in summary and "B:B:4096x64" in summary
                            and summary.count("Read / Write") >= 2, "URAM TDP geometry")
            if top == "tinyllm_pe":
                checks = pe(kind, params, pins)
            elif top == "tinyllm_uram_tdp":
                checks = uram(kind, params, pins)
            else:
                checks = bram(top, kind, params, pins)
            outputs = [file for file in (netlist, utilization, ram) if file.exists()]
            results[top] = {"status": "PASS", "primitive": kind, "cell": cell, **checks,
                            "outputs_sha256": {file.name: hashlib.sha256(file.read_bytes()).hexdigest()
                                               for file in outputs}}
        except (OSError, KeyError, ValueError) as error:
            results[top] = {"status": "FAIL", "diagnostic": str(error)}
        print(f"{top}: {results[top]['status']}", flush=True)
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path)
    parser.add_argument("--part", default="xcu200-fsgd2104-2-e")
    args = parser.parse_args()
    results = verify(args.reports, args.part)
    passed = all(result["status"] == "PASS" for result in results.values())
    (args.reports / "mapping.json").write_text(json.dumps(
        {"part": args.part, "status": "PASS" if passed else "FAIL", "tops": results}, indent=2) + "\n")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
