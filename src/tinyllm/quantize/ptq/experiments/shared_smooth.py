"""Kiểm tra vector smoothing dùng chung cho (Q, K, V) và (gate, up) trên contract số nguyên v1.

Chỉ đổi cách tính vector s: Q/K/V cùng đầu vào nên dùng chung một s, gate/up cũng vậy; s dùng
`weight_max` là max theo kênh vào trên các ma trận W ghép của nhóm (cách của SmoothQuant gốc). Mọi thứ
còn lại giữ nguyên contract v1: W8A12KV8, alpha 0,5, độ rộng từng boundary, hàm phi tuyến, M16.
Chỉ dùng dữ liệu train để calibrate và chỉ chấm trên selection; không mở heldout.
Biến thể `--fold` bỏ hẳn bước quantize A12 ở bộ cấp (spec §4.5.2): boundary nguồn của mỗi Linear
(đầu ra RMSNorm, context, tích hai nhánh FFN) được đặt thành A12 theo kênh với scale `s*delta_A`, nên
smoothing được gộp vào RMSNorm/PV/product và hệ số ở bộ cấp đúng bằng 1.
Artifact `--fold` là artifact của contract v2.0: dùng R192, bảng SiLU trực tiếp, Softmax D·E8
và 8 bit lẻ khi căn hai nhánh residual. Gate chấm bằng `ptq.evaluation.fast --mode full`; `--fold verify` chạy các
kiểm tra cứng còn lại. `full`/`qualify` chỉ dành cho artifact không gộp (mốc v1.1, IndexSoftmax P12).
Lệnh con: calibrate, intermediate, prepare, structure, full, qualify, verify.
"""
import argparse
from copy import deepcopy
import gc
import time
from pathlib import Path

import torch
from safetensors.torch import load_file

from ptq import ROOT
from ptq.calibration import calibrate, intermediate
from ptq.reference.fp32 import configure_runtime, read_json, write_json
from ptq.experiments.a8_variants import candidate_config, check_mac
from ptq.contract.runtime import load_prepared_contract, multiply_shift
from ptq.contract.fast_runtime import load_fast_contract
from ptq.contract.softmax import DIRECT_E8
from ptq.contract.rms_silu import R192, SILU_LUT
from ptq.contract.search import (ArtifactCampaign, ArtifactCompiler, PIQA_MINIMUM_CORRECT, atomic_json,
                                 qualification_gates)
from ptq.evaluation.selection import PIQA_MINIMUM_V11, selection_digest
from ptq.calibration.fake_quant import PTQAdapter, smooth_scale
from ptq.experiments.finalize import greedy

BASE = ROOT/"candidates/w8a12kv8_smoothquant"
V1_CAMPAIGN = ROOT/"results/numerical/contract_improvement/campaign.json"
NAME = "w8a12kv8_smoothquant_shared"
CALIBRATION = ROOT/"calibration/shared_smooth"
RESULTS = ROOT/"results/numerical/shared_smooth"
ARTIFACT = RESULTS/"artifact"
ARTIFACT_FOLD = RESULTS/"artifact_fold"
FOLD_NAME = NAME + "_fold_d_e8_r192_silu_lut_g8"  # candidate của contract v2.0
IDENTITY = (32768, 15)  # compile(1.0) với M16: RNE(q*32768/2^15) = q
THREADS = 8
# Suffix của Linear dùng chung một đầu vào; mỗi nhóm có chung một vector s.
GROUPS = ((".self_attn.q_proj", ".self_attn.k_proj", ".self_attn.v_proj"),
          (".mlp.gate_proj", ".mlp.up_proj"))


def group_names(layer_prefix):
    return [[layer_prefix + suffix for suffix in group] for group in GROUPS]


