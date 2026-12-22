"""Run Vivado out of context on one RTL top and print a short timing and area summary.

.venv/bin/python -m tb.tests.core_mapping.implement --top tinyllm_rope --out tb/out/opt/rope
"""
import argparse
from collections import defaultdict
import fcntl
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from tb.sim.case import ROOT
from tb.sim.rtl import core_sources

HERE = Path(__file__).parent
WINDOWS = Path("/mnt/c/Users/Public")
VIVADO = r"C:\Xilinx\Vivado\2023.2\bin\vivado.bat"


def group(pin, depth):
    parts = pin.split("/")[:-1]
    return "/".join(re.sub(r"\[\d+\]|_reg.*$|_rep.*$", "", part) for part in parts[:depth])


def summarize(out, name, depth, rows):
    text = (out / f"{name}.timing.rpt").read_text()
    match = re.search(r"WNS\(ns\).*?\n[-\s]+\n\s*(.+)", text)
    values = match[1].split()
    print(f"[{name}] WNS {values[0]} TNS {values[1]} failing {values[2]}/{values[3]} "
          f"WHS {values[4]} THS {values[5]}")
    for line in (out / f"{name}.hierarchy.rpt").read_text().splitlines():
        cells = [cell for cell in line.split("|")[1:-1]]
        if len(cells) > 8 and (cells[0].startswith(" Instance") or
                               len(cells[0]) - len(cells[0].lstrip()) <= 3):
            print("  " + " ".join(cell.strip()[:26].rjust(9) for cell in cells if cell.strip()))
    groups = defaultdict(list)
    for line in (out / f"{name}.paths.tsv").read_text().splitlines():
        slack, levels, logic, net, start, end = line.split("\t")
        groups[group(start, depth), group(end, depth)].append(
            (float(slack), int(levels), logic, net, start, end))
    print("  worst  count levels logic  net   start -> end (slack < 0.3 ns, up to 20000 paths)")
    for paths in sorted(groups.values(), key=min)[:rows]:
        slack, levels, logic, net, start, end = min(paths)
        print(f"  {slack:6.3f} {len(paths):6d} {levels:4d}  {logic} {net} {start} -> {end}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--top", default="tinyllm_core")
    parser.add_argument("--stage", choices=("synth", "route"), default="synth")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--generic", action="append", default=[], metavar="NAME=VALUE")
    parser.add_argument("--constraint", type=Path, help="extra out-of-context XDC")
    parser.add_argument("--clock-site", default="BUFGCE_X0Y288",
                        help="global buffer that drives clk after synthesis (default: SLR2)")
    parser.add_argument("--margin", type=float, default=0.15,
                        help="extra setup uncertainty in ns while placing; reports use none")
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--timeout", type=int, default=4 * 3600)
    parser.add_argument("--rows", type=int, default=12)
    parser.add_argument("--depth", type=int, default=4, help="hierarchy depth of path groups")
    parser.add_argument("--summary", action="store_true", help="summarize an existing result")
    args = parser.parse_args()
    out = args.out.resolve()
    if not args.summary:
        out.mkdir(parents=True, exist_ok=False)
        # Host memory holds one Vivado process at a time.
        with open(Path(tempfile.gettempdir()) / "tinyllm-vivado.lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            work = Path(tempfile.mkdtemp(prefix="tinyllm-opt-", dir=WINDOWS))
            try:
                shutil.copytree(ROOT / "rtl", work / "rtl")
                for name in ("implement.tcl", "core.xdc"):
                    shutil.copy(HERE / name, work)
                if args.constraint:
                    shutil.copy(args.constraint, work / "implement.xdc")
                (work / "rtl.f").write_text("\n".join(core_sources()) + "\n")
                command = " ".join([VIVADO, "-mode batch -source implement.tcl -log vivado.log",
                                    "-journal vivado.jou -tclargs rtl.f", args.top, args.stage,
                                    str(args.threads), args.clock_site, str(args.margin), *args.generic])
                with open(out / "console.log", "w") as console:
                    code = subprocess.run(["cmd.exe", "/d", "/c", command], cwd=work, stdout=console,
                                          stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                          timeout=args.timeout).returncode
                for path in work.iterdir():
                    if path.is_file():
                        shutil.copy(path, out)
            finally:
                shutil.rmtree(work, ignore_errors=True)
        if code or "IMPLEMENT_DONE" not in (out / "console.log").read_text(errors="replace"):
            print("\n".join(line for line in (out / "console.log").read_text(errors="replace")
                            .splitlines() if "ERROR" in line)[-3000:])
            raise SystemExit(f"Vivado failed with exit {code}; see {out}/console.log")
    for name in ("synth", "route"):
        if (out / f"{name}.paths.tsv").exists():
            summarize(out, name, args.depth, args.rows)


if __name__ == "__main__":
    main()
