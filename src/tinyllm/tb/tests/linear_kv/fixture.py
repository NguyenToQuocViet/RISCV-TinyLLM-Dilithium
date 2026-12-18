"""Golden linear outputs in the physical channel order at the 5D interfaces."""
from pathlib import Path
import sys

import numpy as np
import torch

from tools.ddr_image.source import QUANTIZE, load_source

sys.path.insert(0, str(QUANTIZE))
from tb.golden.blocks import linear  # noqa: E402


def make_fixture(artifact, path: Path):
    _, weights, coefficients = load_source(artifact)
    prefix = "model.layers.0.self_attn."
    tokens = np.arange(10, dtype=np.int64)[:, None]
    channels = np.arange(576, dtype=np.int64)[None, :]
    activation = (83*tokens + 177*channels + 13*tokens*channels) % 4096 - 2048
    with path.open("wb") as stream:
        activation.astype("<i4").tofile(stream)
        for op in ("q", "k", "v"):
            weight = weights[prefix + op + "_proj.weight"]
            name = prefix + op + "_proj." + ("to_v_cache" if op == "v" else "output")
            multiplier, shift = coefficients[name + ".M"], coefficients[name + ".shift"]
            order = np.arange(weight.shape[0])
            if op != "v":
                order = (order // 64 * 64) + (order % 64 // 2) + (order % 2)*32
            acc = activation @ weight.astype(np.int64).T
            result = linear(torch.from_numpy(activation), torch.from_numpy(weight),
                            torch.from_numpy(multiplier), torch.from_numpy(shift), (-128, 127))
            acc[:, order].astype("<i4").tofile(stream)
            result.numpy()[:, order].astype("<i4").tofile(stream)
        for name in ("qk_to_score", "pv_to_context"):
            for field in ("M", "shift"):
                coefficients[prefix + name + "." + field].astype("<i4").tofile(stream)
