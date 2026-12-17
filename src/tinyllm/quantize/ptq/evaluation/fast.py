"""Fast accuracy evaluation of integer-contract variants (screen and full gate protocol of contract §14.3).

A variant is a factory ``factory(config_path) -> runtime`` returning a ``FastContractRuntime``
(or subclass) instance; the default is the v2.0 artifact. Modes:

* quick4/quick8/quick16: nested PPL-only prefixes of the screen windows.
* ``screen``: 16 selection windows (every 4th of the 64), a fixed PIQA subset (every 4th of the
  919 questions -> 230), and cache cases 0 and 4 in both regimes. Reports paired deltas against the
  stored baseline (``results/nonlinear/fasteval/baseline_v2.json``) when it exists.
* ``full``: the gate protocol introduced in v1.3 and kept in v2.0 (key ``pass_v1_3``): Full64 PPL, PIQA 919 and KV64 decode PPL (prefill 32/448, decode 64,
  on all 64 windows, scored from the Full64 rows). The 8 cache cases are run with real cached decode as
  hard checks (logit codes equal to the full forward, prefix kept). Greedy/reload checks are not repeated.
  ``--fp32-kv64`` writes the FP32 KV64 reference used by the gate.

Scoring reproduces ``ptq.evaluation.metrics.score_targets`` on identical logit rows. PIQA batches trees of similar
length after an exactness check against the plain full-forward path. ``--piqa-path full`` forces the plain path.
Selection data only; heldout is never opened.

Example (from quantize/):
  ../.venv/bin/python -m ptq.evaluation.fast --variant ptq.contract.fast_runtime:load_fast_contract \
      --mode screen --out results/local/v11_screen.json
"""
import argparse
import importlib
import inspect
import json
import math
import os
import time
from pathlib import Path

import torch
import torch.nn.functional as F

from ptq import ROOT
from ptq.contract import fast_runtime
from ptq.evaluation.selection import PIQA_MINIMUM_V11 as PIQA_MINIMUM_CORRECT, selection_digest
from ptq.reference.fp32 import configure_runtime

ARTIFACT = ROOT/"results/numerical/shared_smooth/artifact_fold/config.json"
BASELINE = ROOT/"results/nonlinear/fasteval/baseline_v2.json"
FP32_KV64 = ROOT/"results/nonlinear/fasteval/fp32_kv64.json"
FP32_PPL = 22.574714201210707          # results/ptq/fp32.json ppl.ppl
CACHE_PPL_REFERENCES = {"32": 26.676072498453824, "448": 12.019438254052904}  # ptq.contract.search, 8 cases
KV_PREFILLS = (32, 448)                # numerical_contract.md §14.3: KV64 gate, 64 decode targets each
KV_DECODE = 64
GATE_LIMIT, RELAXED_LIMIT = 1.05, 1.08
QUICK = {"quick4": 4, "quick8": 8, "quick16": 16}
SCREEN_WINDOWS = tuple(range(0, 64, 4))
SCREEN_PIQA_STRIDE = 4
SCREEN_CACHE_CASES = (0, 4)
PIQA_CHECK_QUESTIONS = 3


def read_json(path):
    with open(path, encoding="utf-8") as stream:
        return json.load(stream)


def write_json(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix+".tmp")
    tmp.write_text(json.dumps(value, indent=1), encoding="utf-8")
    os.replace(tmp, path)


def score_rows(rows, targets):
    """Same arithmetic as ptq.evaluation.metrics.score_targets on rows [start-1, stop-1)."""
    rows = torch.as_tensor(rows)
    if not torch.isfinite(rows).all():
        raise ValueError("Logits có NaN/Inf")
    losses = F.cross_entropy(rows, torch.tensor(targets, dtype=torch.long), reduction="none")
    return float(losses.double().sum())


def load_variant(spec):
    module_name, _, attr = spec.partition(":")
    return getattr(importlib.import_module(module_name), attr or "load_fast_contract")


def kv_rows(logits, ids):
    """Decode NLL of each KV regime from full-forward rows: targets p..p+63 use rows p-1..p+62.

    Equal to cached decode because cached logit codes are bit-equal to the full forward (hard check)."""
    if len(ids) < max(KV_PREFILLS)+KV_DECODE:
        return None
    return {str(p): score_rows(logits[p-1:p-1+KV_DECODE], ids[p:p+KV_DECODE]) for p in KV_PREFILLS}


