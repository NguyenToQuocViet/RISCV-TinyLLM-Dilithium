"""Check the 5D Vivado resource reports and retain timing results."""
import argparse
import json
from pathlib import Path
import re

from ...sim.case import require

TYPES = ("DSP48E2", "RAMB36E2", "RAMB18E2", "RAM32M16", "RAM32M",
         "RAM32X1D", "RAM32X1S", "RAMD32", "RAMS32")


def summarize(root, top, part):
    lines = (root / f"{top}.mapping.txt").read_text().splitlines()
    count = {k: int(v) for k, v in (line.split() for line in lines[:len(TYPES)])}
    require(set(count) == set(TYPES), f"{top}: missing cell counts")
    utilization = (root / f"{top}.utilization.rpt").read_text()
    require(part in utilization, f"{top}: unexpected part")
    timing = (root / f"{top}.timing.rpt").read_text()
    timing_summary = re.search(r"WNS\(ns\).*?\n\s*-+[^\n]*\n\s*([^\n]+)", timing)
    require(timing_summary is not None, f"{top}: missing timing summary")
    setup, total_setup, fails, endpoints, hold, *_ = timing_summary[1].split()
    mapping = {"cells": count, "clock_period_ns": 3.333, "wns_ns": float(setup),
               "tns_ns": float(total_setup), "setup_failing_endpoints": int(fails),
               "setup_endpoints": int(endpoints), "whs_ns": float(hold)}
    dsps = [line.split() for line in lines[len(TYPES):]]
    if top == "tinyllm_matmul":
        require(count["DSP48E2"] == 576 and count["RAMB36E2"] == 4 and count["RAMB18E2"] == 0,
                f"{top}: expected one DSP per PE and four BRAM36, got {count}")
        require(len(dsps) == 576 and all(cell.endswith(".pe/dsp") and config == ["1"]*4
                                        for cell, *config in dsps), "PE DSP pipeline attribution")
    else:
        fifo = re.search(r"\|\s+output_fifo\s*\|[^\n]+", utilization)
        require(fifo is not None, "missing output FIFO in utilization report")
        fifo_fields = [field.strip() for field in fifo[0].strip("|").split("|")]
        mapping["output_fifo_lutrams"] = int(fifo_fields[4])
        require(count["RAMB36E2"] == count["RAMB18E2"] == 0 and
                mapping["output_fifo_lutrams"] > 0, "output FIFO LUTRAM inference")
        lane_counts = {}
        for cell, *_ in dsps:
            lane = re.search(r"g_coef\[(\d+)\]\.lane/", cell)
            require(lane is not None, f"DSP outside the nine requantization lanes: {cell}")
            lane_counts[lane[1]] = lane_counts.get(lane[1], 0) + 1
        mapping["dsp_by_lane"] = lane_counts
        mapping["dsp_registers"] = {cell: dict(zip(("AREG", "BREG", "MREG", "PREG"), map(int, config)))
                                    for cell, *config in dsps}
        mapping["expected_dsp"] = 18
        require(count["DSP48E2"] == 18 and len(lane_counts) == 9 and
                all(total == 2 for total in lane_counts.values()),
                f"{top}: expected two DSPs in each lane, got {lane_counts}")
    return mapping


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("array", type=Path)
    parser.add_argument("postprocess", type=Path)
    parser.add_argument("--part", default="xcu200-fsgd2104-2-e")
    args = parser.parse_args()
    print(json.dumps({
        "part": args.part,
        "array": summarize(args.array, "tinyllm_matmul", args.part),
        "postprocess": summarize(args.postprocess, "tinyllm_postprocess", args.part),
    }, indent=2))


if __name__ == "__main__":
    main()
