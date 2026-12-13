"""Gate table, paired statistics and diagnostics for the I/D softmax comparison (protocol.md B-D)."""
import json
import math
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent
VARIANTS = ("i_e8", "d_e8")
FP32_PPL = 22.574714201210707
FP32_CACHE = {"32": 26.676072498453824, "448": 12.019438254052904}
LIMIT = {"strict": 1.05, "relaxed": 1.08}
PIQA_FP32, PIQA_MIN = 625, 605
B, SEED = 10000, 1234


def boot(delta_sums, tokens):
    """Bootstrap over windows of the per-token mean NLL difference; returns mean, CI95, SE."""
    rng = np.random.default_rng(SEED)
    delta_sums, tokens = np.asarray(delta_sums), np.asarray(tokens)
    idx = rng.integers(0, len(delta_sums), (B, len(delta_sums)))
    stats = delta_sums[idx].sum(1)/tokens[idx].sum(1)
    mean = delta_sums.sum()/tokens.sum()
    return {"mean_nll_per_token": mean, "ci95": [float(np.quantile(stats, .025)), float(np.quantile(stats, .975))],
            "se": float(stats.std()), "ppl_ratio": math.exp(mean),
            "windows_better": int((delta_sums < 0).sum()), "windows": len(delta_sums)}


def mcnemar(a, b):
    """Exact two-sided McNemar on discordant pairs; a, b are lists of correct flags."""
    only_a = sum(x and not y for x, y in zip(a, b))
    only_b = sum(y and not x for x, y in zip(a, b))
    n = only_a+only_b
    k = min(only_a, only_b)
    p = min(1.0, 2*sum(math.comb(n, i) for i in range(k+1))/2**n) if n else 1.0
    return {"only_first": only_a, "only_second": only_b, "p_two_sided": p}


def main():
    full = {v: json.loads((ROOT/f"full_{v}.json").read_text()) for v in VARIANTS}
    paired = json.loads((ROOT/"paired.json").read_text())
    windows = sorted(paired["windows"], key=lambda w: w["index"])
    assert [w["index"] for w in windows] == list(range(64))
    out = {"gates": {}, "paired": {}, "kv_ext": {}, "diagnostics": {}, "checks": {}}

    # Official gates (standard protocol).
    for v, r in full.items():
        ppl, piqa = r["ppl"]["ppl"], r["piqa"]["correct"]
        cache = {k: r["cache"]["regimes"][k]["ppl"] for k in ("32", "448")}
        ratios = {"ppl64": ppl/FP32_PPL, **{f"kv{k}": cache[k]/FP32_CACHE[k] for k in cache}}
        out["gates"][v] = {"status": r["status"], "ppl64": ppl, "piqa": piqa, "kv32": cache["32"], "kv448": cache["448"],
                           "ratios": ratios, "codes_equal": r["cache"]["all_codes_equal"],
                           "prefix": r["cache"]["all_prefix_preserved"], "pass_v1_1": r["gates"]["pass_v1_1"],
                           **{f"pass_{g}": all(x <= lim for x in ratios.values()) and piqa >= PIQA_MIN
                              and r["cache"]["all_codes_equal"] and r["cache"]["all_prefix_preserved"]
                              for g, lim in LIMIT.items()}}
        # The paired rows must reproduce the official per-window NLL.
        rows = {w["id"]: sum(w["nll"][v]) for w in windows}
        out["checks"][f"{v}_paired_rows_match_full64"] = max(abs(rows[x["id"]]-x["nll"]) for x in r["ppl"]["per_window"])

    # Extended KV from full-forward rows; FP32 rebuilt the same way must match the 8-case references.
    def kv(w, v, p):
        return sum(w["nll"][v][p-1:p+63]), 64
    for p in (32, 448):
        fp8 = math.exp(sum(kv(w, "fp32", p)[0] for w in windows[:8])/512)
        out["checks"][f"fp32_kv{p}_8case_rebuilt"] = [fp8, FP32_CACHE[str(p)]]
        fp_all = math.exp(sum(kv(w, "fp32", p)[0] for w in windows)/(64*64))
        out["kv_ext"][str(p)] = {"fp32": fp_all}
        for v in VARIANTS:
            ppl = math.exp(sum(kv(w, v, p)[0] for w in windows)/(64*64))
            out["kv_ext"][str(p)][v] = {"ppl": ppl, "ratio": ppl/fp_all}
            # 8-case rows must equal the official cached-decode NLL (codes are bit-equal).
            official = full[v]["cache"]["regimes"][str(p)]["nll"]
            out["checks"][f"{v}_kv{p}_rows_vs_cached"] = abs(sum(kv(w, v, p)[0] for w in windows[:8])-official)

    # Paired D - I for each normalization.
    for norm in ("e8",):
        i, d = f"i_{norm}", f"d_{norm}"
        res = {"ppl64": boot([sum(w["nll"][d])-sum(w["nll"][i]) for w in windows], [len(w["nll"][i]) for w in windows])}
        for p in (32, 448):
            res[f"kv_ext{p}"] = boot([kv(w, d, p)[0]-kv(w, i, p)[0] for w in windows], [64]*64)
            res[f"kv8_{p}"] = boot([kv(w, d, p)[0]-kv(w, i, p)[0] for w in windows[:8]], [64]*8)
        qi = {q["id"]: q["correct"] for q in full[i]["piqa"]["per_question"]}
        qd = {q["id"]: q["correct"] for q in full[d]["piqa"]["per_question"]}
        ids = sorted(qi)
        res["piqa"] = {"I": sum(qi.values()), "D": sum(qd.values()),
                       **mcnemar([qd[x] for x in ids], [qi[x] for x in ids])}
        out["paired"][f"D_minus_I_{norm}"] = res

    for v in VARIANTS:
        kl = sum(sum(w["kl"][v]) for w in windows)/sum(len(w["kl"][v]) for w in windows)
        agree = sum(w["top1_agree"][v] for w in windows)/sum(len(w["kl"][v]) for w in windows)
        out["diagnostics"][v] = {"kl_fp32_to_variant": kl, "top1_agreement": agree}
    (ROOT/"paired_summary.json").write_text(json.dumps(out, indent=1))
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
