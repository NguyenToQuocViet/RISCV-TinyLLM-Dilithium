"""Run text completion on the TinyLLM RTL simulator from a terminal."""
import argparse
import fcntl
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from .sim.case import ROOT
from .sim.rtl import core_sources
from .sim.run import execute
from .sim.unisim import prepare_unisim
from .tests.ddr_image.cases import roundtrip
from .tests.scheduler.cases import WINDOWS
from tools.ddr_image.source import ARTIFACT

OUTPUT = ROOT / "tb/out/terminal-demo"
MODEL = "HuggingFaceTB/SmolLM2-135M"
REVISION = "93efa2f097d58c2a74874c7e644dbc9b0cee75a2"
STOP = {"EOS": "gặp token kết thúc", "context": "đầy context 512 token",
        "limit": "đủ số token yêu cầu"}


def prepare():
    top = "core_run_tb"
    sources = [ROOT / name for name in [
        "tb/sim/dsp_mac_functional.sv", "tb/sim/uram_functional.sv", *core_sources(),
        WINDOWS, f"tb/tests/core_run/{top}.sv", "tb/demo_core.cpp",
    ]]
    options = ["--cc", "--exe", "--build", "-j", "1", "--assert", "--timing",
               "-Wno-UNOPTFLAT", "-Wno-MULTIDRIVEN", "-CFLAGS", "-std=c++17 -O3"]
    dependencies = sources + [ROOT / "tb/sim" / name for name in (
        "clock.hpp", "ddr.hpp", "unisim.py", "unisim.vlt", "unisim_globals.sv",
    )]
    fingerprint = hashlib.sha256("\0".join(options).encode())
    for path in dependencies:
        fingerprint.update(hashlib.sha256(path.read_bytes()).digest())
    build = OUTPUT / fingerprint.hexdigest()[:20]
    build.mkdir(parents=True, exist_ok=True)
    binary = build / "obj_dir/sim"
    image = build / "ddr/model.bin"
    ready = build / "ready"
    with (build / "build.lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if ready.is_file() and binary.is_file() and image.is_file():
            return binary, image
        verilator = shutil.which(os.environ.get("VERILATOR", "verilator"))
        if verilator is None:
            raise ValueError("Cần đặt VERILATOR hoặc đưa verilator vào PATH để dựng mô phỏng.")
        print(f"Đang chuẩn bị ảnh DDR và dựng Verilator. Xem log tại {build}", flush=True)
        ready.unlink(missing_ok=True)
        shutil.rmtree(build / "ddr", ignore_errors=True)
        roundtrip(build, ARTIFACT)
        bram, _ = prepare_unisim(build, "RAMB36E2")
        command = [
            verilator, *options,
            "--top-module", top, "--Mdir", str(binary.parent), "-o", binary.name,
            *(str(ROOT / name) for name in bram), *map(str, sources),
        ]
        if execute(command, build / "build.log", timeout=1200):
            raise ValueError(f"Dựng mô phỏng thất bại. Xem {build / 'build.log'}")
        ready.touch()
    return binary, image


def tokenizer(path):
    from huggingface_hub import hf_hub_download
    from huggingface_hub.errors import LocalEntryNotFoundError
    from tokenizers import Tokenizer

    if path is None:
        try:
            path = hf_hub_download(MODEL, "tokenizer.json", revision=REVISION,
                                   local_files_only=True)
        except LocalEntryNotFoundError:
            path = hf_hub_download(MODEL, "tokenizer.json", revision=REVISION)
    if not Path(path).is_file():
        raise ValueError(f"Không tìm thấy tokenizer.json tại {path}")
    model = Tokenizer.from_file(str(path))
    if model.get_vocab_size() != 49152 or model.token_to_id("<|endoftext|>") != 0:
        raise ValueError("Cần tokenizer của SmolLM2-135M với 49.152 token và EOS 0.")
    return model


def generate(binary, image, model, ids, limit, *, prompt):
    run = Path(tempfile.mkdtemp(prefix="run-", dir=OUTPUT))
    command = [str(binary), str(image), str(limit), "0", *map(str, ids)]
    generated = []
    reason = None
    with (
        (run / "rtl.log").open("w", encoding="utf-8") as log,
        subprocess.Popen(command, text=True, stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT) as process,
    ):
        try:
            for line in process.stdout:
                log.write(line)
                log.flush()
                if line.startswith("TOKEN "):
                    token, cache, cycles = map(int, line.split()[1:])
                    generated.append(token)
                    text = model.decode(generated)
                    print(f"  Token {len(generated)}/{limit} · ID {token} · "
                          f"KV {cache} · {cycles:,} chu kỳ · {text!r}", flush=True)
                elif line.startswith("STOP "):
                    reason = line.split()[1]
                else:
                    print(line.rstrip(), flush=True)
            code = process.wait()
            log.write(f"Exit status {code}\n")
            if code or reason not in STOP or not generated:
                raise ValueError(f"Mô phỏng dừng với mã {code}. Xem {run / 'rtl.log'}")
        except BaseException:
            if process.poll() is None:
                process.terminate()
            raise
    print(f"\nPrompt gốc\n{prompt}\n\nVăn bản hoàn chỉnh\n{prompt}{model.decode(generated)}")
    print(f"Token ID đầu ra  {generated}\nDừng vì {STOP[reason]}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("prompt", nargs="?", help="Văn bản đầu vào, mặc định hỏi trong terminal")
    parser.add_argument("-n", "--max-new-tokens", type=int, default=3, metavar="N",
                        help="Số token sinh tối đa, mặc định 3")
    parser.add_argument("--tokenizer", type=Path, help="Đường dẫn tokenizer.json cục bộ")
    parser.add_argument("--prepare", action="store_true", help="Chỉ chuẩn bị chương trình mô phỏng")
    args = parser.parse_args()
    if not 1 <= args.max_new_tokens <= 512:
        parser.error("--max-new-tokens phải từ 1 đến 512")
    try:
        if args.prepare:
            binary, _ = prepare()
            print(f"Đã chuẩn bị {binary}")
            return 0
        prompt = args.prompt if args.prompt is not None else input("Nhập prompt > ")
        if not prompt.strip():
            raise ValueError("Prompt cần có ít nhất một ký tự ngoài khoảng trắng.")
        model = tokenizer(args.tokenizer)
        ids = model.encode(prompt, add_special_tokens=False).ids
        if not 1 <= len(ids) <= 512:
            raise ValueError(f"Prompt có {len(ids)} token. Lõi hỗ trợ từ 1 đến 512.")
        print(f"Token ID đầu vào ({len(ids)})  {ids}", flush=True)
        binary, image = prepare()
        print("Đang chạy mô phỏng RTL. Kết quả hiện dần theo từng token.", flush=True)
        generate(binary, image, model, ids, args.max_new_tokens, prompt=prompt)
        return 0
    except KeyboardInterrupt:
        print("\nĐã dừng demo.", file=sys.stderr)
        return 130
    except (ValueError, OSError, EOFError) as error:
        print(f"Lỗi demo. {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
