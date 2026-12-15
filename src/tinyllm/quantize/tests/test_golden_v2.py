"""Independent scalar oracles for the remaining v2.0 golden blocks."""
from fractions import Fraction

import pytest
import torch
from safetensors.torch import load_file

from ptq.evaluation.fast import ARTIFACT, read_json
from tb.golden import blocks


def clip(value, minimum, maximum):
    return min(maximum, max(minimum, value))


def test_embedding_and_tied_head_use_row_coefficients_and_choose_lowest_id_on_tie():
    weight = torch.tensor([[-128, -3, 1, 127],
                           [-1, 3, -128, 127],
                           [-1, 3, -128, 127]], dtype=torch.int8)
    coefficients = {"embedding.to_residual.M": torch.tensor([5, 1, 1]),
                    "embedding.to_residual.shift": torch.tensor([1, 1, 1])}
    ids = torch.tensor([[2, 0, 1]])
    embedded = blocks.embedding(ids, weight, coefficients)
    expected = [[clip(round(Fraction(w*m, 2)), -128, 127) for w in weight[i].tolist()]
                for i, m in [(2, 1), (0, 5), (1, 1)]]
    assert embedded.tolist() == [expected]

    source = torch.tensor([[[0, 0, -1, 0], [0, 0, 0, 0]]], dtype=torch.int16)
    head = blocks.linear(source, weight, torch.ones(3, dtype=torch.int32),
                         torch.zeros(3, dtype=torch.int8), (-128, 127))
    assert head.tolist() == [[[-1, 127, 127], [0, 0, 0]]]
    assert blocks.greedy(head).tolist() == [[1, 0]]


def test_linear_max_reduction_cancellation_and_signed_rne():
    source = [[-2048]*1536, [2047]*1536, [1]+[0]*1535]
    weights = [[-128]*1536, [127]*1536, [-128, 127]*768, [3]+[0]*1535, [-3]+[0]*1535]
    multipliers, shifts = [1, 1, 3, 1, 1], [15, 15, 7, 1, 1]
    expected = [[clip(round(Fraction(sum(a*b for a, b in zip(x, w))*m, 1 << s)), -2048, 2047)
                 for w, m, s in zip(weights, multipliers, shifts)] for x in source]
    actual = blocks.linear(torch.tensor(source, dtype=torch.int16), torch.tensor(weights, dtype=torch.int8),
                           torch.tensor(multipliers), torch.tensor(shifts), (-2048, 2047))
    assert actual.tolist() == expected


def test_rope_rom_endpoints_widened_split_half():
    config = read_json(ARTIFACT)
    coefficients = load_file(ARTIFACT.parent/config["coefficients"])
    cosine, sine = coefficients["rope.cos"], coefficients["rope.sin"]
    a = [-128, -128, 127, 127]*8
    b = [-128, 127, -128, 127]*8
    actual = blocks.rope(torch.tensor([[[a+b, a+b]]], dtype=torch.int8),
                         torch.tensor([0, 511]), cosine, sine)
    expected = []
    for pos in (0, 511):
        pairs = list(zip(a, b, cosine[pos].tolist(), sine[pos].tolist()))
        expected.append([round(Fraction(x*c-y*s, 32767)) for x, y, c, s in pairs]
                        + [round(Fraction(y*c+x*s, 32767)) for x, y, c, s in pairs])
    assert actual.tolist() == [[expected]]
    assert expected[0] == a+b
    assert min(expected[1]) < -128 and max(expected[1]) > 127