def shared_group_scale(activation_maxima, weights, alpha):
    """s của một nhóm: max|x| theo kênh (đã đồng nhất giữa các Linear) và max|W| theo kênh trên mọi Linear."""
    first = activation_maxima[0]
    if any(not torch.equal(first, other) for other in activation_maxima[1:]):
        raise ValueError("Các Linear cùng nhóm phải có cùng thống kê activation")
    weight_max = torch.stack([w.detach().abs().amax(dim=0) for w in weights]).amax(dim=0)
    scale = smooth_scale(first, weight_max, alpha)
    if not torch.isfinite(scale).all() or not torch.all(scale > 0):
        raise ValueError("Vector smoothing dùng chung không hợp lệ")
    return scale.detach().cpu().contiguous()


class SharedSmoothAdapter(PTQAdapter):
    """PTQAdapter với một s chung cho mỗi nhóm Linear cùng đầu vào."""
    def finalize_smoothquant(self, alpha=None):
        report = super().finalize_smoothquant(alpha)  # kiểm đủ thống kê, alpha vô hướng
        alpha = self.smooth["alpha"]
        if isinstance(alpha, dict):
            raise ValueError("Smoothing dùng chung chỉ hỗ trợ một alpha")
        for layer in range(self.model_layers):
            prefix = f"model.layers.{layer}"
            for names in group_names(prefix):
                scale = shared_group_scale([self.smooth_stats[n].to(self.weights[n + ".weight"].device)
                                            for n in names],
                                           [self.weights[n + ".weight"] for n in names], float(alpha))
                for name in names:
                    self.smooth_scales[name] = scale.clone()
                    report[name].update({"min": float(scale.min()), "max": float(scale.max()),
                                         "unit_scale_channels": int((scale == 1).sum()),
                                         "shared_with": [n for n in names if n != name]})
        return report

    @property
    def model_layers(self):
        return len({name.split(".")[2] for name in self.weights if name.startswith("model.layers.")})


def shared_config():
    config = deepcopy(read_json(BASE/"config.json"))
    config["name"] = NAME
    config["smoothquant"]["shared_groups"] = [[s.lstrip(".") for s in group] for group in GROUPS]
    return config


def calibrate_shared(args):
    CALIBRATION.mkdir(parents=True, exist_ok=True)
    write_json(CALIBRATION/"config.json", shared_config())
    calibrate.PTQAdapter = SharedSmoothAdapter  # dùng đúng luồng calibrate chuẩn với adapter dùng chung s
    calibrate.calibrate(argparse.Namespace(
        data_dir=ROOT/"data", cache_dir=args.cache_dir, offline=args.offline, threads=THREADS,
        config=CALIBRATION/"config.json", output_dir=CALIBRATION))


def intermediate_shared(args):
    RESULTS.mkdir(parents=True, exist_ok=True)
    intermediate.calibrate(argparse.Namespace(
        data_dir=ROOT/"data", cache_dir=args.cache_dir, output_dir=RESULTS, candidate=CALIBRATION,
        offline=args.offline, threads=THREADS))


def linear_producers(layers):
    """Boundary nguồn → Linear dùng nó (Linear đầu tiên của nhóm đại diện cho scale chung)."""
    producers = {"model.norm.output": "lm_head"}
    for layer in range(layers):
        prefix = f"model.layers.{layer}"
        producers.update({prefix+".input_layernorm.output": prefix+".self_attn.q_proj",
                          prefix+".post_attention_layernorm.output": prefix+".mlp.gate_proj",
                          prefix+".self_attn.context": prefix+".self_attn.o_proj",
                          prefix+".mlp.gate_product": prefix+".mlp.down_proj"})
    return producers


def fold_points(config, baseline, layers):
    """Đặt boundary nguồn thành A12 với scale s*delta_A của Linear nhận: smoothing gộp vào khối tạo ra nó."""
    config = deepcopy(config)
    for source, linear in linear_producers(layers).items():
        smoothing = baseline.smooth_scales.get(linear, torch.tensor(1.)).double()
        scale = smoothing*baseline.points[linear+".input"].fq.scale.double()
        config["points"][source] = ({"bits": 12, "scale": float(scale)} if scale.numel() == 1
                                    else {"bits": 12, "scale": scale.tolist(), "axis": -1})
    config["name"] = NAME + "_fold"
    return config


