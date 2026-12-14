"""R192 and direct SiLU (contract v1.3). Only the host generates the code tables."""
import hashlib
import math

import torch

from ptq.contract.integer import round_shift

R192 = {"algorithm": "r192", "segments": 192, "t_fractional_bits": 40}
SILU_LUT = {"algorithm": "silu_lut", "entries": 4096}
NODES = "rms.r192_nodes"


def silu_name(index):
    return f"model.layers.{index}.mlp.silu_lut"


def algorithms(nonlinear):
    """Older seed/Newton and PWL bundles have no algorithm selectors."""
    rms, silu = nonlinear["rms"], nonlinear["silu"]
    for options, supported in ((rms, R192), (silu, SILU_LUT)):
        if "algorithm" in options and options != supported:
            raise ValueError(f"unsupported nonlinear configuration: {options}")
    return rms == R192, silu == SILU_LUT


def r192_nodes():
    # U14 in an INT16 container, including the right endpoint at m = 262144.
    return torch.tensor([min(16383, round(16384/math.sqrt(1+i/64))) for i in range(193)],
                        dtype=torch.int16)


def interpolate(m, nodes):
    """m is clipped to [65536, 262143]. Round the entire interpolant once."""
    h = (m >> 10) - 64
    f = m & 1023
    v = nodes.to(torch.int64)
    return round_shift((1024-f)*v[h] + f*v[h+1], 10)


def silu_table(gate_scale, output_scale):
    """Tabulate S12 -> S12 on the host using the two frozen per-tensor scales."""
    if not all(math.isfinite(s) and s > 0 for s in (gate_scale, output_scale)):
        raise ValueError("SiLU scales must be positive and finite")
    values = []
    for x in range(-2048, 2048):
        z = x*gate_scale
        e = math.exp(-abs(z))
        y = (z if z >= 0 else z*e)/(1+e)
        values.append(max(-2048, min(2047, round(y/output_scale))))
    return torch.tensor(values, dtype=torch.int16)


def table_hashes(bundle, layers, r192, direct_silu):
    """Hash logical tables, independent of safetensors headers or hardware packing."""
    hashes = {}
    if r192:
        hashes[NODES] = hashlib.sha256(bundle[NODES].numpy().astype("<i2", copy=False)).hexdigest()
    if direct_silu:
        digest = hashlib.sha256()
        for i in range(layers):
            digest.update(bundle[silu_name(i)].numpy().astype("<i2", copy=False))
        hashes["silu_lut"] = digest.hexdigest()
    return hashes
