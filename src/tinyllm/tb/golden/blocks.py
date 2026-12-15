"""Arithmetic block references for numerical contract v2.0."""
import torch

from ptq.contract.fast_runtime import exact_matmul
from ptq.contract.integer import multiply_shift, round_divide, round_divide_scalar, round_shift
from ptq.contract.rms_silu import NODES, silu_name


def rmsnorm(name, codes, coefficients):
    """One or more vectors of embedding/residual codes, before the receiving Linear."""
    x = codes.to(torch.int64)
    mt = int(coefficients[name+".to_t.M"])
    st = int(coefficients[name+".to_t.shift"])
    epsilon = int(coefficients[name+".epsilon"])
    nodes = coefficients[NODES].tolist()
    # Python integers cover U64 Q*Mt and U70 t, including the left shift.
    factors, exponents = [], []
    for total in (x*x).sum(-1).reshape(-1).tolist():
        t = round_divide_scalar((total*mt) << max(-st, 0), 1 << max(st, 0)) + epsilon
        k = (t.bit_length()-41)//2
        m = min(262143, max(65536, round_divide_scalar(t, 1 << (24+2*k))))
        h, f = divmod(m-65536, 1024)
        numerator = (nodes[h] << 10) - (nodes[h]-nodes[h+1])*f
        factors.append(round_divide_scalar(numerator, 1024))
        exponents.append(k)
    shape = (*x.shape[:-1], 1)
    value = x * torch.tensor(factors, dtype=torch.int64).reshape(shape)
    shift = coefficients[name+".gamma_output.shift"].long() + 14 + torch.tensor(exponents).reshape(shape)
    out = multiply_shift(value, coefficients[name+".gamma_output.M"], shift)
    return {name+".output": out.clamp(-2048, 2047)}


def ffn_product(layer, gate, up, coefficients):
    """Inputs are the individually requantized and saturated S12 projections."""
    prefix = f"model.layers.{layer}.mlp."
    activated = coefficients[silu_name(layer)][gate.long()+2048].long()
    value = multiply_shift(activated*up.long(), coefficients[prefix+"product.M"],
                           coefficients[prefix+"product.shift"])
    return {prefix+"silu_output": activated, prefix+"gate_product": value.clamp(-2048, 2047)}


TIED_WEIGHT = "shared_embedding_lm_head.weight"


def requant(value, coefficients, name, shape=None):
    multiplier, shift = coefficients[name+".M"], coefficients[name+".shift"]
    if shape is not None:
        multiplier, shift = multiplier.reshape(shape), shift.reshape(shape)
    return multiply_shift(value, multiplier, shift)


def embedding(ids, weight, coefficients):
    name = "embedding.to_residual"
    multiplier = coefficients[name+".M"][ids][..., None]
    shift = coefficients[name+".shift"][ids][..., None]
    return multiply_shift(weight[ids], multiplier, shift).clamp(-128, 127)


def linear(source, weight, multiplier, shift, bounds):
    """Apply exact MAC and per-output-row requant to the already smoothed A12."""
    # Limit the accumulator and requant workspace for the tied output projection.
    output = torch.empty((*source.shape[:-1], weight.shape[0]), dtype=torch.int16)
    for start in range(0, weight.shape[0], 4096):
        rows = slice(start, start+4096)
        accumulator = exact_matmul(source, weight[rows].T).long()
        output[..., rows] = multiply_shift(accumulator, multiplier[rows], shift[rows]).clamp(*bounds)
    return output


def rope(codes, positions, cosine, sine):
    """Use the ROM in split-half order. Preserve the widened rotation result."""
    a, b = codes.long().chunk(2, dim=-1)
    c, s = cosine[positions].long(), sine[positions].long()
    return torch.cat((round_divide(a*c-b*s, 32767), round_divide(b*c+a*s, 32767)), dim=-1)


def append_kv(prefix, key, value):
    """Append at native KV head count along the sequence axis."""
    key, value = key.to(torch.int8), value.to(torch.int8)
    if prefix is None:
        return key, value
    return torch.cat((prefix[0], key), dim=-2), torch.cat((prefix[1], value), dim=-2)


def qk(query, key, kv_heads, coefficients, prefix):
    """Map each query head to its native KV head, then quantize the dot product."""
    dot = exact_matmul(query, key[:, kv_heads].transpose(-1, -2)).long()
    return requant(dot, coefficients, prefix+".qk_to_score", (1, -1, 1, 1)).clamp(-128, 127)


def softmax(scores, allowed, table):
    """Return E and its row sum S for the direct table, with an explicit causal mask."""
    if not allowed.any(dim=-1).all():
        raise ValueError("softmax row has no valid key")
    # The difference between two legal S8 codes can be as large as 255.
    scores = scores.long()
    maximum = scores.masked_fill(~allowed, -128).amax(dim=-1, keepdim=True)
    difference = maximum-scores
    heads = torch.arange(scores.shape[1])[:, None, None]
    exponential = table[heads, difference.clamp(0, 127)].masked_fill(~allowed | (difference >= 128), 0)
    return exponential, exponential.sum(dim=-1, keepdim=True)


def e8_normalize(accumulator, denominator):
    """Requantize the EV sum with a single reciprocal per attention row."""
    # bit_length(S) - 1 + 5, evaluated for each row without a floating-point log.
    shifts = torch.tensor([int(s).bit_length()+4 for s in denominator.flatten().tolist()],
                          dtype=torch.int64).reshape(denominator.shape)
    reciprocal = round_divide(4095 << shifts, denominator)
    return round_shift(accumulator*reciprocal, shifts)


def pv(exponential, denominator, value, kv_heads, coefficients, prefix):
    accumulator = exact_matmul(exponential, value[:, kv_heads]).long()
    normalized = e8_normalize(accumulator, denominator)
    shape = (1, exponential.shape[1], 1, value.shape[-1])
    return requant(normalized, coefficients, prefix+".pv_to_context", shape).clamp(-2048, 2047)


def residual(name, left, right, coefficients):
    aligned = (requant(left, coefficients, name+".left_to_guard")
               + requant(right, coefficients, name+".right_to_guard"))
    return round_shift(aligned, 8).clamp(-32768, 32767)


def greedy(logit_codes):
    """Return the first vocabulary index attaining the maximum on each row."""
    return logit_codes.argmax(dim=-1)
