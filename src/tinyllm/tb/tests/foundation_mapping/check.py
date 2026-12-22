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
    r"^\s*(DSP48E2|RAMB(?:18|36)E2|URAM288)\s*#\(\s*"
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
    require([pins[pin] for pin in ("CLK", *controls, "CEP")] ==
            ["clk", "load", "load", "acc", "1'b1", "update"], "DSP clock and enables")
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


def verilog_int(text):
    return int(text.split("'h")[1], 16)


def uram_block(params, pins, blocks):
    """Check one block of a depth cascade; return its position and whether it registers the cascade."""
    index = verilog_int(params["SELF_ADDR_A"])
    select_bits = (blocks - 1).bit_length()
    order = ("NONE" if blocks == 1 else "FIRST" if index == 0 else
             "LAST" if index == blocks - 1 else "MIDDLE")
    require(index < blocks and params["REG_CAS_A"] == params["REG_CAS_B"], "URAM cascade position")
    for port in "AB":
        expect_params(params, {f"BWE_MODE_{port}": '"PARITY_INDEPENDENT"', f"IREG_PRE_{port}": '"FALSE"',
                               f"EN_ECC_RD_{port}": '"FALSE"', f"EN_ECC_WR_{port}": '"FALSE"',
                               f"OREG_{port}": '"FALSE"' if blocks == 1 else '"TRUE"',
                               f"CASCADE_ORDER_{port}": f'"{order}"',
                               f"SELF_ADDR_{port}": params["SELF_ADDR_A"]})
        require(verilog_int(params[f"SELF_MASK_{port}"]) == 0x7ff >> select_bits << select_bits,
                "URAM block select mask")
        fabric = [pins[f"{pin}_{port}"] for pin in ("EN", "RDB_WR", "BWE", "ADDR", "DIN")]
        cascade = pins[f"CAS_IN_EN_{port}"]
        if index == 0:
            require(not any(constant_pins(fabric[0], bit) for bit in "01"), f"URAM port {port} enable")
        else:
            require(all(constant_pins(pin, "0") for pin in fabric)
                    and not any(constant_pins(cascade, bit) for bit in "01"),
                    f"URAM port {port} request must come from the cascade")
    return index, params["REG_CAS_A"] == '"TRUE"'


def uram_ports(pins, blocks):
    """Check the fabric ports of a bank: A reads, B writes eight bytes; return the use of port B."""
    zeroes = 11 - (blocks - 1).bit_length()
    require(all(connections(pins[f"ADDR_{port}"])[:zeroes] == ["1'b0"] * zeroes for port in "AB"),
            "URAM depth or address selection")
    require(constant_pins(pins["BWE_A"], "0") and constant_pins(pins["RDB_WR_A"], "0"),
            "URAM port A configured for reads")
    require(connections(pins["BWE_B"])[0] == "1'b0" and not constant_pins(pins["BWE_B"], "0"),
            "URAM byte enables or parity bit")
    require(not constant_pins(pins["RDB_WR_B"], "0"), "URAM port B cannot write")
    return "write_only" if constant_pins(pins["RDB_WR_B"], "1") else "read_write"


def uram(kind, params, pins):
    require(kind == "URAM288", f"expected URAM288, got {kind}")
    uram_block(params, pins, 1)
    expect_params(pins, {"CLK": "clk"})
    for index, port in enumerate("AB"):
        for pin, zeroes, signal in (("BWE", 1, "wr_mask"), ("ADDR", 0, "addr"), ("DIN", 8, "wr_data")):
            require(connections(pins[f"{pin}_{port}"]) == ["1'b0"] * zeroes + [rf"\{signal}[{index}] "],
                    f"URAM {port} {pin} wiring")
        require(pins[f"RDB_WR_{port}"] == f"wr[{index}]" and pins[f"EN_{port}"] == f"en[{index}]"
                and rf"\out_data[{index}]" in pins[f"DOUT_{port}"], f"URAM {port} read/write wiring")
    return {"parameters": {name: params[name] for name in
                           ("CASCADE_ORDER_A", "CASCADE_ORDER_B", "OREG_A", "OREG_B",
                            "BWE_MODE_A", "BWE_MODE_B")},
            "pins": {name: pins[name] for name in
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
            require(part in resource and kind in resource,
                    f"{top}: part or primitive missing from utilization report")
            if top in BRAM_WIDTHS or top == "tinyllm_uram_tdp":
                summary = ram.read_text()
                require(kind in summary, f"{top}: primitive missing from RAM utilization")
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