def test_native_cache_append_and_gqa_qk():
    query = [[-128]*64, [127]*64, [-128, 127]*32]*3
    keys = [[[-128]*64, [127]*64], [[127]*64, [-128, 127]*32], [[9]*64, [-9]*64]]
    shape = (1, 3, 2, 64)
    key = torch.tensor(keys, dtype=torch.int8).reshape(shape)
    value = -key.long()-1
    first = blocks.append_kv(None, key[..., :1, :], value[..., :1, :])
    full_key, full_value = blocks.append_kv(first, key[..., 1:, :], value[..., 1:, :])
    assert first[0].shape == first[1].shape == (1, 3, 1, 64)
    assert torch.equal(first[0], key[..., :1, :])
    assert torch.equal(first[1], value[..., :1, :])
    assert torch.equal(full_key, key) and torch.equal(full_value, value)
    assert full_key.dtype == full_value.dtype == torch.int8

    multipliers, shifts = [11, *range(2, 10)], [16]*9
    bundle = {"attn.qk_to_score.M": torch.tensor(multipliers), "attn.qk_to_score.shift": torch.tensor(shifts)}
    actual = blocks.qk(torch.tensor(query, dtype=torch.int8)[None, :, None, :],
                       full_key, torch.arange(9)//3, bundle, "attn")
    expected = [[[clip(round(Fraction(sum(a*b for a, b in zip(q, k))*multipliers[h], 1 << shifts[h])), -128, 127)
                  for k in keys[h//3]]] for h, q in enumerate(query)]
    assert actual.tolist() == [expected]


def test_softmax_causal_mask_signed_difference_and_cutoff():
    table = torch.tensor([[255, *range(127, 0, -1)], [255, *([7]*127)]], dtype=torch.uint8)
    # The masked +127 must neither set max nor enter the denominator.
    row = [-128, -127, -126, 0, 127, 1]
    valid = [True, True, True, True, False, True]
    scores = torch.tensor([[row, row]], dtype=torch.int8)[:, :, None, :]
    allowed = torch.tensor([valid])
    actual, total = blocks.softmax(scores, allowed, table)
    high = max(s for s, keep in zip(row, valid) if keep)
    expected = [[lut[high-s] if keep and high-s < 128 else 0 for s, keep in zip(row, valid)]
                for lut in table.tolist()]
    assert actual.tolist() == [[[r] for r in expected]]
    assert total.tolist() == [[[[sum(r)]] for r in expected]]
    with pytest.raises(ValueError, match="no valid key"):
        blocks.softmax(scores, torch.zeros_like(allowed), table)


@pytest.mark.parametrize("length", [1, 63, 64, 65, 512])
def test_e8_pv_uniform_peaked_negative_and_context_requant(length):
    value_rows = [[-128 if i % 2 == 0 else 127, (i % 256)-128] for i in range(length)]
    active_rows = [[255]*length, [255]+[0]*(length-1)]
    # Two query heads share one native value head but have different output coefficients.
    exps = torch.tensor([[active_rows, active_rows[::-1]]], dtype=torch.uint8)
    sums = exps.sum(-1, keepdim=True)
    vals = torch.tensor([[value_rows]], dtype=torch.int8)
    multipliers = [[32770, 65534], [65534, 32770]]
    shifts = [[19, 25], [20, 21]]
    bundle = {"attn.pv_to_context.M": torch.tensor(multipliers), "attn.pv_to_context.shift": torch.tensor(shifts)}

    expected = []
    for head, rows in enumerate([active_rows, active_rows[::-1]]):
        contexts = []
        for weights in rows:
            total = sum(weights)
            k = len(bin(total)[2:])+4
            reciprocal = round(Fraction(4095*2**k, total))
            context = []
            for dim, feature in enumerate(zip(*value_rows)):
                ev = sum(e*v for e, v in zip(weights, feature))
                normalized = round(Fraction(ev*reciprocal, 2**k))
                code = round(Fraction(normalized*multipliers[head][dim], 2**shifts[head][dim]))
                context.append(clip(code, -2048, 2047))
            contexts.append(context)
        expected.append(contexts)
    assert blocks.pv(exps, sums, vals, torch.tensor([0, 0]), bundle, "attn").tolist() == [expected]


def test_e8_reciprocal_ties_and_signed_extremes():
    denominators = [255, 256, 511, 512, 65535, 65536, 130560]
    accumulators = [[-128*s, 127*s, -128, 128] for s in denominators]
    expected = []
    for row, s in zip(accumulators, denominators):
        divisor = 32*(2**(len(bin(s)[2:])-1))
        reciprocal = round(Fraction(4095*divisor, s))
        expected.append([round(Fraction(a*reciprocal, divisor)) for a in row])
    assert blocks.e8_normalize(torch.tensor(accumulators), torch.tensor(denominators)[:, None]).tolist() == expected


def test_residual_guard_cancellation_signed_ties_and_saturation():
    left = [32767, -32768, 1234, -1234, 1, -1, 0, 0, 0, 0, 0, 0]
    right = [32767, -32768, -1234, 1234, 1, -1, 1, 3, -1, -3, 1, 3]
    rm = [512, 512, 512, 512, 255, 255, 256, 256, 256, 256, 257, 257]
    bundle = {"residual.left_to_guard.M": torch.tensor(512), "residual.left_to_guard.shift": torch.tensor(1),
              "residual.right_to_guard.M": torch.tensor(rm), "residual.right_to_guard.shift": torch.tensor(1)}
    expected = [clip(round(Fraction(a*256+round(Fraction(b*m, 2)), 256)), -32768, 32767)
                for a, b, m in zip(left, right, rm)]
    assert blocks.residual("residual", torch.tensor(left, dtype=torch.int16),
                           torch.tensor(right, dtype=torch.int16), bundle).tolist() == expected
