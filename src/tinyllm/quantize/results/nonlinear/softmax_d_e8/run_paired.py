"""Per-token paired data for the I/D softmax comparison on the v1.1 artifact (selection only).

For each of the 64 selection windows (512 tokens) this records, for FP32 and each variant:
per-target NLL (511 values), and for each variant the per-target KL(FP32 || variant) and FP32
top-1 agreement. Extended KV regimes are read from these rows: prefill p, decode 64 means targets
at positions p..p+63, scored by rows p-1..p+62 of the full forward. This equals cached decode
because the runtime's cached decode logit codes are bit-equal to the full forward (checked on the
16 standard cases of every variant by ptq.evaluation.fast --mode full).
Usage: run_paired.py <out.json> [variant ...]
"""
import json
import os
import sys
import time
from pathlib import Path

import torch
import torch.nn.functional as F

import ptq.evaluation.fast as ev
from ptq.reference import fp32
import softmax_variants

ROOT = Path(__file__).resolve().parent
# The comparison ran on the v1.1 artifact (commit f49713b); point TINYLLM_ARTIFACT at a restored copy.
ARTIFACT = Path(os.environ.get("TINYLLM_ARTIFACT", ev.ARTIFACT))


def main(out, *variants):
    variants = variants or ("i_p12", "i_e8", "d_p12", "d_e8")
    ev.configure_runtime()
    torch.set_num_threads(4)
    selection = ev.read_json(ev.ROOT/"data/wikitext_selection.json")
    model, _ = fp32.load_model(fp32.source_snapshot(ev.ROOT/".cache/huggingface", True))
    runtimes = {v: getattr(softmax_variants, v)(ARTIFACT) for v in variants}
    out = Path(out)
    result = json.loads(out.read_text()) if out.exists() else {
        "artifact": str(ARTIFACT), "variants": list(variants), "windows": []}
    done = {w["index"] for w in result["windows"]}
    for index, record in enumerate(selection):
        if index in done:
            continue
        started = time.monotonic()
        ids = record["input_ids"]
        targets = torch.tensor(ids[1:], dtype=torch.long)
        with torch.inference_mode():
            ref = model(input_ids=torch.tensor([ids])).logits[0, :-1].double()
        ref_logp = F.log_softmax(ref, -1)
        ref_p = ref_logp.exp()
        ref_top = ref.argmax(-1)
        row = {"index": index, "id": record["id"],
               "nll": {"fp32": F.cross_entropy(ref.float(), targets, reduction="none").double().tolist()},
               "kl": {}, "top1_agree": {}}
        for name, runtime in runtimes.items():
            logits, _ = runtime.forward_rows(ids)
            logits = logits[:-1]
            row["nll"][name] = F.cross_entropy(logits, targets, reduction="none").double().tolist()
            logq = F.log_softmax(logits.double(), -1)
            row["kl"][name] = (ref_p*(ref_logp-logq)).sum(-1).tolist()
            row["top1_agree"][name] = int((logits.argmax(-1) == ref_top).sum())
            del logits, logq
        result["windows"].append(row)
        out.write_text(json.dumps(result))
        print(f"window {index} {time.monotonic()-started:.0f}s", flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
