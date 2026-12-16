#!/usr/bin/env python3
"""Build the 5A tops and execute a campaign described by case.json."""

import argparse
import random
import hashlib
import json
import math
from pathlib import Path
import resource
import shlex
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
LAUNCHER = ROOT / "src/tinyllm/scripts/rtl_toolchain.sh"
TOPS = {"pipe": "pipe_sample", "ddr": "ddr_sample"}
CHANNELS = dict(ar="a", aw="h", w="w", r="r", b="b", r_ready="x", b_ready="y")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def uint(value, label, maximum=2**32 - 1):
    require(type(value) is int and 0 <= value <= maximum, f"{label}: expected integer 0..{maximum}")
    return value


def read_json(path):
    try:
        value = json.loads(path.read_text())
    except (ValueError, OSError) as error:
        raise ValueError(f"{path}: {error}") from error
    require(isinstance(value, dict), f"{path}: expected JSON object")
    require(type(value.get("schema_version")) is int and value["schema_version"] == 1,
            f"{path}: expected schema_version 1")
    return value


def load_case(path):
    case = read_json(path)
    require(isinstance(case.get("case_id"), str) and case["case_id"].strip(), f"{path}: missing case_id")
    case["seed"] = uint(case.get("seed"), f"{path}: seed")
    for key in ("golden_manifest", "ddr_image", "ddr_regions", "ddr_schedule", "output_dir"):
        if key not in case and key != "output_dir":
            continue
        require(isinstance(case.get(key), str) and case[key].strip(), f"{path}: invalid {key}")
        case[key] = (path.parent / case[key]).resolve()
        if key != "output_dir":
            require(case[key].is_file(), f"{key}: missing file {case[key]}")
    return case


def schedule(path):
    if path is None:
        return [], []
    doc = read_json(path)
    blocks, faults = [], []
    for name, destination in (("blocks", blocks), ("faults", faults)):
        rows = doc.get(name, [])
        require(isinstance(rows, list), f"{path}: {name} must be an array")
        for index, row in enumerate(rows):
            label = f"{path}: {name}[{index}]"
            require(isinstance(row, dict) and row.get("channel") in CHANNELS,
                    f"{label}: invalid channel")
            channel = row["channel"]
            if name == "blocks":
                start = uint(row.get("start"), label, 4095)
                cycles = uint(row.get("cycles"), label, 4095)
                require(start >= 1 and cycles >= 1 and start + cycles <= 4096,
                        f"{label}: block must fit edges 1..4095")
                destination.append((channel, start, start + cycles))
                continue
            kind = row.get("kind")
            require(channel in ("r", "b"), f"{label}: fault only supported on r or b")
            allowed = ("response", "early", "reorder")
            if channel == "r":
                allowed += ("missing_last", "repeat_last")
            require(kind in allowed, f"{label}: invalid fault kind")
            tx = uint(row.get("transaction"), label)
            beat = uint(row.get("beat", 0), label, 63 if channel == "r" else 0)
            code = uint(row.get("code", 0), label, 3)
            require((kind == "response") == (code > 0), f"{label}: invalid response code")
            require(not any(f[:3] == (channel, tx, beat) for f in faults),
                    f"{label}: duplicate fault target")
            destination.append((channel, tx, beat, kind, code))
    return blocks, faults


