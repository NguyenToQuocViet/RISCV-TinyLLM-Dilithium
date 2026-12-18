"""Build integer tensor references for layer zero and the tied LM head."""
import struct
import sys

import numpy as np
import torch

from tools.ddr_image.source import QUANTIZE, load_source

sys.path.insert(0, str(QUANTIZE))
from tb.golden import blocks  # noqa: E402


def make_fixture(artifact, path, count, previous=0, first_id=0):
    _, weights, coefficients = load_source(artifact)
    weights = {key: torch.from_numpy(value.astype(np.int64)) for key, value in weights.items()}
    coeff = {key: torch.as_tensor(value) for key, value in coefficients.items()}
    out = {}
    ids = torch.tensor([first_id, 49151, 6, 5, 12, 17, 42, 1000, 4, 29][:count])
    out["ids"] = ids
    out["previous"] = torch.tensor([previous])
    shared = weights[blocks.TIED_WEIGHT]
    out["embed"] = blocks.embedding(ids, shared, coeff)
    layer = "model.layers.0."
    attn = layer + "self_attn."
    mlp = layer + "mlp."

    def norm(field, name, data):
        totals = (data.long()**2).sum(-1)
        scale = int(coeff[name+".to_t.M"])
        shift = int(coeff[name+".to_t.shift"])
        epsilon = int(coeff[name+".epsilon"])
        nodes = coeff["rms.r192_nodes"].tolist()
        summaries = []
        for total in totals.tolist():
            mu = blocks.round_divide_scalar((total*scale) << max(-shift, 0), 1 << max(shift, 0)) + epsilon
            exponent = (mu.bit_length()-41)//2
            w = min(262143, max(65536, blocks.round_divide_scalar(mu, 1 << (24+2*exponent))))
            h, f = divmod(w-65536, 1024)
            factor = blocks.round_divide_scalar((nodes[h] << 10)-(nodes[h]-nodes[h+1])*f, 1024)
            summaries.append((mu & 0x7fffffff, (mu >> 31) & 0x7fffffff, mu >> 62, exponent, factor))
        out["sum."+field] = totals
        out[field+".factors"] = torch.tensor(summaries)
        out[field] = blocks.rmsnorm(name, data, coeff)[name+".output"]
        return out[field]

    def linear(label, name, data, bounds, suffix=".output", weight=None):
        if weight is None:
            weight = weights[name+".weight"]
        acc = data.numpy() @ weight.numpy().T
        out[label+".acc"] = torch.from_numpy(acc)
        code = blocks.linear(data, weight, coeff[name+suffix+".M"],
                             coeff[name+suffix+".shift"], bounds)
        out[label+".sat"] = code
        return code

    activation = norm("norm.attn", layer+"input_layernorm", out["embed"])
    order = torch.arange(64).reshape(2, 32).T.flatten()
    head_counts = {"q": 9, "k": 3}
    for op, heads in head_counts.items():
        unrotated = linear(op, attn+op+"_proj", activation, (-128, 127))
        for stage in ("acc", "sat"):
            out[f"{op}.{stage}"] = out[f"{op}.{stage}"].reshape(count, heads, 64)[..., order]
        rotated = blocks.rope(unrotated.reshape(count, heads, 64), torch.arange(previous, previous+count)[:, None],
                              coeff["rope.cos"], coeff["rope.sin"])
        scale = attn+("q_rope_to_qk" if op == "q" else "k_rope_to_cache")
        out[op+".rotated"] = rotated[..., order]
        out[op+".ram"] = blocks.requant(rotated, coeff, scale, (1, heads, 1)).clamp(-128, 127)[..., order]

    value = linear("v", attn+"v_proj", activation, (-128, 127), ".to_v_cache").reshape(count, 3, 64)
    kv_heads = torch.arange(9)//3
    query, key = out["q.ram"], out["k.ram"][:, kv_heads, :]
    # Prefix keys are already in physical RoPE order. The append path must
    # preserve them, including the two sides of the key block boundary.
    if previous:
        t = torch.arange(previous)[:, None, None]
        h = torch.arange(3)[None, :, None]
        d = torch.arange(64)[None, None, :]
        out["k.prefix"] = (17*t + 37*h + 11*d) % 256 - 128
        out["v.prefix"] = (29*t + 19*h + 7*d) % 256 - 128
        key = torch.cat((out["k.prefix"][:, kv_heads], key), dim=0)
        value = torch.cat((out["v.prefix"], value.long()), dim=0)
    qk_acc = torch.einsum("thd,khd->thk", query.long(), key.long())
    score = blocks.requant(qk_acc, coeff, attn+"qk_to_score", (1, 9, 1)).clamp(-128, 127)
    total_keys = previous+count
    mask = torch.arange(total_keys)[None, :] <= torch.arange(previous, total_keys)[:, None]
    exp, den = blocks.softmax(score.transpose(0, 1)[None].long(), mask, coeff[attn+"softmax_exp"])
    out["qk.acc"] = qk_acc.masked_fill(~mask[:, None, :], 0).transpose(1, 2)
    out["qk.sat"] = score.masked_fill(~mask[:, None, :], 0).transpose(1, 2)
    out["exp"] = exp[0].permute(1, 2, 0)
    out["den"] = den[0, :, :, 0].T
    out["max"] = score.masked_fill(~mask[:, None, :], -128).amax(dim=-1)
    pv_acc = torch.einsum("thk,khd->thd", exp[0].permute(1, 0, 2).long(), value[:, kv_heads].long())
    out["pv.acc"] = pv_acc
    u = blocks.e8_normalize(pv_acc, den[0].transpose(0, 1))
    out["pv.u"] = u
    context = blocks.requant(u, coeff, attn+"pv_to_context", (1, 9, 64)).clamp(-2048, 2047)
    out["pv.sat"] = context
    if not previous:
        proj = linear("o", attn+"o_proj", context.reshape(count, 576), (-32768, 32767))
        out["res.attn"] = blocks.residual(layer+"residual_after_attention", out["embed"], proj, coeff)
        ffn = norm("norm.ffn", layer+"post_attention_layernorm", out["res.attn"])
        gate = linear("gate", mlp+"gate_proj", ffn, (-2048, 2047))
        up = linear("up", mlp+"up_proj", ffn, (-2048, 2047))
        product = blocks.ffn_product(0, gate, up, coeff)
        out["silu"] = product[mlp+"silu_output"]
        out["product"] = product[mlp+"gate_product"]
        down = linear("down", mlp+"down_proj", out["product"], (-32768, 32767))
        out["res.ffn"] = blocks.residual(layer+"residual_after_ffn", out["res.attn"], down, coeff)
        final = norm("norm.final", "model.norm", out["res.ffn"][-1:])
        if count == 1:
            linear("head", "lm_head", final, (-128, 127), weight=shared)
    if count == 1 or previous == 62:
        out["embed.retry"] = blocks.embedding(torch.tensor([6]), shared, coeff)
        norm("norm.retry", layer+"input_layernorm", out["embed.retry"])

    # Named row-major tensors so the C++ checker can independently select
    # the integer boundary and resolve its coordinates.
    with path.open("wb") as stream:
        stream.write(struct.pack("<I", len(out)))
        for name, codes in out.items():
            wide = name.startswith("sum.")
            dtype = "<i8" if wide else "<i4"
            array = codes.numpy().astype(dtype)
            label = name.encode()
            stream.write(struct.pack("<III", len(label), array.size, 8 if wide else 4))
            stream.write(label)
            array.tofile(stream)
