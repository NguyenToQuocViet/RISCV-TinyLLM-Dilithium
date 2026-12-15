"""Compare v2.0 golden with the reference runtime using one selection window."""
import argparse
import json
from pathlib import Path

import torch

from ptq import ROOT
from ptq.contract.runtime import ArtifactCache, ContractRuntime
from ptq.evaluation.fast import ARTIFACT
from ptq.reference.fp32 import configure_runtime
from tb.golden.model import GoldenModel


def compare(label, expected, actual):
    if expected.shape != actual.shape:
        raise AssertionError(f"{label}: golden shape {expected.shape}, runtime shape {actual.shape}")
    if not torch.equal(expected, actual):
        first = (expected != actual).reshape(-1).to(torch.uint8).argmax()
        coord = tuple(int(i) for i in torch.unravel_index(first, expected.shape))
        raise AssertionError(f"{label}{coord}: golden {int(expected[coord])}, runtime {int(actual[coord])}")


class CheckedCache(ArtifactCache):
    """Compare K/V when each layer updates cache, before that layer computes QK."""
    def update(self, key, value, layer_idx):
        k, v = super().update(key, value, layer_idx)
        for name, golden, runtime in zip(("K", "V"), self.expected[layer_idx], (k, v)):
            compare(f"{self.label} layer {layer_idx} KV {name}", golden, runtime)
        return k, v


@torch.inference_mode()
def verify(runtime, token_ids):
    golden = GoldenModel(runtime.config, runtime.weights, runtime.coefficients)
    formats = runtime.config["formats"]

    def run(start, stop, golden_cache, runtime_cache):
        label = f"{'prefill' if start == 0 else 'decode'} positions [{start},{stop})"
        positions = torch.arange(start, stop)
        traces = {}

        def save(name, codes):
            if name in traces or name not in formats:
                raise AssertionError(f"{label}: unexpected golden boundary {name}")
            spec = formats[name]
            low, high = spec["code_range"]
            if codes.dtype.is_floating_point or int(codes.min()) < low or int(codes.max()) > high:
                raise AssertionError(f"{label}: invalid golden codes at {name}")
            carrier = {8: torch.int8, 16: torch.int16}[spec["container_bits"]]
            traces[name] = codes.to(dtype=carrier, copy=True)

        output = golden.forward(token_ids[start:stop], positions, golden_cache, observe=save)
        if traces.keys() != formats.keys():
            raise AssertionError(f"{label}: missing golden boundaries: {formats.keys()-traces.keys()}")
        count = sum(c.numel() for c in traces.values())

        def observe(name, codes):
            if name not in traces:
                raise AssertionError(f"{label}: extra/duplicate runtime boundary {name}")
            compare(f"{label} {name}", traces.pop(name), codes)

        runtime_cache.expected = output.cache
        runtime_cache.label = label
        reference = runtime._forward(token_ids[start:stop], cache_position=positions,
                                     past_key_values=runtime_cache, use_cache=True, observe=observe)
        if traces:
            raise AssertionError(f"{label}: missing runtime boundaries: {list(traces)}")
        compare(f"{label} output", output.logit_codes, reference.logit_codes)
        # Compare token selection independently with the runtime's decoded, common-scale logits.
        compare(f"{label} token IDs", output.token_ids, reference.logits.argmax(dim=-1))
        kv_count = sum(k.numel()+v.numel() for k, v in output.cache)
        print(f"{label}: {len(formats)} boundaries, {count} codes, {kv_count} KV codes, "
              f"{output.token_ids.numel()} token IDs", flush=True)
        return output

    full = run(0, 512, None, CheckedCache(runtime.layer_count))
    for prefix, stop in ((1, 1), (63, 65), (511, 512)):
        runtime_cache = CheckedCache(runtime.layer_count)
        cache = None
        for start, end in [(0, prefix), *((p, p+1) for p in range(prefix, stop))]:
            output = run(start, end, cache, runtime_cache)
            compare(f"full vs split logits at [{start},{end})",
                    full.logit_codes[:, start:end], output.logit_codes)
            for index, (expected, actual) in enumerate(zip(full.cache, output.cache)):
                for name, long, short in zip(("K", "V"), expected, actual):
                    compare(f"full vs split layer {index} KV {name} through {end}", long[..., :end, :], short)
            cache = output.cache


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--artifact", type=Path, default=ARTIFACT)
    parser.add_argument("--threads", type=int, default=4)
    args = parser.parse_args()
    configure_runtime()
    torch.set_num_threads(args.threads)
    runtime = ContractRuntime.from_config(args.artifact)
    record = json.loads((ROOT/"data/wikitext_selection.json").read_text())[0]
    print(f"{runtime.config['name']}, {record['id']}, CPU, PyTorch {torch.__version__}, "
          f"{torch.get_num_threads()} threads", flush=True)
    verify(runtime, record["input_ids"])
    print("PASS: all integer boundaries, K/V and model outputs match", flush=True)


if __name__ == "__main__":
    main()