def read_tensor_sample(path, sample, tensors):
    key = sample["tensor"]
    label = f"{path}: tensor {key}"
    tensor = tensors[key]
    require(isinstance(tensor, dict), f"{label}: expected object")
    require(all(tensor.get(field) == sample.get(field)
                for field in ("run", "point", "name", "layer", "bits", "signed")),
            f"{label}: metadata differs from sample")
    dtype = tensor.get("dtype")
    require(isinstance(dtype, str) and re.fullmatch(r"<[iu][1248]", dtype),
            f"{label}: invalid little-endian dtype")
    width = int(dtype[2])
    require(width * 8 >= sample["bits"] and (dtype[1] == "i") == sample["signed"],
            f"{label}: dtype does not fit sample")
    shape, coord, axes = tensor.get("shape"), sample["coordinate"], tensor.get("axes")
    require(isinstance(shape, list) and isinstance(axes, list) and
            len(shape) == len(coord) == len(axes) and all(isinstance(axis, str) for axis in axes),
            f"{label}: invalid shape or axes")
    index = 0
    for length, element in zip(shape, coord):
        require(uint(length, label) > element, f"{label}: coordinate outside tensor")
        index = index * length + element
    offset = uint(tensor.get("offset"), label, 2**63 - 1)
    size = uint(tensor.get("size"), label, 2**63 - 1)
    require(size == width * math.prod(shape), f"{label}: inconsistent tensor byte size")
    file = tensor.get("path")
    require(isinstance(file, str) and file, f"{label}: missing payload path")
    payload = path.parent / file
    require(payload.is_file() and offset + size <= payload.stat().st_size,
            f"{label}: missing or truncated payload {payload}")
    with payload.open("rb") as handle:
        handle.seek(offset + index * width)
        actual = int.from_bytes(handle.read(width), "little", signed=sample["signed"])
    require(actual == sample["value"], f"{label}: tensor code {actual} differs from manifest")
    return payload


def inputs(case):
    """Resolve producer formats at the boundary before starting the simulator."""
    golden = None
    payloads = set()
    regions = []
    probe = None
    if "golden_manifest" in case:
        path = case["golden_manifest"]
        doc = read_json(path)
        samples = doc.get("samples")
        require(isinstance(doc.get("tensors"), dict), f"{path}: invalid tensors")
        require(isinstance(samples, list) and samples, f"{path}: missing samples")
        for index, sample in enumerate(samples):
            label = f"{path}: samples[{index}]"
            require(isinstance(sample, dict), f"{label}: expected object")
            for name in ("run", "point", "name"):
                require(isinstance(sample.get(name), str) and sample[name], f"{label}: invalid {name}")
            if sample.get("layer") is not None:
                uint(sample["layer"], f"{label}: layer")
            coordinate = sample.get("coordinate")
            require(isinstance(coordinate, list), f"{label}: invalid coordinate")
            for axis in coordinate:
                uint(axis, f"{label}: coordinate")
            bits = uint(sample.get("bits"), f"{label}: bits", 256)
            signed, value = sample.get("signed"), sample.get("value")
            require(bits > 0 and type(signed) is bool and type(value) is int,
                    f"{label}: invalid integer encoding")
            bound = 1 << (bits - int(signed))
            require((-bound if signed else 0) <= value < bound, f"{label}: out-of-range code")
            if "tensor" in sample:
                require(isinstance(sample["tensor"], str) and sample["tensor"] in doc["tensors"],
                        f"{label}: unknown tensor")
                payloads.add(read_tensor_sample(path, sample, doc["tensors"]))
        golden = samples[0]

    image = case.get("ddr_image")
    image_size = image.stat().st_size if image else 0
    if image:
        require(0 < image_size <= 2**31, f"{image}: invalid raw DDR image size for MEM_AW=31")
    if "ddr_regions" in case:
        path = case["ddr_regions"]
        doc = read_json(path)
        require(image is not None, f"{path}: ddr_regions requires ddr_image")
        require(type(doc.get("address_base")) is int and doc["address_base"] == 0 and
                type(doc.get("beat_bytes")) is int and doc["beat_bytes"] == 64 and
                type(doc.get("image_size")) is int and doc["image_size"] == image_size,
                f"{path}: expected address_base=0, beat_bytes=64 and matching image_size")
        rows = doc.get("regions")
        require(isinstance(rows, list) and rows, f"{path}: missing regions")
        for region in rows:
            require(isinstance(region, dict) and isinstance(region.get("name"), str) and
                    region["name"] and type(region.get("writable")) is bool, f"{path}: invalid region")
            addr = uint(region.get("address"), f"{path}: address", 2**31 - 1)
            offset = uint(region.get("offset"), f"{path}: offset")
            size = uint(region.get("size"), f"{path}: size")
            require(size > 0 and addr + size <= 2**31 and offset + size <= image_size,
                    f"{path}: region outside image or address space")
            regions.append((addr, offset, size))
        regions.sort()
        require(all(a + size <= b for (a, _, size), (b, _, _) in zip(regions, regions[1:])),
                f"{path}: overlapping address regions")
        address = uint(doc.get("descriptor_address", (regions[0][0] + 63) & ~63),
                       f"{path}: probe address", 2**31 - 1)
    elif image:
        regions = [(0, 0, image_size)]
        address = 0
    if image:
        require(address % 64 == 0, f"{image}: probe address must be aligned")
        for base, offset, size in regions:
            if base <= address and address + 64 <= base + size:
                with image.open("rb") as handle:
                    handle.seek(offset + address - base)
                    probe = (address, handle.read(64).hex())
                break
        require(probe is not None, f"{image}: no complete beat at probe address {address:#x}")
    return (*schedule(case.get("ddr_schedule")), regions, probe, golden, sorted(payloads))