def kv64(rows):
    """Aggregate KV decode PPL per regime over the windows that carry ``kv`` rows."""
    rows = [r for r in rows if r.get("kv")]
    out = {}
    for p in KV_PREFILLS:
        nll = sum(r["kv"][str(p)] for r in rows)
        out[str(p)] = {"windows": len(rows), "tokens": KV_DECODE*len(rows), "nll": nll,
                       "ppl": math.exp(nll/(KV_DECODE*len(rows))) if rows else float("nan")}
    return out


def fp32_kv64_reference(path=FP32_KV64, cache_dir=None):
    """FP32 KV64 reference on all 64 selection windows (same rows and scorer as the gate)."""
    from ptq.reference import fp32
    configure_runtime()
    model, _ = fp32.load_model(fp32.source_snapshot(cache_dir or ROOT/".cache/huggingface", True))
    selection = read_json(ROOT/"data/wikitext_selection.json")
    rows = []
    with torch.inference_mode():
        for record in selection:
            ids = record["input_ids"]
            logits = model(input_ids=torch.tensor([ids])).logits[0]
            rows.append({"id": record["id"], "kv": kv_rows(logits, ids)})
    result = {"source": "ptq.evaluation.fast --fp32-kv64 (FP32 eager CPU, full forward per window)",
              "regimes": kv64(rows), "per_window": rows, "heldout_used": False}
    write_json(path, result)
    return result


def baseline_from_result(result, path=BASELINE):
    """Store a completed full evaluation as the paired-comparison baseline."""
    if result.get("mode") != "full" or result.get("status") != "complete":
        raise ValueError("only a completed full evaluation can become the baseline")
    if (result["identity"].get("contract_version") != "2.0" or result.get("heldout_used") is not False
            or not result.get("gates", {}).get("pass_v1_3")
            or result["identity"]["factory"] != ["ptq.contract.fast_runtime", "load_fast_contract"]):
        raise ValueError("expected a passing v2.0 artifact evaluation on selection")
    baseline = {
        "source": result["identity"], "contract": "v2.0 artifact_fold",
        "full64": {k: result["ppl"][k] for k in ("ppl", "nll", "tokens")} | {
            "per_window": [{"id": r["id"], "nll": r["nll"], "tokens": r["tokens"], "kv": r["kv"]}
                           for r in result["ppl"]["per_window"]]},
        "kv64": result["kv64"], "gates": result["gates"],
        "piqa": {"correct": result["piqa"]["correct"],
                 "per_question": [{k: r[k] for k in ("id", "label", "prediction", "log_likelihoods", "correct")}
                                  for r in result["piqa"]["per_question"]]},
        "cache": {"regimes": {k: v["ppl"] for k, v in result["cache"]["regimes"].items()},
                  "runs": [{k: r[k] for k in ("id", "prefill", "nll", "tokens")} for r in result["cache"]["runs"]]},
    }
    write_json(path, baseline)
    return baseline


def paired_ppl(rows, baseline):
    """Per-window paired delta of mean NLL per token vs baseline: mean, SE, wins, PPLs."""
    base = {r["id"]: r for r in baseline["full64"]["per_window"]}
    deltas = [(r["nll"]-base[r["id"]]["nll"])/r["tokens"] for r in rows]
    n = len(deltas)
    mean = sum(deltas)/n
    se = math.sqrt(sum((d-mean)**2 for d in deltas)/(n-1)/n) if n > 1 else float("nan")
    tokens = sum(r["tokens"] for r in rows)
    variant_nll = sum(r["nll"] for r in rows)
    base_nll = sum(base[r["id"]]["nll"] for r in rows)
    weighted = (variant_nll-base_nll)/tokens
    return {"windows": n, "tokens": tokens, "ppl": math.exp(variant_nll/tokens),
            "baseline_ppl_same_windows": math.exp(base_nll/tokens),
            "delta_mean_nll_per_window": mean, "delta_se": se,
            "delta_token_weighted": weighted, "windows_better": sum(d < 0 for d in deltas),
            "windows_equal": sum(d == 0 for d in deltas),
            "projected_full64_ppl_estimate": baseline["full64"]["ppl"]*math.exp(weighted)}


