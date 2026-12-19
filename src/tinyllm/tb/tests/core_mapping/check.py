"""Check the resource and primitive mapping of the full U200 OOC netlist."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re

from ...sim.case import require
from ..foundation_mapping.check import ATTR, PRIMITIVE, connections, constant_pins, expect_params


def check_pe(params, pins):
    expect_params(params, dict(AREG=1, BREG=1, MREG=1, PREG=1, OPMODEREG=1,
                               USE_MULT='"MULTIPLY"', USE_SIMD='"ONE48"'))
    mode = connections(pins["OPMODE"])
    require(len(mode) == 9 and all(constant_pins(mode[i], "0") for i in (0, 1, 2, 4, 5, 7))
            and mode[6] == mode[8] and not any(constant_pins(mode[6], bit) for bit in "01")
            and not any(constant_pins(mode[3], bit) for bit in "01"),
            "PE multiplier select or accumulator feedback differs from DR-04-13")
    require(constant_pins(pins["ALUMODE"], "0") and not constant_pins(pins["CEP"], "0"),
            "PE ALU add mode or accumulator enable")


def check_uram(module, params, pins):
    for port in "AB":
        expect_params(params, {f"BWE_MODE_{port}": '"PARITY_INDEPENDENT"',
                               f"OREG_{port}": '"FALSE"', f"EN_ECC_RD_{port}": '"FALSE"',
                               f"EN_ECC_WR_{port}": '"FALSE"'})
        require(connections(pins[f"ADDR_{port}"])[:11] == ["1'b0"] * 11
                and not constant_pins(pins[f"EN_{port}"], "0"),
                "URAM depth or port enable")
    enable = connections(pins["BWE_B"])
    require(constant_pins(pins["BWE_A"], "0") and constant_pins(pins["RDB_WR_A"], "0")
            and len(enable) == 2 and enable[0] == "1'b0"
            and re.search(r"^\s*wire\s+\[7:0\]\s*" + re.escape(enable[1]) + r"\s*;",
                          module, re.M),
            "URAM read port or eight independent write-enable bits")
    direction = pins["RDB_WR_B"]
    require(not constant_pins(direction, "0"), "URAM B port cannot write")
    return "write_only" if constant_pins(direction, "1") else "read_write"


def verify_ram_report(report):
    rows = [tuple(word.strip() for word in line.strip("|").split("|"))
            for line in report.splitlines() if line.startswith("|")]
    geometry = Counter((row[0].split("/")[1], row[5], row[8], row[11], row[14])
                       for row in rows if len(row) == 17 and row[1] == "URAM288_BASE")
    require(geometry == {("activation", "4096", "64", "4096", "64"): 90,
                         ("kv", "4096", "64", "4096", "64"): 192}, "URAM bank/depth geometry")
    weights = Counter((row[5], row[8], row[11], row[14])
                      for row in rows if len(row) == 17 and row[1] == "RAMB36E2"
                      and row[0].startswith("transport/weight_buffer/"))
    require(weights == {("1024", "36", "1024", "36"): 42, ("1024", "8", "1024", "8"): 3},
            "weight buffer widths, depth or BRAM primitive count")
    require(sum(len(row) >= 7 and row[0].startswith("transport/weight_buffer/")
                and row[1] == "RAMB36E2" and row[4] == "Write" and row[6] == "Read"
                for row in rows) == 45, "weight buffer read and write ports")


def verify(directory):
    mapping = (directory / "mapping.txt").read_text()
    require("blackboxes 0\n" in mapping, "unresolved cells in netlist")
    pe_paths = set(re.findall(r"^(\S+\.pe/dsp) MULTIPLY 1 1$", mapping, re.M))
    require(len(pe_paths) == 576, "expected one DSP per integrated PE")
    hierarchy = (directory / "hierarchy.rpt").read_text()
    top = re.search(r"^\| tinyllm_core\s+\|\s+\(top\)\s+\|(.*)$", hierarchy, re.M)
    require(top, "missing top-level utilization")
    lut, logic, lutram, srl, ff, bram36, bram18, uram, dsp = map(int, top[1].split("|")[:-1])
    require(bram36 + bram18/2 <= 720 and uram <= 320 and dsp <= 2280, "S4 resource budget")

    counts = Counter()
    directions = Counter()
    pe_modules = 0
    netlist = (directory / "core.netlist.v").read_text()
    for module in re.finditer(r"^module (\S+)\b(.*?)^endmodule", netlist, re.M | re.S):
        primitives = PRIMITIVE.findall(module[2])
        if re.fullmatch(r"tinyllm_pe(?:_\d+)?", module[1]):
            require(len(primitives) == 1 and primitives[0][0] == "DSP48E2", "unexpected PE mapping")
            check_pe(dict(ATTR.findall(primitives[0][1])), dict(ATTR.findall(primitives[0][3])))
            pe_modules += 1
        for kind, config, _, pins in primitives:
            counts[kind] += 1
            if kind == "URAM288_BASE":
                directions[check_uram(module[2], dict(ATTR.findall(config)), dict(ATTR.findall(pins)))] += 1
    require(pe_modules == 576, "PE definitions do not match hierarchical count")
    require(directions == {"read_write": 90, "write_only": 192}, "URAM B port direction counts")
    require(counts == {"URAM288_BASE": uram, "RAMB36E2": bram36, "RAMB18E2": bram18, "DSP48E2": dsp},
            "hard primitive definitions do not match hierarchical counts")
    verify_ram_report((directory / "ram.rpt").read_text())
    return {"status": "PASS", "blackboxes": 0, "pe_dsp48e2": pe_modules, "dsp48e2": dsp,
            "uram288": uram, "ramb36e2": bram36, "ramb18e2": bram18,
            "bram36_equivalent": bram36 + bram18/2, "lut": lut, "logic_lut": logic,
            "lutram": lutram, "srl": srl, "ff": ff, "uram_port_b": directions}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path)
    args = parser.parse_args()
    print(json.dumps(verify(args.reports), indent=2))


if __name__ == "__main__":
    main()
