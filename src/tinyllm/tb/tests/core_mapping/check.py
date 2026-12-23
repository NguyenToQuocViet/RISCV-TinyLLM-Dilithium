"""Check the resource and primitive mapping of the full U200 OOC netlist."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re

from ...sim.case import require
from ..foundation_mapping.check import (ATTR, PRIMITIVE, connections, constant_pins, expect_params,
                                         uram_block, uram_ports)


def port_source(module, instance, name):
    """Return the inputs of the parent's register that drives a one-bit port of the instance."""
    port, bit = re.fullmatch(r"(.+?)(?:\[(\d+)\])? ?", name).groups() if name[0] != "\\" else (name.strip(), None)
    bound = re.search(r"\." + re.escape(port) + r" ?\((.*?)\)(?:,\n|$)", instance, re.S)
    require(bound, f"PE port {port}")
    nets = connections(bound[1])
    net = nets[-1 - int(bit or 0)].strip()
    drivers = [dict(re.findall(r"\.(\w+)\((.*?)\)[,;)]", cell))
               for cell in re.findall(r"^\s*FDRE #\(.*?;", module, re.M | re.S)]
    drivers = [pins for pins in drivers if pins.pop("Q", "").strip() == net]
    require(len(drivers) == 1, f"one register drives {net}")
    return drivers[0]


def same_source(parent, instance, first, second):
    """Vivado may replicate a register; the copies then have the same clock, enable, data and reset."""
    return first == second or port_source(parent, instance, first) == port_source(parent, instance, second)


def check_pe(params, pins, parent, instance):
    expect_params(params, dict(AREG=1, BREG=1, MREG=1, PREG=1, OPMODEREG=1,
                               USE_MULT='"MULTIPLY"', USE_SIMD='"ONE48"'))
    mode = connections(pins["OPMODE"])
    require(len(mode) == 9 and all(constant_pins(mode[i], "0") for i in (0, 1, 2, 4, 5, 7))
            and not any(constant_pins(mode[i], bit) for i in (6, 8) for bit in "01")
            and same_source(parent, instance, mode[6], mode[8])
            and not any(constant_pins(mode[3], bit) for bit in "01"),
            "PE multiplier select or accumulator feedback differs from DR-04-13")
    require(constant_pins(pins["ALUMODE"], "0") and not constant_pins(pins["CEP"], "0"),
            "PE ALU add mode or accumulator enable")


def check_uram(module, params, pins):
    """Return the cascade depth, block position, cascade register and, on a first block, port B use."""
    blocks = int(params["NUM_URAM_IN_MATRIX"])
    index, registered = uram_block(params, pins, blocks)
    direction = None
    if index == 0:
        direction = uram_ports(pins, blocks)
        enable = connections(pins["BWE_B"])
        require(len(enable) == 2 and re.search(r"^\s*wire\s+\[7:0\]\s*" + re.escape(enable[1]) + r"\s*;",
                                               module, re.M), "eight independent URAM write-enable bits")
    return blocks, index, registered, direction


def verify_ram_report(report):
    rows = [tuple(word.strip() for word in line.strip("|").split("|"))
            for line in report.splitlines() if line.startswith("|")]
    # The report leaves depth and width empty for instantiated cascades; the netlist check covers them.
    paths = {row[0] for row in rows if len(row) == 17 and row[1] == "URAM288"}
    expected = {f"transport/activation/g_bank[{b}].ram/g_depth[{d}].g_slice[0].ram/mem"
                for b in range(9) for d in range(10)}
    expected |= {f"transport/kv/cache/g_bank[{b}].ram/g_depth[{d}].g_slice[{s}].ram/mem"
                 for b in range(3) for d in range(8) for s in range(8)}
    require(paths == expected, "URAM bank/depth geometry")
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
    blocks = Counter()
    directions = Counter()
    cascade_registers = 0
    pe_modules = 0
    netlist = (directory / "core.netlist.v").read_text()
    parents = {name: (module[2], instance)
               for module in re.finditer(r"^module (\S+)\b(.*?)^endmodule", netlist, re.M | re.S)
               for name, instance in re.findall(r"^\s*(tinyllm_pe(?:_\d+)?) \S+\s*\((.*?)\);",
                                                module[2], re.M | re.S)}
    for module in re.finditer(r"^module (\S+)\b(.*?)^endmodule", netlist, re.M | re.S):
        primitives = PRIMITIVE.findall(module[2])
        if re.fullmatch(r"tinyllm_pe(?:_\d+)?", module[1]):
            require(len(primitives) == 1 and primitives[0][0] == "DSP48E2", "unexpected PE mapping")
            check_pe(dict(ATTR.findall(primitives[0][1])), dict(ATTR.findall(primitives[0][3])),
                     *parents[module[1]])
            pe_modules += 1
        for kind, config, _, pins in primitives:
            counts[kind] += 1
            if kind == "URAM288":
                depth, index, registered, direction = check_uram(
                    module[2], dict(ATTR.findall(config)), dict(ATTR.findall(pins)))
                blocks[depth, index] += 1
                cascade_registers += registered
                if direction:
                    directions[depth, direction] += 1
    require(pe_modules == 576, "PE definitions do not match hierarchical count")
    # Nine activation cascades of ten blocks and 24 KV cascades of eight, two register stages each.
    require(blocks == {**{(10, i): 9 for i in range(10)}, **{(8, i): 24 for i in range(8)}}
            and cascade_registers == 66, "URAM cascade geometry")
    require(directions == {(10, "read_write"): 9, (8, "write_only"): 24}, "URAM B port direction counts")
    require(counts == {"URAM288": uram, "RAMB36E2": bram36, "RAMB18E2": bram18, "DSP48E2": dsp},
            "hard primitive definitions do not match hierarchical counts")
    verify_ram_report((directory / "ram.rpt").read_text())
    return {"status": "PASS", "blackboxes": 0, "pe_dsp48e2": pe_modules, "dsp48e2": dsp,
            "uram288": uram, "ramb36e2": bram36, "ramb18e2": bram18,
            "bram36_equivalent": bram36 + bram18/2, "lut": lut, "logic_lut": logic,
            "lutram": lutram, "srl": srl, "ff": ff, "uram_port_b": {use: count for (_, use), count in directions.items()}}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path)
    args = parser.parse_args()
    print(json.dumps(verify(args.reports), indent=2))


if __name__ == "__main__":
    main()
