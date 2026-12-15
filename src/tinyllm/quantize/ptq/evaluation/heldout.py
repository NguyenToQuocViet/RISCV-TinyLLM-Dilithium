"""D06 validation of the frozen v2.0 artifact on the existing heldout split."""
import argparse
import hashlib
import json
from pathlib import Path
import time

import torch

from ptq import ROOT
from ptq.contract.fast_runtime import load_fast_contract
from ptq.evaluation import fast
from ptq.reference import fp32


DATA = ROOT/"data"
WINDOWS = 64
LENGTH = 512
QUESTIONS = 919
CACHE_CASES = 8
PIQA_DROP_PERCENTAGE_POINTS = 2
PIQA_SELECTION_DROP_QUESTIONS = 20


def sha256(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def preflight(artifact):
    campaign = fast.read_json(artifact.parent.parent/"campaign.json")["contract_decision_v2"]
    config = fast.read_json(artifact)
    if (config["contract_version"], config["name"]) != ("2.0", campaign["candidate"]):
        raise ValueError("heldout requires the frozen v2.0 candidate")
    bundle = {path.name: sha256(path) for path in
              (artifact, artifact.parent/config["coefficients"], artifact.parent/config["weights"])}
    if bundle != campaign["artifact_sha256"]:
        raise ValueError("v2.0 artifact hashes differ from the selection decision")

    paths = [DATA/name for name in ("wikitext_heldout.json", "piqa_heldout.json", "metadata.json")]
    windows, questions, metadata = (fast.read_json(path) for path in paths)
    test = metadata["wikitext"]["splits"]["test"]
    heldout = metadata["piqa"]["counts"]["heldout"]
    if (len(windows) != WINDOWS or len(questions) != QUESTIONS or
            metadata["length"] != LENGTH or metadata["seed"] != fp32.SEED or
            metadata["model_revision"] != fp32.REVISION or heldout["kept"] != QUESTIONS or
            test["role"] != "heldout"):
        raise ValueError("heldout metadata or sample count differs from the fixed protocol")
    if (len({w["id"] for w in windows}) != WINDOWS or len({w["block_index"] for w in windows}) != WINDOWS
            or any(w["role"] != "heldout" or w["split"] != "test" or len(w["input_ids"]) != LENGTH
                   or w["token_start"] != LENGTH*w["block_index"] for w in windows)):
        raise ValueError("expected 64 disjoint 512-token WikiText-2 test windows")
    if (len({q["id"] for q in questions}) != QUESTIONS
            or any(q["role"] != "heldout" or len(q["choices"]) != 2 or q["label"] not in (0, 1)
                   or any(not 0 < c["answer_start"] < len(c["input_ids"]) <= LENGTH or
                          c["answer_tokens"] != len(c["input_ids"])-c["answer_start"]
                          for c in q["choices"]) for q in questions)):
        raise ValueError("invalid PIQA heldout rows or continuation spans")
    cases = [{"id": row["id"], "selection_index": i,
              "regimes": [{"prefill": p, "decode": fast.KV_DECODE, "input_length": p+fast.KV_DECODE}
                          for p in fast.KV_PREFILLS]}
             for i, row in enumerate(windows[:CACHE_CASES])]
    protocol = {"dataset_sha256": {p.name: sha256(p) for p in paths},
                "dataset_metadata": metadata,
                "artifact": str(artifact.relative_to(ROOT)),
                "artifact_sha256": bundle,
                "artifact_name": config["name"],
                "contract_version": config["contract_version"],
                "full_windows": WINDOWS, "full_targets": WINDOWS*(LENGTH-1),
                "piqa_questions": QUESTIONS,
                "piqa_score": "sum log likelihood of answer tokens; ties choose answer 0",
                "piqa_drop_percentage_points": PIQA_DROP_PERCENTAGE_POINTS,
                "piqa_selection_drop_questions_reported_separately": PIQA_SELECTION_DROP_QUESTIONS,
                "max_ppl_ratio_vs_same_split_fp32": fast.GATE_LIMIT,
                "kv64": {"prefill_lengths": list(fast.KV_PREFILLS), "decode_targets": fast.KV_DECODE,
                         "windows": WINDOWS, "target_positions": "p..p+63",
                         "logit_rows": "p-1..p+62", "cache_cases": cases}}
    return windows, questions, cases, protocol


class FP32Rows:
    """Expose the pinned FP32 reference through the same row scorer."""
    token0 = False

    def __init__(self, model):
        self.model = model

    def forward_rows(self, ids, rows=None):
        logits = self.model(input_ids=torch.tensor([ids]), use_cache=False).logits[0]
        return (logits if rows is None else logits[rows]), None


def gate_table(fp32_scores, quantized):
    def ppl(reference, actual):
        ratio = actual/reference
        return {"fp32": reference, "v2": actual, "ratio": ratio,
                "maximum": reference*fast.GATE_LIMIT, "pass": ratio <= fast.GATE_LIMIT}

    reference = fp32_scores["piqa"]["correct"]
    correct = quantized["piqa"]["correct"]
    allowed_drop = PIQA_DROP_PERCENTAGE_POINTS*QUESTIONS//100
    cache = quantized["cache"]
    return {
        "full64": ppl(fp32_scores["ppl"]["ppl"], quantized["ppl"]["ppl"]),
        "piqa": {"fp32_correct": reference, "v2_correct": correct, "total": QUESTIONS,
                 "drop_percentage_points": 100*(reference-correct)/QUESTIONS,
                 "minimum_correct": reference-allowed_drop, "pass": correct >= reference-allowed_drop,
                 "minimum_correct_at_selection_allowance": reference-PIQA_SELECTION_DROP_QUESTIONS,
                 "pass_at_selection_allowance": correct >= reference-PIQA_SELECTION_DROP_QUESTIONS},
        **{f"kv64_{p}": ppl(fp32_scores["kv64"][str(p)]["ppl"], quantized["kv64"][str(p)]["ppl"])
           for p in fast.KV_PREFILLS},
        "cache_codes": {"pass": cache["all_codes_equal"]},
        "cache_prefix": {"pass": cache["all_prefix_preserved"]},
        "cache_scores_match_kv64_rows": {"pass": cache["all_nll_equal_to_kv64_rows"]},
    }


@torch.inference_mode()
def evaluate(args, windows, questions, cases, protocol):
    fp32.configure_runtime()
    snapshot = fp32.source_snapshot(ROOT/".cache/huggingface", offline=True)
    result = {"status": "running", "heldout_used": True, "protocol": protocol,
              "environment": fp32.environment(), "integer_threads": args.threads,
              "fp32_threads": 1, "cwd": str(Path.cwd())}
    with args.out.open("x", encoding="utf-8") as stream:
        json.dump(result, stream, indent=1)
    start = time.monotonic()
    rows = range(WINDOWS)
    items = range(QUESTIONS)

    def save():
        result["seconds"] = round(time.monotonic()-start, 1)
        fast.write_json(args.out, result)

    log = lambda message: print(message, flush=True)
    data = {"windows": windows, "questions": questions, "cases": cases}
    try:
        log("FP32 heldout, 1 thread")
        model, _ = fp32.load_model(snapshot)
        evaluator = fast.Evaluator(FP32Rows(model), threads=1, piqa_path="full", log=log, **data)
        fp_ppl = evaluator.ppl(rows)
        result["fp32"] = {"ppl": fp_ppl, "kv64": fast.kv64(fp_ppl["per_window"])}
        save()
        result["fp32"]["piqa"] = evaluator.piqa(items)
        save()
        del evaluator, model

        log(f"v2.0 heldout, {args.threads} threads")
        torch.set_num_threads(args.threads)
        evaluator = fast.Evaluator(load_fast_contract(args.artifact), threads=args.threads,
                                   piqa_path="packed", batch_size=4, log=log, **data)
        result["integer_runtime"] = type(evaluator.runtime).__name__
        result["integer_piqa_batch_size"] = evaluator.batch_size
        indices = range(CACHE_CASES)
        int_ppl = evaluator.ppl(rows, cache_cases=indices)
        integer = result["v2"] = {"ppl": int_ppl, "kv64": fast.kv64(int_ppl["per_window"])}
        save()
        integer["piqa"] = evaluator.piqa(items)
        save()
        cache = integer["cache"] = evaluator.cache(indices)
        kv_rows = {row["id"]: row["kv"] for row in int_ppl["per_window"]}
        for run in cache["runs"]:
            run["kv64_nll"] = kv_rows[run["id"]][str(run["prefill"])]
            run["nll_equal_to_kv64_rows"] = run["nll"] == run["kv64_nll"]
        cache["all_nll_equal_to_kv64_rows"] = all(r["nll_equal_to_kv64_rows"] for r in cache["runs"])
        result["gates"] = gate_table(result["fp32"], integer)
        result["pass"] = all(gate["pass"] for gate in result["gates"].values())
        result["status"] = "complete"
        log(json.dumps(result["gates"], indent=1))
    except BaseException as error:
        result.update(status="interrupted", error=f"{type(error).__name__}: {error}")
        raise
    finally:
        save()
    return result["pass"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact", type=Path, default=fast.ARTIFACT)
    parser.add_argument("--threads", type=int, default=4)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--check", action="store_true", help="verify inputs and print protocol without scoring")
    args = parser.parse_args()
    if args.threads < 1 or (not args.check and args.out is None):
        parser.error("positive --threads and --out for evaluation are required")
    args.artifact = args.artifact.resolve()
    inputs = preflight(args.artifact)
    if args.check:
        print(json.dumps(inputs[-1], indent=1))
        return
    args.out.parent.mkdir(parents=True, exist_ok=True)
    if not evaluate(args, *inputs):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