class Evaluator:
    def __init__(self, runtime, *, threads, piqa_path="packed", batch_size=4, log=print,
                 windows=None, questions=None, cases=None):
        self.batch_size = batch_size
        self.full_references = {}
        self.runtime = runtime
        self.threads = threads
        self.piqa_path = piqa_path
        self.log = log
        self.selection = read_json(ROOT/"data/wikitext_selection.json") if windows is None else windows
        self.questions = read_json(ROOT/"data/piqa_selection.json") if questions is None else questions
        self.cases = read_json(ROOT/"data/cache_cases.json") if cases is None else cases

    # ---- PPL ----
    def ppl(self, indices, previous=(), cache_cases=()):
        by_id = {r["id"]: r for r in previous}
        reused = 0
        # Reuse only a full forward with the same input length as a cache case.
        keep = {(self.cases[i]["selection_index"], r["input_length"]): r["prefill"]
                for i in cache_cases for r in self.cases[i]["regimes"]}
        rows, started = [], time.monotonic()
        for count, index in enumerate(indices, 1):
            record = self.selection[index]
            if record["id"] in by_id:
                rows.append(by_id[record["id"]])
                reused += 1
                continue
            ids = record["input_ids"]
            logits, codes = self.runtime.forward_rows(ids)
            key = index, len(ids)
            if key in keep:
                start = keep[key]
                self.full_references[key] = (codes, score_rows(logits[start-1:-1], ids[start:]))
            rows.append({"id": record["id"], "nll": score_rows(logits[:-1], ids[1:]), "tokens": len(ids)-1,
                         "kv": kv_rows(logits, ids)})
            del logits, codes
            if count % 8 == 0:
                self.log(f"PPL {count}/{len(indices)} {time.monotonic()-started:.0f}s")
        nll = sum(r["nll"] for r in rows)
        tokens = sum(r["tokens"] for r in rows)
        return {"windows": len(rows), "reused": reused, "nll": nll, "tokens": tokens, "ppl": math.exp(nll/tokens),
                "per_window": rows, "seconds": round(time.monotonic()-started, 1)}

    # ---- PIQA ----
    @staticmethod
    def _packing(record):
        """Packed token list [prefix, suffix0, suffix1] with positions, tree mask and row map."""
        choices = [c["input_ids"] for c in record["choices"]]
        starts = [c["answer_start"] for c in record["choices"]]
        shared = 0
        while shared < min(map(len, choices)) and choices[0][shared] == choices[1][shared]:
            shared += 1
        prefix = min(shared, min(map(len, choices))-1)
        ids, positions, owner = list(choices[0][:prefix]), list(range(prefix)), [-1]*prefix
        for index, choice in enumerate(choices):
            ids += choice[prefix:]
            positions += list(range(prefix, len(choice)))
            owner += [index]*(len(choice)-prefix)
        total = len(ids)
        own = torch.tensor(owner)
        pos = torch.tensor(positions)
        query_owner, key_owner = own[:, None], own[None, :]
        allowed = ((key_owner == -1) | (key_owner == query_owner)) & (pos[None, :] <= pos[:, None])
        rows, spans = [], []
        for index, choice in enumerate(choices):
            packed_rows = [i for i in range(total) if (owner[i] in (-1, index))]
            needed = packed_rows[starts[index]-1:len(choice)-1]
            spans.append((len(rows), len(rows)+len(needed)))
            rows += needed
        return ids, positions, allowed, rows, spans

    def _piqa_scores_full(self, record):
        out = []
        for choice in record["choices"]:
            ids, start = choice["input_ids"], choice["answer_start"]
            logits, codes = self.runtime.forward_rows(ids, list(range(start-1, len(ids)-1)))
            out.append((score_rows(logits, ids[start:]), codes))
        return out

    def _packed_group(self, indices):
        packs = [self._packing(self.questions[i]) for i in indices]
        if len(indices) == 1:
            logits, codes = self.runtime.packed_forward(*packs[0][:4])
        else:
            logits, codes = self.runtime.packed_batch(packs)
        offset = 0
        for i, pack in zip(indices, packs):
            out = []
            for choice, (lo, hi) in zip(self.questions[i]["choices"], pack[4]):
                target = choice["input_ids"][choice["answer_start"]:]
                region = slice(offset+lo, offset+hi)
                out.append((score_rows(logits[region], target), codes[region]))
            yield i, out
            offset += len(pack[3])

    def piqa(self, indices, previous=(), *, stop_on_fail=False):
        started = time.monotonic()
        path = self.piqa_path
        check = {"questions": 0, "codes_equal": True}
        batch = 1 if self.runtime.token0 else self.batch_size
        if path == "packed":
            probe = indices[:PIQA_CHECK_QUESTIONS]
            for start in range(0, len(probe), batch):
                for index, packed in self._packed_group(probe[start:start+batch]):
                    full = self._piqa_scores_full(self.questions[index])
                    check["questions"] += 1
                    if not all(torch.equal(a[1], b[1]) and a[0] == b[0] for a, b in zip(full, packed)):
                        check["codes_equal"] = False
            if not check["codes_equal"]:
                self.log("Packed PIQA mismatch, using plain forward")
                path = "full"
                previous = ()
        by_id = {r["id"]: r for r in previous}
        rows = {i: by_id[self.questions[i]["id"]] for i in indices if self.questions[i]["id"] in by_id}
        reused = len(rows)
        todo = [i for i in indices if i not in rows]
        if path == "packed":
            todo.sort(key=lambda i: len(self._packing(self.questions[i])[0]))
        else:
            batch = 1
        errors = sum(not row["correct"] for row in rows.values())
        for start in range(0, len(todo), batch):
            group = todo[start:start+batch]
            scored = (self._packed_group(group) if path == "packed" else
                      [(group[0], self._piqa_scores_full(self.questions[group[0]]))])
            for i, answers in scored:
                record = self.questions[i]
                scores = [-nll for nll, _ in answers]
                if len(scores) != 2 or not all(math.isfinite(s) for s in scores):
                    raise ValueError("Cần hai điểm hữu hạn")
                prediction = int(scores[1] > scores[0])
                rows[i] = {"id": record["id"], "label": record["label"], "prediction": prediction,
                           "log_likelihoods": scores, "correct": prediction == record["label"]}
                errors += not rows[i]["correct"]
            if len(rows) % 100 < len(group):
                self.log(f"PIQA {len(rows)}/{len(indices)} {time.monotonic()-started:.0f}s")
            if stop_on_fail and errors > 919 - PIQA_MINIMUM_CORRECT:
                break
        ordered = [rows[i] for i in indices if i in rows]
        correct = sum(r["correct"] for r in ordered)
        return {"questions": len(ordered), "correct": correct, "accuracy": correct/len(ordered),
                "path": path, "packed_check": check, "per_question": ordered, "reused": reused,
                "seconds": round(time.monotonic()-started, 1)}

    @torch.inference_mode()
    def _cache_group(self, cases, regime):
        prefill, decode = regime["prefill"], regime["decode"]
        length = regime["input_length"]
        ids = [self.selection[c["selection_index"]]["input_ids"][:length] for c in cases]
        expected, full_nll = [], []
        for case, tokens in zip(cases, ids):
            key = (case["selection_index"], length)
            if key in self.full_references:
                codes, nll = self.full_references.pop(key)
            else:
                logits, codes = self.runtime.forward_rows(tokens)
                nll = score_rows(logits[prefill-1:length-1], tokens[prefill:])
                del logits
            expected.append(codes)
            full_nll.append(nll)
        different = [0]*len(ids)
        predictions = []
        first = []
        for pos, logits, codes in self.runtime.decode_batch(torch.tensor(ids), prefill):
            if pos == 0:
                i = len(first)
                different[i] = int((codes[0] != expected[i][:prefill]).sum())
                first.append(logits[0, -1].clone())
            else:
                for i, ref in enumerate(expected):
                    different[i] += int((codes[i, 0] != ref[pos]).sum())
                if pos < length-1:
                    predictions.append(logits)
        scored = torch.cat([torch.stack(first)[:, None], *predictions], dim=1)
        # decode_batch raises if any K/V prefix changes, including on the last step.
        for i, case in enumerate(cases):
            yield {"id": case["id"], **regime, "nll": score_rows(scored[i], ids[i][prefill:]),
                   "full_nll": full_nll[i], "tokens": decode, "different_logit_codes": different[i],
                   "logit_codes_bitwise_equal": different[i] == 0, "cache_prefix_preserved": True}

    def cache(self, case_indices, previous=()):
        started = time.monotonic()
        by_key = {(r["id"], r["prefill"]): r for r in previous}
        cases = [self.cases[i] for i in case_indices]
        reused = 0
        if any(c["regimes"] != cases[0]["regimes"] for c in cases):
            raise ValueError("All batched cache cases must have identical regimes")
        for regime in cases[0]["regimes"]:
            if regime["prefill"] + regime["decode"] != regime["input_length"]:
                raise ValueError("Cache target coverage does not match input length")
            todo = [c for c in cases if (c["id"], regime["prefill"]) not in by_key]
            reused += len(cases)-len(todo)
            if todo:
                for row in self._cache_group(todo, regime):
                    by_key[row["id"], row["prefill"]] = row
        runs = [by_key[c["id"], r["prefill"]] for c in cases for r in c["regimes"]]
        regimes = {}
        for prefill in (32, 448):
            sub = [r for r in runs if r["prefill"] == prefill]
            nll, tokens = sum(r["nll"] for r in sub), sum(r["tokens"] for r in sub)
            regimes[str(prefill)] = {"nll": nll, "tokens": tokens, "ppl": math.exp(nll/tokens), "cases": len(sub)}
        return {"regimes": regimes, "runs": runs, "reused": reused, "seconds": round(time.monotonic()-started, 1),
                "all_codes_equal": all(r["logit_codes_bitwise_equal"] for r in runs),
                "all_prefix_preserved": all(r["cache_prefix_preserved"] for r in runs)}


