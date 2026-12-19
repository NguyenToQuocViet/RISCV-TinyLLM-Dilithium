"""Serialize numerical v2.0 references for scheduled core runs."""
import copy
import mmap
import struct
import sys

import numpy as np
import torch

from tools.ddr_image.source import QUANTIZE, check_equal, load_source
from tools.ddr_image.verify import descriptor

sys.path.insert(0, str(QUANTIZE))
from tb.golden.model import GoldenModel  # noqa: E402

IDS = [0, 49151, 6, 5, 12, 17, 42, 1000, 4, 29]
ROPE_ORDER = torch.arange(64).reshape(2, 32).T.flatten()


def write_fixture(path, tensors):
    with path.open("wb") as stream:
        stream.write(struct.pack("<I", len(tensors)))
        for name, values in tensors.items():
            dtype = "<i8" if name.startswith("sum.") else "<i4"
            values = np.asarray(values, dtype=dtype)
            label = name.encode()
            stream.write(struct.pack("<III", len(label), values.size, values.itemsize))
            stream.write(label)
            values.tofile(stream)


def write_kv_seed(path, key, value, previous):
    directory = path.with_name(path.name+"-kv")
    directory.mkdir()
    words = np.zeros((3, 1024, 64), dtype=np.int8)
    for first in range(0, previous, 64):
        width = min(64, previous-first)
        words[:, first:first+64, :width] = key[first:first+width].permute(1, 2, 0)
    words[:, 512:512+previous, :] = value[:previous].permute(1, 0, 2)
    for bank, data in enumerate(words.view("<u8")):
        for lane in range(8):
            (directory / f"{bank}-{lane}.hex").write_text(
                "".join(f"{word:018x}\n" for word in data[:, lane])
            )


def fixture_runner(artifact, image, out):
    config, weights, coefficients = load_source(artifact)
    weights = {key: torch.from_numpy(value) for key, value in weights.items()}
    coeff = {key: torch.as_tensor(value) for key, value in coefficients.items()}
    torch.set_num_threads(1)
    full = GoldenModel(config, weights, coeff)
    layer_config = copy.deepcopy(config)
    layer_config["model"]["layers"] = 1
    layer_zero = GoldenModel(layer_config, weights, coeff)
    with image.open("rb") as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as data:
        records = descriptor(data, 65536, 65536)
    ddr = [(layer, kind, record["address"], record["size"])
           for (layer, kind), record in records.items()]

    def run(name, model, ids, previous=0, cache=None, *, final_token_only=False):
        keys = previous + len(ids)
        tensors = {"ids": ids, "previous": [previous], "ddr": ddr}

        def boundary(name, codes):
            if name.endswith(".query_post_rope"):
                codes = codes[0].transpose(0, 1)[..., ROPE_ORDER]
            elif name.endswith(".score"):
                codes = codes[0].permute(1, 2, 0)
            elif name == "lm_head.output" or name == "model.norm.output":
                codes = codes[0, -1]
            else:
                codes = codes[0]
            tensors[name] = codes
            if name == "model.embed_tokens.output" or ".residual_after_" in name:
                tensors["sum." + name] = (codes.long()**2).sum(-1)

        if cache is None and previous:
            t = torch.arange(previous)[None, :, None]
            h = torch.arange(3)[:, None, None]
            d = torch.arange(64)[None, None, :]
            k = ((17*t + 37*h + 11*d) % 256 - 128).to(torch.int8)[None]
            v = ((29*t + 19*h + 7*d) % 256 - 128).to(torch.int8)[None]
            cache = ((k, v),)
        output = model.forward(ids, torch.arange(previous, keys), cache, observe=boundary,
                               final_token_only=final_token_only)
        tensors["best"] = output.token_ids.reshape(-1)[-1:]
        for index, (key, value) in enumerate(output.cache):
            tensors[f"k.{index}"] = key[0].transpose(0, 1)[..., ROPE_ORDER]
            tensors[f"v.{index}"] = value[0].transpose(0, 1)
        path = out / f"{name}.bin"
        write_fixture(path, tensors)
        if previous and model is layer_zero:
            write_kv_seed(path, tensors["k.0"], tensors["v.0"], previous)
        return path, output

    return run, full, layer_zero, config


def make_fixtures(artifact, image, out):
    run, full, layer_zero, _ = fixture_runner(artifact, image, out)
    result = {}
    for name, ids in (("one", IDS[:1]), ("three", IDS[:3]), ("four", IDS[:4])):
        result[name], output = run(name, full, ids)
        if name == "three":
            result["append"], append = run("append", full, IDS[3:4], 3, output.cache)
        if name == "four":
            check_equal(append.logit_codes[:, -1], output.logit_codes[:, -1], "prefill/decode logits")
            check_equal(append.token_ids[:, -1], output.token_ids[:, -1], "prefill/decode token")
            for layer, (decoded, prefilled) in enumerate(zip(append.cache, output.cache)):
                for kind, (a, b) in enumerate(zip(decoded, prefilled)):
                    check_equal(a, b, f"prefill/decode KV layer {layer} kind {kind}")
        if name == "one":
            result["decode"], _ = run("decode", full, IDS[1:2], 1, output.cache)
            result["retry"], _ = run("retry", full, [17], 1, output.cache)
    result["ten"], _ = run("ten", layer_zero, IDS)
    result["prefix"], _ = run("prefix", layer_zero, IDS[:4], 62)
    for length in (63, 64, 65, 511, 512):
        name = f"length-{length}"
        result[name], _ = run(name, layer_zero, IDS[:1], length-1)
    return result