def sha256(path):
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


def invoke(cmd, log):
    cmd = [str(arg) for arg in cmd]
    result = subprocess.run(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, errors="replace")
    log.write_text(f"$ {shlex.join(cmd)}\n{result.stdout}\nexit={result.returncode}\n")
    return result.returncode, result.stdout


def compile_top(args, mode, build, log):
    top = TOPS[args.top]
    cmd = ["bash", LAUNCHER, "verilator", "--assert", "-Wall", "--top-module", top]
    if mode == "lint":
        cmd += ["--lint-only"]
    else:
        cmd += ["--cc", "--exe", "--build", "-j", "2", "--trace", "--Mdir", build,
                "-CFLAGS", "-std=c++17"]
    if args.top == "pipe":
        cmd += [f"-GLAT={args.lat}"]
    cmd += [HERE / f"{top}.sv"]
    if mode != "lint":
        cmd += [HERE / f"{args.top}.cpp"]
    return invoke(cmd, log)


def run(args, build):
    path = args.case.resolve()
    case = load_case(path)
    blocks, faults, regions, probe, golden, payloads = inputs(case)
    out = case["output_dir"] / build.name
    out.mkdir(parents=True, exist_ok=True)
    exe = build / f"V{TOPS[args.top]}"
    config = {
        "top": TOPS[args.top], "lat": args.lat if args.top == "pipe" else None,
        "case_id": case["case_id"], "seed": case["seed"], "case": str(path), "case_sha256": sha256(path),
        "golden_sample": golden, "golden_payload_sha256": {str(p): sha256(p) for p in payloads},
        "input_sha256": {k: sha256(v) for k, v in case.items()
                         if isinstance(v, Path) and k != "output_dir"},
    }
    results = []
    if args.top == "pipe":
        scenarios = [("CFG-good", "continuous", None), ("PIPE-continuous", "continuous", None),
                     ("PIPE-bubbles", "bubbles", None), ("PIPE-stall", "stall", None),
                     ("PIPE-reset", "reset", None), ("PIPE-kill", "kill", None),
                     ("PIPE-assertion", "assertion", "Assertion failed in TOP.pipe_sample.A_SAMPLE_ASSERTION"),
                     ("PIPE-wrong-edge", "wrong-edge", "A_LAT_")]
        if args.lat != 3:
            scenarios = scenarios[:-1]  # LAT=0 is combinational and has no edge mutation here.
    else:
        config.update(mem_dw=512, mem_aw=31, mem_len_w=6, rd_outstanding=8, wr_outstanding=2,
                      edge_limit=8192)
        scenarios = ddr_scenarios(case, blocks, faults, regions, probe, out)
        if golden is not None:
            print(f"golden sample read: {golden}")

    if args.top == "pipe":
        # Build-invalid probes use the same top and compiler switches as lint.
        from argparse import Namespace
        for lat in (-1, 4):
            bad = Namespace(top=args.top, lat=lat)
            log = out / f"CFG-bad-lat-{lat}.log"
            code, stdout = compile_top(bad, "lint", build, log)
            results.append(result("CFG-bad-lat-" + str(lat), code, stdout, "CFG_LAT_RANGE", log))

    for name, scenario, expected in scenarios:
        wave = out / f"{name}.vcd"
        log = out / f"{name}.log"
        params = [args.lat, scenario, case["seed"], wave] if args.top == "pipe" else scenario
        code, stdout = invoke([exe, *params], log)
        results.append(result(name, code, stdout, expected, log, wave))
    if args.top == "ddr":
        a = (out / "FLOW-seeded.log").read_text().splitlines()[1:]
        b = (out / "FLOW-seeded-replay.log").read_text().splitlines()[1:]
        results.append(dict(subcase="FLOW-replay-trace", status="PASS" if a == b else "FAIL",
                            hits=int(a == b), first_mismatch=None if a == b else "Replay differs",
                            log="FLOW-seeded-replay.log"))
    for entry in results:
        print(f"{entry['status']} {entry['subcase']} (exit={entry.get('exit', '-')})")
    (out / f"{args.top}-{args.lat}.json").write_text(json.dumps(
        {"configuration": config, "results": results}, indent=2) + "\n")
    return int(any(row["status"] != "PASS" for row in results))