def compare_piqa(rows, baseline):
    base = {r["id"]: r for r in baseline["piqa"]["per_question"]}
    lost = [r["id"] for r in rows if base[r["id"]]["correct"] and not r["correct"]]
    gained = [r["id"] for r in rows if not base[r["id"]]["correct"] and r["correct"]]
    return {"baseline_correct_same_questions": sum(base[r["id"]]["correct"] for r in rows),
            "lost": len(lost), "gained": len(gained), "net": len(gained)-len(lost),
            "prediction_changes": sum(base[r["id"]]["prediction"] != r["prediction"] for r in rows),
            "lost_ids": lost, "gained_ids": gained}


def compare_cache(result, baseline):
    base = {(r["id"], r["prefill"]): r for r in baseline["cache"]["runs"]}
    out = {}
    for prefill in ("32", "448"):
        sub = [r for r in result["runs"] if str(r["prefill"]) == prefill]
        nll = sum(base[(r["id"], r["prefill"])]["nll"] for r in sub)
        tokens = sum(r["tokens"] for r in sub)
        out[prefill] = {"baseline_ppl_same_cases": math.exp(nll/tokens),
                        "delta_nll_per_token": (result["regimes"][prefill]["nll"]-nll)/tokens}
    return out


def gates(ppl, piqa_correct, kv_regimes, fp32_kv=None):
    """v1.3 gate (numerical_contract.md §14.3): PPL64, PIQA and KV64 ratios against FP32."""
    fp32_kv = fp32_kv or read_json(FP32_KV64)["regimes"]
    ratio = ppl/FP32_PPL
    kv = {k: kv_regimes[k]["ppl"]/fp32_kv[k]["ppl"] for k in ("32", "448")}
    if any(kv_regimes[k]["windows"] != 64 or fp32_kv[k]["windows"] != 64 for k in kv):
        raise ValueError("the KV64 gate needs all 64 selection windows")
    return {"ppl_ratio_vs_fp32": ratio, "ppl_pass_5pct": ratio <= GATE_LIMIT, "ppl_pass_8pct": ratio <= RELAXED_LIMIT,
            "piqa_correct": piqa_correct, "piqa_pass": piqa_correct >= PIQA_MINIMUM_CORRECT,
            "kv64_ratio_vs_fp32": kv, "kv64_pass_5pct": all(v <= GATE_LIMIT for v in kv.values()),
            "kv64_pass_8pct": all(v <= RELAXED_LIMIT for v in kv.values()),
            "pass_v1_3": ratio <= GATE_LIMIT and piqa_correct >= PIQA_MINIMUM_CORRECT
                         and all(v <= GATE_LIMIT for v in kv.values())}