def prepare_shared(args):
    torch.set_num_threads(THREADS)
    output = ARTIFACT_FOLD if args.fold else ARTIFACT
    for stale in ("config.json", "coefficients.safetensors", "weights.safetensors"):
        (output/stale).unlink(missing_ok=True)
    started = time.monotonic()
    compiler = ArtifactCompiler(argparse.Namespace(
        output_dir=output, cache_dir=args.cache_dir, offline=args.offline, candidate_dir=CALIBRATION,
        statistics_path=RESULTS/"intermediate_calibration.json", kv_scale_source=None))
    config = candidate_config(NAME)
    if args.fold:
        config = fold_points(config, compiler.baseline, len(compiler.model.model.layers))
        config["nonlinear"] = {**config["nonlinear"], "softmax": dict(DIRECT_E8),
                               "rms": dict(R192), "silu": dict(SILU_LUT), "residual": {"guard_bits": 8}}
        config["contract_version"] = "2.0"
        config["name"] = FOLD_NAME
    path = compiler.prepare_artifact(config, output, compiler.shared_weights)
    result = {"config": path.relative_to(RESULTS).as_posix(),
              "preparation_seconds": round(time.monotonic()-started, 1)}
    if not args.fold:  # ContractAdapter không mô phỏng context theo kênh; MAC Linear giống biến thể gốc
        result["check_mac"] = check_mac(compiler, config)
    report_path = RESULTS/"campaign.json"
    report = read_json(report_path) if report_path.exists() else {}
    report["artifact_fold" if args.fold else "artifact"] = result
    atomic_json(report_path, report)
    print(f"PREPARED {config['name']}: {result}", flush=True)


def smoothing_pairs(coefficients, layer, names):
    """(M, shift) smoothing của từng Linear trong nhóm; M, shift là tensor theo kênh vào."""
    return [(coefficients[f"model.layers.{layer}{n}.smooth.M"], coefficients[f"model.layers.{layer}{n}.smooth.shift"])
            for n in names]


