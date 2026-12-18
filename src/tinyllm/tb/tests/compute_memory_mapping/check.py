"""Check 5C memory geometry in out-of-context U200 synthesis reports and netlists."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re

from ..foundation_mapping.check import ATTR, PRIMITIVE, connections, constant_pins, expect_params
from ...sim.case import require

EXPECTED = {
    "tinyllm_weight_buffer": (45, 0, 0),
    "tinyllm_activation": (0, 0, 90),
    "tinyllm_kv_cache": (0, 0, 192),
    "tinyllm_coefficients": (23, 2, 0),
    "tinyllm_global_tables": (2, 1, 0),
    "tinyllm_token_buffers": (0, 0, 0),
    "tinyllm_model_table": (0, 1, 0),
    "tinyllm_perf": (1, 0, 0),
    "tinyllm_dma_read": (0, 0, 0),
}
RESOURCES = ("RAMB36/FIFO*", "RAMB18", "URAM")


def resource_count(text, cell):
    match = re.search(r"^\s*\|\s*" + re.escape(cell) + r"\s*\|\s*(\d+)", text, re.M)
    require(match is not None, f"utilization row missing for {cell}")
    return int(match[1])


def verify_uram(cells, text, banks, depths, slices):
    require(len(cells) == banks * depths * slices, "URAM primitive geometry")
    for _, params, _, pins in cells:
        params = dict(ATTR.findall(params))
        pins = dict(ATTR.findall(pins))
        expect_params(params, {f"{name}_{port}": value for port in "AB" for name, value in
                               (("BWE_MODE", '"PARITY_INDEPENDENT"'), ("EN_ECC_RD", '"FALSE"'),
                                ("EN_ECC_WR", '"FALSE"'), ("OREG", '"FALSE"'))})
        require(constant_pins(pins["BWE_A"], "0") and connections(pins["BWE_B"])[0] == "1'b0"
                and not constant_pins(pins["BWE_B"], "0"), "URAM byte enables or parity bit")
        require(constant_pins(pins["RDB_WR_A"], "0"), "URAM port A configured for reads")
        require(constant_pins(pins["RDB_WR_B"], "1") if slices > 1 else
                not any(constant_pins(pins["RDB_WR_B"], level) for level in ("0", "1")),
                "URAM port B read/write direction")
        for port in "AB":
            require(not constant_pins(pins[f"EN_{port}"], "0") and
                    not constant_pins(pins[f"EN_{port}"], "1") and
                    connections(pins[f"ADDR_{port}"])[:11] == ["1'b0"] * 11, f"URAM port {port} depth/address selection")
    for label, count in (("bank", banks), ("depth", depths)):
        require(all(f"g_{label}[{i}]" in text for i in range(count)), f"missing {label} instance")
    if slices > 1:
        require(all(f"g_slice[{i}]" in text for i in range(slices)), "missing KV width slices")


def verify(directory, part, tops):
    results = {}
    for top in tops:
        try:
            netlist = directory / f"{top}.netlist.v"
            utilization = directory / f"{top}.utilization.rpt"
            ram = directory / f"{top}.ram.rpt"
            resource = utilization.read_text()
            require(part in resource, f"expected device {part}")
            actual = tuple(resource_count(resource, resource_type) for resource_type in RESOURCES)
            require(actual == EXPECTED[top], f"expected {EXPECTED[top]}, got {actual} for {RESOURCES}")
            text = netlist.read_text()
            cells = PRIMITIVE.findall(text)
            kinds = Counter(kind for kind, *_ in cells)
            if top == "tinyllm_activation":
                verify_uram(cells, text, 9, 10, 1)
            elif top == "tinyllm_kv_cache":
                verify_uram(cells, text, 3, 8, 8)
            elif top == "tinyllm_weight_buffer":
                require(kinds["RAMB36E2"] > 0, "missing W BRAM36")
                for _, params, _, pins in cells:
                    expect_params(dict(ATTR.findall(params)), dict(READ_WIDTH_A=36, READ_WIDTH_B=36,
                                                                  WRITE_WIDTH_A=36, WRITE_WIDTH_B=36))
                    pins = dict(ATTR.findall(pins))
                    require("[9:0]" in pins["ADDRARDADDR"] or "weight_pos" in pins["ADDRARDADDR"],
                            "W write-address routing")
                    require(not constant_pins(pins["WEA"], "0") and constant_pins(pins["WEBWE"], "0"),
                            "W independent read/write ports")
            elif not any(EXPECTED[top]):
                require(not cells, "unexpected hard memory")
                if top in ("tinyllm_dma_read", "tinyllm_token_buffers"):
                    require(resource_count(resource, "LUT as Memory") > 0, "distributed RAM absent")
            results[top] = {"status": "PASS", "resources": dict(zip(RESOURCES, actual)),
                            "netlist_primitive_definitions": kinds,
                            "outputs_sha256": {path.name: hashlib.sha256(path.read_bytes()).hexdigest()
                                               for path in (netlist, utilization, ram)}}
        except (ValueError, OSError, KeyError) as error:
            results[top] = {"status": "FAIL", "diagnostic": str(error)}
        print(f"{top}: {results[top]['status']}", flush=True)
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reports", type=Path)
    parser.add_argument("--part", default="xcu200-fsgd2104-2-e")
    parser.add_argument("--top", action="append", choices=EXPECTED)
    args = parser.parse_args()
    results = verify(args.reports, args.part, args.top or EXPECTED)
    passed = all(result["status"] == "PASS" for result in results.values())
    (args.reports / "mapping.json").write_text(json.dumps(
        {"part": args.part, "status": "PASS" if passed else "FAIL", "tops": results}, indent=2) + "\n")
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