def _previous(path, identity):
    if path is None:
        return {}
    old = read_json(path)
    if old.get("identity") != identity or old.get("heldout_used") is not False:
        raise ValueError("Cannot reuse results from a different artifact, variant, evaluator or dataset")
    if old.get("status") != "complete":
        raise ValueError("Only completed evaluations can be reused")
    return old


def evaluate(variant_factory, mode="screen", output_json=None, *, artifact=ARTIFACT, threads=4,
             piqa_path="packed", name=None, log=print, batch_size=4, reuse=None, stop_on_fail=False,
             variant_key=None):
    """Run the screen or full protocol for ``variant_factory(artifact)``; returns the result dict."""
    if mode not in (*QUICK, "screen", "full") or batch_size < 1 or piqa_path not in ("packed", "full"):
        raise ValueError("Invalid evaluation mode or batch size")
    configure_runtime()
    for key in fast_runtime.STATS:
        fast_runtime.STATS[key] = 0
    torch.set_num_threads(threads)
    baseline = read_json(BASELINE) if BASELINE.is_file() else None  # paired deltas need a stored baseline
    started = time.monotonic()
    runtime = variant_factory(Path(artifact))
    if not isinstance(runtime, fast_runtime.FastContractRuntime):
        raise TypeError("variant runtime must be a FastContractRuntime (or subclass) instance")
    evaluator = Evaluator(runtime, threads=threads, piqa_path=piqa_path, batch_size=batch_size, log=log)
    sources = [Path(__file__), Path(fast_runtime.__file__)]
    builtin = variant_factory is fast_runtime.load_fast_contract
    if not builtin:
        if reuse and not variant_key:
            raise ValueError("Custom variants need --variant-key identifying all external inputs for reuse")
        if variant_key:
            sources.extend([inspect.getfile(variant_factory), inspect.getfile(type(runtime))])
    identity = {"digest": selection_digest(artifact, sources), "variant_key": variant_key,
                "contract_version": runtime.config.get("contract_version"), "artifact_name": runtime.config.get("name"),
                "factory": [variant_factory.__module__, getattr(variant_factory, "__qualname__", str(variant_factory))],
                "name": name, "piqa_path": piqa_path, "batch_size": batch_size, "threads": threads,
                "torch": str(torch.__version__)}
    previous = _previous(reuse, identity)
    result = {"mode": mode, "identity": identity, "status": "running",
              "variant": name or getattr(variant_factory, "__qualname__", str(variant_factory)),
              "runtime_class": type(runtime).__qualname__, "artifact": str(artifact), "threads": threads,
              "heldout_used": False,
              "baseline": str(BASELINE.relative_to(ROOT)) if baseline else None}
    if mode in QUICK:
        windows, questions, cases = list(SCREEN_WINDOWS[:QUICK[mode]]), [], []
    elif mode == "screen":
        windows, questions, cases = list(SCREEN_WINDOWS), list(range(0, 919, SCREEN_PIQA_STRIDE)), list(SCREEN_CACHE_CASES)
    else:
        windows, questions, cases = list(range(64)), list(range(919)), list(range(8))
    result["protocol"] = {"windows": windows, "piqa_questions": len(questions),
                          "piqa_stride": 1 if mode == "full" else SCREEN_PIQA_STRIDE, "cache_cases": cases}

    def save():
        result["seconds"] = round(time.monotonic()-started, 1)
        result["exact_path_stats"] = dict(fast_runtime.STATS)
        if output_json:
            write_json(output_json, result)

    def finish(status):
        result["status"] = status
        save()
        log(f"DONE {mode} {status} in {result['seconds']}s")
        return result

    old_cache = previous.get("cache", {}).get("runs", [])
    old_ids = {row["id"] for row in old_cache}
    keep = [i for i in cases if evaluator.cases[i]["id"] not in old_ids]
    ppl = evaluator.ppl(windows, previous.get("ppl", {}).get("per_window", []), keep)
    result["ppl"] = {**ppl, "paired_vs_baseline": paired_ppl(ppl["per_window"], baseline) if baseline else None}
    p = result["ppl"]["paired_vs_baseline"]
    log(f"PPL {ppl['ppl']:.10f} on {ppl['windows']} windows" + (
        f"; delta/token {p['delta_mean_nll_per_window']:+.5f} (SE {p['delta_se']:.5f}), "
        f"better {p['windows_better']}/{p['windows']}" if p else "") + f", {ppl['seconds']}s")
    if mode in QUICK:
        return finish("complete")
    early = mode == "full" and stop_on_fail
    if early and ppl["ppl"]/FP32_PPL > 1.05:
        return finish("rejected_ppl")
    save()
    old_piqa = previous.get("piqa", {})
    reuse_questions = old_piqa.get("per_question", []) if old_piqa.get("path") == piqa_path else []
    piqa = evaluator.piqa(questions, reuse_questions, stop_on_fail=early)
    result["piqa"] = {**piqa, "paired_vs_baseline": compare_piqa(piqa["per_question"], baseline) if baseline else None}
    c = result["piqa"]["paired_vs_baseline"]
    log(f"PIQA {piqa['correct']}/{piqa['questions']}" + (
        f" (baseline {c['baseline_correct_same_questions']}; lost {c['lost']}, gained {c['gained']})" if c else "")
        + f", path {piqa['path']}, {piqa['seconds']}s")
    if early and piqa["correct"] + 919 - piqa["questions"] < PIQA_MINIMUM_CORRECT:
        return finish("rejected_piqa")
    save()
    cache = evaluator.cache(cases, old_cache)
    result["cache"] = {**cache, "paired_vs_baseline": compare_cache(cache, baseline) if baseline else None}
    log(f"CACHE ppl32 {cache['regimes']['32']['ppl']:.10f} ppl448 {cache['regimes']['448']['ppl']:.10f} "
        f"codes_equal {cache['all_codes_equal']} prefix {cache['all_prefix_preserved']}, {cache['seconds']}s")
    if mode == "full":
        result["kv64"] = kv64(ppl["per_window"])
        log(f"KV64 ppl32 {result['kv64']['32']['ppl']:.10f} ppl448 {result['kv64']['448']['ppl']:.10f}")
        result["gates"] = gates(ppl["ppl"], piqa["correct"], result["kv64"])
        result["gates"]["hard_checks"] = {"cache_codes_equal": cache["all_codes_equal"],
                                          "cache_prefix_preserved": cache["all_prefix_preserved"]}
        result["gates"]["pass_v1_3"] &= all(result["gates"]["hard_checks"].values())
        log(f"GATES {result['gates']}")
    return finish("complete")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--variant", default="ptq.contract.fast_runtime:load_fast_contract",
                        help="module:factory; factory(config_path) returns a FastContractRuntime")
    parser.add_argument("--mode", choices=(*QUICK, "screen", "full"), default="screen")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--fp32-kv64", action="store_true", help=f"write the FP32 KV64 reference to {FP32_KV64.name}")
    parser.add_argument("--write-baseline", type=Path, help="store a completed full result as the paired baseline")
    parser.add_argument("--artifact", type=Path, default=ARTIFACT)
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--piqa-path", choices=("packed", "full"), default="packed")
    parser.add_argument("--name", default=None)
    parser.add_argument("--batch-size", type=int, default=4, help="PIQA trees per batch")
    parser.add_argument("--reuse", type=Path, help="reuse a matching completed result")
    parser.add_argument("--variant-key", help="version of external inputs for a custom factory")
    parser.add_argument("--stop-on-fail", action="store_true", help="skip remaining work on a certain full gate failure")
    args = parser.parse_args(argv)
    if args.fp32_kv64:
        regimes = fp32_kv64_reference()["regimes"]
        print({k: v["ppl"] for k, v in regimes.items()})
        return 0
    if args.write_baseline:
        baseline_from_result(read_json(args.write_baseline))
        return 0
    if args.out is None:
        parser.error("--out is required")
    log = lambda message: print(f"[{time.strftime('%H:%M:%S')}] {message}", flush=True)
    evaluate(load_variant(args.variant), args.mode, args.out, artifact=args.artifact, threads=args.threads,
             piqa_path=args.piqa_path, name=args.name or args.variant, log=log, batch_size=args.batch_size,
             reuse=args.reuse, stop_on_fail=args.stop_on_fail, variant_key=args.variant_key)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