def structure_report(args):
    """Kiểm tra cấu trúc: hệ số smoothing và scale A12 của cùng nhóm phải giống nhau từng bit."""
    artifact = ARTIFACT_FOLD if args.fold else ARTIFACT
    config = read_json(artifact/"config.json")
    coefficients = load_file(str(artifact/config["coefficients"]), device="cpu")
    qparams = load_file(str(CALIBRATION/"qparams.safetensors"), device="cpu")
    layers = config["model"]["layers"]
    problems, shifts = [], {}
    for layer in range(layers):
        for group in GROUPS:
            pairs = smoothing_pairs(coefficients, layer, group)
            for (m, s), name in zip(pairs[1:], group[1:]):
                if not (torch.equal(m, pairs[0][0]) and torch.equal(s, pairs[0][1])):
                    problems.append(f"layer {layer}: smoothing {name} khác {group[0]}")
            scales = [qparams[f"model.layers.{layer}{n}.input.scale"] for n in group]
            if any(not torch.equal(scale, scales[0]) for scale in scales[1:]):
                problems.append(f"layer {layer}: scale A12 khác nhau trong nhóm {group}")
        for suffix in (".self_attn.q_proj", ".self_attn.k_proj", ".self_attn.v_proj", ".self_attn.o_proj",
                       ".mlp.gate_proj", ".mlp.up_proj", ".mlp.down_proj"):
            _, shift = smoothing_pairs(coefficients, layer, [suffix])[0]
            low, high = int(shift.min()), int(shift.max())
            key = suffix.rsplit(".", 1)[-1]
            old = shifts.get(key, (low, high))
            shifts[key] = (min(old[0], low), max(old[1], high))
    mantissa = {}
    for suffix in (".self_attn.q_proj", ".self_attn.k_proj", ".self_attn.v_proj", ".mlp.gate_proj", ".mlp.up_proj"):
        values = torch.cat([coefficients[f"model.layers.{layer}{suffix}.smooth.M"].flatten() for layer in range(layers)])
        mantissa[suffix.rsplit(".", 1)[-1]] = (int(values.min()), int(values.max()))
    if args.fold:  # mọi hệ số ở bộ cấp phải là phép đồng nhất, kể cả O, down và LM head
        names = sorted({key.removesuffix(".smooth.M") for key in coefficients if key.endswith(".smooth.M")})
        for name in names:
            m, s = coefficients[name+".smooth.M"], coefficients[name+".smooth.shift"]
            if not (torch.all(m == IDENTITY[0]) and torch.all(s == IDENTITY[1])):
                problems.append(f"{name}: hệ số bộ cấp khác đồng nhất")
        probe = torch.arange(-2048, 2048, dtype=torch.int64)
        if not torch.equal(multiply_shift(probe, torch.tensor(IDENTITY[0]), torch.tensor(IDENTITY[1])), probe):
            problems.append("multiply_shift(32768, 15) không phải đồng nhất trên miền A12")
        sources = {name: config["linear_input_sources"][name] for name in names}
        widths = {source: config["formats"][source]["bits"] for source in set(sources.values())}
        if any(bits != 12 for bits in widths.values()):
            problems.append("boundary nguồn của Linear chưa phải A12")
    result = {"layers": layers, "problems": problems, "pass": not problems,
              "smooth_shift_range": shifts, "smooth_M_range": mantissa}
    if args.fold:
        result["identity_feed_linears"] = len(names)
    report_path = RESULTS/"campaign.json"
    report = read_json(report_path) if report_path.exists() else {}
    report["structure_fold" if args.fold else "structure"] = result
    atomic_json(report_path, report)
    print(f"STRUCTURE pass={result['pass']} problems={len(problems)}", flush=True)
    print(f"  shift ranges: {shifts}", flush=True)
    print(f"  M ranges: {mantissa}", flush=True)
    return result


