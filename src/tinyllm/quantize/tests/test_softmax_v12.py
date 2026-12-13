"""Contract v1.2 Softmax: direct exponential table (D) and E8 normalization after EV."""
import math

import pytest
import torch

from ptq.contract import fast_runtime as fast
from ptq.contract import softmax as sm
from .helpers import reference_divide, small_artifact_runtime


def oracle_table(scale, entries=128):
    # Python round() on a float is ties-to-even, independent of torch.
    return [[round(255*math.exp(-s*d)) for d in range(entries)] for s in scale]


def oracle_e8(a, s):
    k = s.bit_length()-1+5
    r = reference_divide(4095*(1 << k), s)
    return reference_divide(a*r, 1 << k), r, k


def test_direct_table_matches_oracle_and_rejects_a_nonzero_tail():
    scale = [0.0491, 0.0625, 0.0937, 0.25]
    table = sm.direct_exp_table(scale, 8)
    assert table.dtype == torch.uint8 and table.shape == (4, 128)
    assert table.tolist() == oracle_table(scale)
    assert torch.all(table[:, 0] == 255)
    with pytest.raises(ArithmeticError, match="round to 0"):
        sm.direct_exp_table([0.04], 8)  # 255*exp(-0.04*128) = 1.5
    assert sm.direct_exp_table([0.04], 7).shape == (1, 128)  # the 7-bit score range ends at 127


def test_direct_exp_maps_long_differences_and_masked_keys_to_zero():
    table = sm.direct_exp_table([0.1, 0.2], 8)
    difference = torch.tensor([[[0, 1, 127, 128, 255]], [[0, 5, 60, 200, 3]]])
    allowed = torch.tensor([[[True, True, True, True, True]], [[True, False, True, True, True]]])
    got = sm.direct_exp(table, difference, allowed)
    expected = [[[table[0, 0], table[0, 1], table[0, 127], 0, 0]], [[table[1, 0], 0, table[1, 60], 0, table[1, 3]]]]
    assert got.tolist() == torch.tensor(expected).tolist()


def test_e8_ratio_range_and_bounds_over_every_denominator():
    s = torch.arange(255, 512*255+1)
    r, k = sm.e8_ratio(s.view(-1, 1))
    assert int(k.min()) == 12 and int(k.max()) == 21
    assert int(r.min()) == 65521 and int(r.max()) == 131040 < 1 << 17
    assert torch.equal(sm.floor_log2(s), torch.tensor([v.bit_length()-1 for v in s.tolist()]))
    # |A| <= 128*S, so |U| = |A*R/2^k| stays within S21 and |A*R| < 2**41.
    a = 128*s.view(-1, 1)
    assert int((a*r).abs().max()) < 1 << 41
    u = sm.e8_normalize(torch.cat((a, -a), -1), s.view(-1, 1))
    assert int(u.abs().max()) <= 524164 < 1 << 20


def test_e8_normalize_matches_fraction_oracle_including_ties():
    generator = torch.Generator().manual_seed(7)
    s = torch.cat((torch.tensor([255, 256, 511, 512, 4095, 65535, 65536, 130560]),
                   torch.randint(255, 130561, (200,), generator=generator)))
    a = torch.randint(-128*255, 128*255+1, (s.numel(), 6), generator=generator)
    a = torch.minimum(a, 128*s.view(-1, 1))
    got = sm.e8_normalize(a, s.view(-1, 1))
    for row, (values, denominator) in enumerate(zip(a.tolist(), s.tolist())):
        assert got[row].tolist() == [oracle_e8(v, denominator)[0] for v in values]
    # S=256: k=13, R=131040, U=A*4095/256 is a tie when A = 128 (mod 256); RNE keeps the even neighbour.
    assert oracle_e8(128, 256) == (2048, 131040, 13)
    assert sm.e8_normalize(torch.tensor([128, 384, -128]), torch.tensor([256])).tolist() == [2048, 6142, -2048]


def test_fast_and_reference_runtime_agree_on_v12_artifact_full_cache_and_packed():
    oracle = small_artifact_runtime("direct_e8")
    runtime = fast.FastContractRuntime.from_tensors(oracle.config, oracle.weights, oracle.coefficients)
    assert oracle.softmax_direct_e8 and runtime.softmax_direct_e8
    ids = torch.arange(259).remainder(7).view(1, -1)
    mask = torch.ones_like(ids)
    mask[:, 67:75] = 0
    with torch.inference_mode():
        expected = oracle(input_ids=ids, attention_mask=mask)
        actual = runtime(input_ids=ids, attention_mask=mask)
        assert torch.equal(actual.logit_codes, expected.logit_codes)
        short = ids[0, :40].tolist()
        full = oracle(input_ids=torch.tensor([short])).logit_codes[0]
        _, cached, preserved = runtime.cached_outputs(short, 9, verify_prefix=True)
        _, cached_ref, _ = oracle.cached_outputs(short, 9, verify_prefix=True)
        assert preserved and torch.equal(cached, full) and torch.equal(cached_ref, full)


def test_v12_attention_equals_independent_oracle():
    runtime = small_artifact_runtime("direct_e8")
    prefix = "model.layers.0.self_attn"
    table = runtime.coefficients[sm.table_name(prefix)].tolist()
    scores = torch.tensor([[[[5, -3, 5, 120, -128, 0]], [[0, 1, 2, 3, 4, 127]]]])
    allowed = torch.tensor([True, True, True, True, False, True]).expand_as(scores)
    exp = runtime._softmax(scores, allowed, prefix)
    values = torch.tensor([[3, -7], [127, -128], [0, 1], [-5, 60], [100, 100], [1, 2]])
    for h in range(2):
        row = scores[0, h, 0].tolist()
        top = max(v for v, ok in zip(row, allowed[0, h, 0].tolist()) if ok)
        e = [table[h][top-v] if ok and top-v < 128 else 0 for v, ok in zip(row, allowed[0, h, 0].tolist())]
        assert exp[0, h, 0].tolist() == e
        a = [sum(ei*int(values[i, d]) for i, ei in enumerate(e)) for d in range(2)]
        u = sm.e8_normalize(torch.tensor(a), torch.tensor([sum(e)]))
        assert u.tolist() == [oracle_e8(x, sum(e))[0] for x in a]


def test_legacy_index_softmax_artifact_is_unchanged():
    runtime = small_artifact_runtime()
    assert not runtime.softmax_direct_e8 and "softmax.exp_lut" in runtime.coefficients
    with pytest.raises(ValueError, match="unsupported softmax"):
        sm.is_direct_e8({**sm.DIRECT_E8, "table_entries": 64})
