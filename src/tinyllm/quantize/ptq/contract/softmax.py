"""Softmax of numerical contract v1.2+: direct exponential table (D) and normalization after EV (E8).

Contract v1.1 and earlier artifacts use IndexSoftmax (LUT32 index, P12 before PV); their config has no
``algorithm`` key and keeps that path. Contract v1.2+ sets ``nonlinear.softmax = DIRECT_E8``:

  d = m - qScore                       (m: row maximum over valid keys)
  E = T_h[d] for d < 128, else 0       T_h[d] = RNE(255*exp(-delta_score[h]*d)), U8 per query head
  S = sum(E)                           U17, 255 <= S <= 130560
  A = sum(E*V)                         S25, |A| <= 128*S
  k = floor(log2 S) + 5                12..21
  R = RNE(4095*2^k / S)                U17, 65521 <= R <= 131040
  U = RNE(A*R / 2^k)                   S21, then the unchanged pv_to_context requant
"""
import torch

from ptq.contract.integer import round_divide, round_shift

DIRECT_E8 = {"algorithm": "direct_e8", "exp_bits": 8, "table_entries": 128,
             "probability_bits": 12, "ratio_shift_offset": 5}
EXP_MAX = 255


def is_direct_e8(options):
    algorithm = options.get("algorithm")
    if algorithm is None:
        return False
    if options != DIRECT_E8:
        raise ValueError(f"unsupported softmax configuration: {options}")
    return True


def table_name(attention):
    return attention+".softmax_exp"


def direct_exp_table(score_scale, score_bits, entries=DIRECT_E8["table_entries"]):
    """[heads, entries] U8 table RNE(255*exp(-scale*d)); every d >= entries must round to 0."""
    scale = torch.as_tensor(score_scale, dtype=torch.float64).reshape(-1, 1)
    if not torch.all(scale > 0) or not torch.isfinite(scale).all():
        raise ValueError("score scales must be positive and finite")
    if entries > 1 << score_bits:
        raise ValueError("table longer than the score code range")
    delta = torch.arange(entries, dtype=torch.float64)
    table = torch.round(EXP_MAX*torch.exp(-scale*delta))  # torch.round is ties-to-even
    if torch.any(table[:, 0] != EXP_MAX):
        raise ArithmeticError("T[0] must be 255")
    if entries < 1 << score_bits:
        tail = EXP_MAX*torch.exp(-scale.flatten()*entries)
        if torch.any(tail >= 0.5):
            raise ArithmeticError("a score difference >= table_entries does not round to 0")
    return table.to(torch.uint8)


def direct_exp(table, difference, allowed):
    """E[h, d] with d >= entries mapped to 0; masked keys are 0. difference is [..., heads, rows, keys]."""
    entries = table.shape[-1]
    heads = torch.arange(table.shape[0]).view(-1, 1, 1)
    inside = difference < entries
    values = table.to(torch.int64)[heads, difference.clamp(0, entries-1)]
    return torch.where(inside & allowed, values, torch.zeros_like(values))


def floor_log2(value):
    """Exact floor(log2 value) for positive int64 tensors."""
    value = torch.as_tensor(value, dtype=torch.int64)
    if torch.any(value <= 0):
        raise ValueError("positive values required")
    result = torch.zeros_like(value)
    for bit in range(1, 63):
        result += (value >= (1 << bit)).to(torch.int64)
    return result


def e8_ratio(denominator, probability_bits=12, offset=5):
    """(R, k) with k = floor(log2 S)+offset and R = RNE((2^b-1)*2^k/S); exact integers."""
    k = floor_log2(denominator)+offset
    numerator = ((1 << probability_bits)-1)*torch.bitwise_left_shift(torch.ones_like(k), k)
    return round_divide(numerator, denominator), k


def e8_normalize(accumulator, denominator, probability_bits=12, offset=5):
    """U = RNE(A*R/2^k) per row; accumulator [..., rows, dims], denominator [..., rows, 1]."""
    ratio, shift = e8_ratio(denominator, probability_bits, offset)
    return round_shift(torch.as_tensor(accumulator, dtype=torch.int64)*ratio, shift)