def result(name, code, stdout, expected, log, wave=None):
    lines = stdout.splitlines()
    if expected:
        diagnostic = next((line for line in lines if expected in line and
                           "$error(" not in line and not line.startswith("%Error:")), None)
        hit = code != 0 and diagnostic is not None
    else:
        diagnostic = None
        hit = code == 0
    first = diagnostic or (lines[-1] if code != 0 and lines else None)
    counts = [line for line in lines if line.startswith(("AR=", "accepted=", "matched_ddr_bytes="))]
    metrics = {key: value for line in counts for key, value in re.findall(r"(\w+)=([^ ]+)", line)}
    hits = int(hit)
    return dict(subcase=name, status="PASS" if hit else "FAIL", exit=code,
                hits=hits, expected_diagnostic=expected, first_mismatch=first, metrics=metrics,
                log=log.name, wave=wave.name if wave and wave.exists() else None)


def ddr_scenarios(case, blocks, faults, regions, probe, out):
    scenarios = []

    def add(name, scenario, *, stops=(), errors=(), diagnostic=None, image="-", sample=None):
        resolved = out / f"{name}.schedule"
        lines = [f"S {CHANNELS[channel]} {start} {end}" for channel, start, end in stops]
        lines += [f"F {CHANNELS[channel]} {tx} {beat} {kind} {code}"
                  for channel, tx, beat, kind, code in errors]
        if sample is not None:
            lines += [f"M {base} {offset} {size}" for base, offset, size in regions]
        resolved.write_text("".join(line + "\n" for line in lines))
        addr, expected = sample if sample else (0, "-")
        wave = out / f"{name}.vcd"
        scenarios.append((name, [scenario, resolved, image, wave, addr, expected], diagnostic))

    add("DMA-read-order", "read-order")
    add("DMA-address-align", "unaligned", diagnostic="ADDR_ALIGN")
    add("DMA-page-cross", "page-cross", diagnostic="ADDR_4K")
    add("WRITE-aw-first", "aw-first")
    add("WRITE-w-first", "w-first")
    add("WRITE-same-edge", "same-edge")
    add("WRITE-missing-last", "w-missing-last", diagnostic="W_MISSING_LAST")
    add("WRITE-early-last", "w-early-last", diagnostic="W_EARLY_LAST")
    add("FLOW-unblocked", "replay")
    add("FLOW-ar", "replay", stops=[("ar", 1, 2)])
    add("FLOW-aw", "replay", stops=[("aw", 1, 3)])
    add("FLOW-w", "replay", stops=[("w", 2, 65)])
    add("FLOW-r", "replay", stops=[("r", 2, 66)])
    add("FLOW-b", "replay", stops=[("b", 3, 68)])
    add("FLOW-response-hold", "replay", stops=[("r_ready", 2, 5), ("b_ready", 3, 8)])
    rng = random.Random(case["seed"])
    seeded = []
    for start in (1, 4, 8):
        for channel in ("ar", "aw", "w", "r", "b"):
            duration = rng.randrange(32)
            if duration:
                seeded.append((channel, start, start + duration))
    add("FLOW-seeded", "replay", stops=seeded)
    add("FLOW-seeded-replay", "replay", stops=seeded)
    shutil.copyfile(out / "FLOW-seeded.schedule", out / "FLOW-seeded-replay.schedule")

    for channel in ("r", "b"):
        prefix = channel.upper()
        add(f"ERR-{prefix}-early", f"{channel}-early", errors=[(channel, 0, 0, "early", 0)],
            diagnostic=f"{prefix}_EARLY")
        add(f"ERR-{prefix}-reorder", f"{channel}-reorder", stops=[(channel, 1, 8)],
            errors=[(channel, 0, 0, "reorder", 0)], diagnostic=f"{prefix}_ORDER")
    add("ERR-R-missing-last", "r-missing-last", errors=[("r", 0, 1, "missing_last", 0)],
        diagnostic="R_LAST")
    add("ERR-R-repeat-last", "r-repeat-last", errors=[("r", 0, 1, "repeat_last", 0)],
        diagnostic="R_ORDER")
    add("ERR-response-codes", "response-codes",
        errors=[(channel, tx, 0, "response", tx + 1) for channel in ("r", "b") for tx in range(3)])
    add("ERR-drain", "drain", stops=[("ar", 2, 7), ("r", 1, 5), ("w", 4, 8), ("b", 1, 9)],
        errors=[("r", 0, 0, "response", 2), ("b", 0, 0, "response", 3)])
    add("ERR-sync-reset", "reset", stops=[("r", 1, 8), ("b", 1, 8)])
    if "ddr_schedule" in case:
        malformed = [(channel, kind) for channel, _, _, kind, _ in faults if kind != "response"]
        require(len(malformed) <= 1, "DDR replay: run one protocol violation per case")
        diagnostic = None
        if malformed:
            channel, kind = malformed[0]
            suffix = {"early": "EARLY", "reorder": "ORDER", "missing_last": "LAST",
                      "repeat_last": "ORDER"}[kind]
            diagnostic = f"{channel.upper()}_{suffix}"
        add("FLOW-case-schedule", "replay", stops=blocks, errors=faults, diagnostic=diagnostic)
    if probe is not None:
        add("DDR-image-read", "probe", image=case["ddr_image"], sample=probe)
    return scenarios


def main():
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("lint", "build", "clean-build", "run"))
    parser.add_argument("--top", choices=TOPS, required=True)
    parser.add_argument("--lat", type=int, default=3)
    parser.add_argument("--case", type=Path)
    args = parser.parse_args()
    build = HERE / ".build" / (f"pipe-{args.lat}" if args.top == "pipe" else "ddr")
    if args.action == "run":
        require(args.case is not None, "run requires --case case.json")
        return run(args, build)
    if args.action == "clean-build" and build.exists():
        shutil.rmtree(build)
    build.mkdir(parents=True, exist_ok=True)
    log = build / f"{args.action}.log"
    exit_code, stdout = compile_top(args, args.action, build, log)
    if exit_code:
        print(stdout, end="", file=sys.stderr)
    print(log)
    return exit_code if exit_code >= 0 else 128 - exit_code


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, OSError) as error:
        sys.exit(str(error))