class SharedCampaign(ArtifactCampaign):
    """Tái dùng ppl/piqa/cache/_full_ppl của ArtifactCampaign; bỏ điều kiện tiên quyết của campaign cũ."""
    def __init__(self, args):
        self.args = args
        self.root = RESULTS
        self.path = RESULTS/"campaign.json"
        self.report = read_json(self.path) if self.path.exists() else {}
        artifact = ARTIFACT_FOLD if self.fold else ARTIFACT
        self.digest = selection_digest(artifact/"config.json", [
            Path(__file__), ROOT/"ptq/contract/search.py", ROOT/"ptq/evaluation/metrics.py",
            ROOT/"ptq/experiments/finalize.py", ROOT/"ptq/contract/fast_runtime.py",
            ROOT/"results/ptq/fp32.json"])
        self.threads = THREADS
        torch.set_num_threads(self.threads)
        self.started = time.monotonic()
        self.report.update({"backend": "artifact_only_integer_code_execution; PyTorch CPU FP64 exact-code GEMM",
                            "threads": self.threads, "heldout_used": False})

    @property
    def fold(self):
        return bool(getattr(self.args, "fold", False))

    def key(self, name):
        return name + "_fold" if self.fold else name

    def runtime(self):
        return load_prepared_contract((ARTIFACT_FOLD if self.fold else ARTIFACT)/"config.json")

    def run_full(self):
        key = self.key("full_result")
        # Old reports have no payload identity. Never carry their completed scores into a new run.
        if self.report.get(key, {}).get("digest") != self.digest:
            self.report[key] = {"name": self.key(NAME), "digest": self.digest}
            self.report.pop(self.key("qualification"), None)
        owner = self.report[key]
        runtime = self.runtime()
        with torch.inference_mode():
            row = self._full_ppl(runtime, owner, self.selection)
        if row["windows"] != 64 or row["tokens"] != 32704:
            raise RuntimeError(f"Full64 chưa đủ: {row['windows']} cửa sổ, {row['tokens']} target")
        owner["ppl_ratio_vs_fp32"] = row["ppl"]/self.reference["ppl"]["ppl"]
        owner["relative_ppl_increase_vs_fp32"] = owner["ppl_ratio_vs_fp32"] - 1
        owner["ppl_gate_pass"] = owner["ppl_ratio_vs_fp32"] <= 1.05
        self.save()
        print(f"FULL64 {self.key(NAME)} PPL={row['ppl']:.10f} ({owner['relative_ppl_increase_vs_fp32']:+.4%}) "
              f"gate={'PASS' if owner['ppl_gate_pass'] else 'FAIL'}", flush=True)

    def run_verify(self):
        """Kiểm tra cứng của v2.0 ngoài Fast Eval: runtime tham chiếu khớp runtime nhanh, cache, greedy, nạp lại."""
        path = ARTIFACT_FOLD/"config.json"
        reference = load_prepared_contract(path)
        if reference.config["name"] != FOLD_NAME or not (reference.r192 and reference.direct_silu
                                                         and reference.softmax_direct_e8
                                                         and reference.residual_guard == 8):
            raise ValueError("expected the prepared v2.0 artifact")
        fast = load_fast_contract(path)
        codes = lambda r, ids: r(input_ids=torch.tensor([ids]), attention_mask=torch.ones((1, len(ids)), dtype=torch.long),
                                 use_cache=False).logit_codes.clone()
        probes = [self.selection[0]["input_ids"], self.selection[1]["input_ids"][:96]]
        row = {"name": FOLD_NAME, "digest": self.digest}
        with torch.inference_mode():
            reference_codes = [codes(reference, ids) for ids in probes]
            fast_codes = [codes(fast, ids) for ids in probes]
            _, cache_codes, prefix = fast.cached_outputs(probes[1], 32, verify_prefix=True)
            _, ref_cache_codes, ref_prefix = reference.cached_outputs(probes[1], 32, verify_prefix=True)
            del reference
            gc.collect()
            prompts = [record["input_ids"][:32] for record in self.selection[:2]]
            row["greedy"] = greedy(fast, self.tokenizer, prompts, max_new=32)
            del fast
            gc.collect()
            reloaded = load_fast_contract(path)
            reload_codes = codes(reloaded, probes[1])
        checks = {"reference_vs_fast_full_codes_equal": all(torch.equal(a, b) for a, b in zip(reference_codes, fast_codes)),
                  "cache_codes_equal_full": torch.equal(cache_codes, fast_codes[1][0])
                                            and torch.equal(ref_cache_codes, cache_codes),
                  "cache_prefix_preserved": prefix is True and ref_prefix is True,
                  "reload_bitwise_equal": torch.equal(reload_codes, fast_codes[1]),
                  "greedy_bounded": len(row["greedy"]) == 2 and all(len(i["generated_ids"]) <= 32 for i in row["greedy"])}
        row.update({"probes": ["selection 0, 512 token", "selection 1, 96 token (cache prefill 32)"],
                    "checks": checks, "status": "passed" if all(checks.values()) else "failed",
                    "heldout_evaluated": False})
        self.report["verify_v2"] = row
        self.save()
        print(f"VERIFY {FOLD_NAME} status={row['status']} {checks}", flush=True)
        if row["status"] != "passed":
            raise RuntimeError("failed artifact verification")

    def run_qualify(self):
        owner = self.report.get(self.key("full_result"), {})
        if owner.get("digest") != self.digest:
            raise RuntimeError("Cần chạy lại full với đúng artifact và dữ liệu hiện tại")
        full = owner.get("full_ppl", {})
        if full.get("status") != "complete":
            raise RuntimeError("cần Full64 trước khi qualify")
        runtime = self.runtime()
        row = self.report.setdefault(self.key("qualification"), {"name": self.key(NAME)})
        with torch.inference_mode():
            piqa = self.piqa(runtime, row, "piqa", self.questions)
            cache = self.cache(runtime, row, "cache", self.selection, self.cases)
            if "greedy" not in row:
                prompts = [record["input_ids"][:32] for record in self.selection[:2]]
                row["greedy"] = greedy(runtime, self.tokenizer, prompts, max_new=32)
            if row.get("reload", {}).get("status") != "passed":
                probe = self.selection[0]["input_ids"][:96]
                tensor = lambda r: r(input_ids=torch.tensor([probe]), attention_mask=torch.ones((1, 96), dtype=torch.long),
                                     use_cache=False).logit_codes.clone()
                full_codes = tensor(runtime)
                _, cache_codes, prefix = runtime.cached_outputs(probe, 32, verify_prefix=True)
                del runtime
                gc.collect()
                reloaded = self.runtime()
                reload_full = tensor(reloaded)
                _, reload_cache, reload_prefix = reloaded.cached_outputs(probe, 32, verify_prefix=True)
                checks = {"full_codes_bitwise_equal": torch.equal(reload_full, full_codes),
                          "cache_codes_bitwise_equal": torch.equal(reload_cache, cache_codes),
                          "cache_prefix_preserved": prefix is True and reload_prefix is True}
                row["reload"] = {**checks, "status": "passed" if all(checks.values()) else "failed"}
        gates = qualification_gates(full["ppl"], piqa["correct"], cache["regimes"], self.reference["ppl"]["ppl"],
                                    piqa_minimum=PIQA_MINIMUM_V11 if self.fold else PIQA_MINIMUM_CORRECT)
        hard = {"full_ppl_coverage": full["windows"] == 64 and full["tokens"] == 32704,
                "piqa_coverage": piqa["questions"] == 919 and piqa["choices"] == 1838,
                "cache_coverage": len(cache["runs"]) == 16,
                "full_cache_codes_equal": all(item["logit_codes_bitwise_equal"] for item in cache["runs"]),
                "cache_prefix_preserved": all(item["cache_prefix_preserved"] for item in cache["runs"]),
                "reload_bitwise_equal": row["reload"]["status"] == "passed",
                "greedy_bounded": len(row["greedy"]) == 2 and all(len(i["generated_ids"]) <= 32 for i in row["greedy"])}
        row.update({"gates": gates, "hard_checks": hard, "heldout_evaluated": False,
                    "status": "software_selection_qualified" if gates["pass"] and all(hard.values())
                    else "rejected_quality_or_numerical_gate"})
        self.save()
        print(f"QUALIFY {self.key(NAME)} status={row['status']} PIQA={piqa['correct']}/919 "
              f"cache32={cache['regimes']['32']['ppl']:.6f} cache448={cache['regimes']['448']['ppl']:.6f}", flush=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--cache-dir", type=Path, default=ROOT/".cache/huggingface")
    parser.add_argument("--fold", action="store_true", help="bỏ quantize A12 ở bộ cấp (spec §4.5.2)")
    parser.add_argument("command", choices=("calibrate", "intermediate", "prepare", "structure", "full", "qualify",
                                            "verify"))
    args = parser.parse_args(argv)
    if args.fold and args.command in ("full", "qualify"):
        parser.error("artifact --fold (v2.0) chấm gate bằng `ptq.evaluation.fast --mode full`, rồi `--fold verify`")
    if args.command == "verify" and not args.fold:
        parser.error("verify chỉ dành cho artifact --fold (v2.0)")
    if args.command == "calibrate":
        calibrate_shared(args)
    elif args.command == "intermediate":
        intermediate_shared(args)
    elif args.command == "structure":
        if not structure_report(args)["pass"]:
            return 1
    elif args.command == "prepare":
        configure_runtime()
        prepare_shared(args)
    else:
        configure_runtime()
        campaign = SharedCampaign(args)
        {"full": campaign.run_full, "qualify": campaign.run_qualify, "verify": campaign.run_verify}[args.command]()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
