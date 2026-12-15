"""Contract v2.0 arithmetic (R192 and SiLU from v1.3, residual with 8 guard bits), checked against the shipped tables (no W8 download)."""
from decimal import Decimal, localcontext
from fractions import Fraction
import hashlib
import json
import struct

import pytest
import torch
from safetensors.torch import load_file

from ptq.contract import rms_silu
from tb.golden import blocks as golden
from ptq.contract.fast_runtime import FastContractRuntime
from ptq.contract.runtime import ContractRuntime
from ptq.evaluation.fast import ARTIFACT, baseline_from_result
from ptq.experiments.shared_smooth import FOLD_NAME
from .helpers import small_artifact_runtime


@pytest.fixture(scope="module")
def tables():
    config = json.loads(ARTIFACT.read_text())
    assert config["name"] == FOLD_NAME and config["contract_version"] == "2.0"
    bundle = load_file(ARTIFACT.parent / config["coefficients"])
    # No MAC in the table and RMS tests. Only the weight names are needed by the loaders.
    weights = {name.removesuffix(".smooth.M")+".weight": torch.zeros(1, 1, dtype=torch.int8)
               for name in bundle if name.endswith(".smooth.M") and name != "lm_head.smooth.M"}
    weights["shared_embedding_lm_head.weight"] = torch.zeros(1, 1, dtype=torch.int8)
    return [cls.from_tensors(config, weights, bundle) for cls in (ContractRuntime, FastContractRuntime)]


def independent_nodes():
    with localcontext() as ctx:
        ctx.prec = 60
        return [min(16383, round(Decimal(131072) / Decimal(64+i).sqrt())) for i in range(193)]


def test_r192_complete_domain_and_survey_packing(tables):
    nodes = independent_nodes()
    exported = tables[0].coefficients["rms.r192_nodes"]
    assert exported.tolist() == nodes == rms_silu.r192_nodes().tolist()
    # Independent subtract form. All divisions by 1024 here are exact in binary64.
    words, expected = bytearray(), []
    for a, b in zip(nodes, nodes[1:]):
        words.extend(struct.pack("<I", (a << 7) | (a-b)))
        expected.extend(round(a - (a-b)*f/1024) for f in range(1024))
    assert hashlib.sha256(words).hexdigest() == "946396f4f14a14bff39c26fc44120f17c925aa0f0b915fe7df65d087b9ed55c3"
    assert rms_silu.interpolate(torch.arange(65536, 262144), exported).tolist() == expected
    assert min(expected) == 8192 and max(expected) == 16383


def test_all_silu_codes_against_high_precision_function(tables):
    reference = tables[0]
    assert reference.config["table_sha256"]["silu_lut"] == "5741ae297d2415648270483a72e0ef082eb53d8051f7e93a2985153ffba6e81e"
    codes = torch.arange(-2048, 2048, dtype=torch.int16)
    with localcontext() as ctx:
        ctx.prec = 50
        for layer in range(30):
            prefix = f"model.layers.{layer}.mlp."
            a = Decimal.from_float(reference.formats[prefix+"gate_proj.output"].scale)
            b = Decimal.from_float(reference.formats[prefix+"silu_output"].scale)
            expected = []
            for x in range(-2048, 2048):
                z = x*a
                expected.append(max(-2048, min(2047, round(z / (1+(-z).exp()) / b))))
            assert rms_silu.silu_table(float(a), float(b)).tolist() == expected
            for runtime in tables:
                actual = runtime._silu(layer, codes)
                assert actual.dtype == torch.int64 and actual.tolist() == expected


def test_all_norms_against_fraction_oracle(tables):
    nodes = independent_nodes()
    bundle = tables[0].coefficients
    names = [k.removesuffix(".epsilon") for k in bundle if k.endswith(".epsilon")]
    assert len(names) == 61
    for name in names:
        if name == "model.norm":
            source = "model.layers.29.residual_after_ffn"
        else:
            index = int(name.split(".")[2])
            if "post_attention" in name:
                source = f"model.layers.{index}.residual_after_attention"
            else:
                source = f"model.layers.{index-1}.residual_after_ffn" if index else "model.embed_tokens.output"
        fmt = tables[0].formats[source]
        lo, hi = fmt.bounds
        rows = [[0]*576, [lo]*576, [hi]+[0]*575, [lo, hi, 1, -3]*144, list(range(-16, 16))*18]
        mt, st = (int(bundle[name+".to_t."+k]) for k in ("M", "shift"))
        gamma, shifts = (bundle[name+".gamma_output."+k].flatten().tolist() for k in ("M", "shift"))
        assert int(bundle[name+".epsilon"]) == 10995116
        expected = []
        for row in rows:
            t = round(sum(x*x for x in row)*mt*Fraction(2)**(-st)) + 10995116
            k = (t.bit_length()-41)//2
            m = min(262143, max(65536, round(Fraction(t, 1 << (24+2*k)))))
            h, f = divmod(m-65536, 1024)
            u = round(nodes[h]-Fraction(f*(nodes[h]-nodes[h+1]), 1024))
            expected.append([max(-2048, min(2047, round(Fraction(x*u*g, 1 << (s+14+k)))))
                             for x, g, s in zip(row, gamma, shifts)])
        codes = torch.tensor(rows, dtype=torch.int16)
        out = golden.rmsnorm(name, codes, bundle)
        assert out[name+".output"].tolist() == expected
        for runtime in tables:
            assert runtime._rms(name, codes, fmt).tolist() == expected


def test_ffn_golden_boundaries_and_single_product_rounding(tables):
    bundle = tables[0].coefficients
    gate = torch.tensor([-2048, 2047, -1, 0, 1, 2047, 51, -39], dtype=torch.int16).repeat(192)
    up = torch.tensor([2047, -2048, 2047, 0, 1, 2047, -49, 123], dtype=torch.int16).repeat(192)
    for layer in range(30):
        prefix = f"model.layers.{layer}.mlp."
        out = golden.ffn_product(layer, gate, up, bundle)
        assert set(out) == {prefix+"silu_output", prefix+"gate_product"} <= tables[0].formats.keys()
        y = tables[0]._silu(layer, gate)
        assert torch.equal(out[prefix+"silu_output"], y)
        m, s = (bundle[prefix+"product."+key].flatten().tolist() for key in ("M", "shift"))
        expected = [max(-2048, min(2047, round(Fraction(a*b*c, 1 << d))))
                    for a, b, c, d in zip(y.tolist(), up.tolist(), m, s)]
        assert out[prefix+"gate_product"].tolist() == expected
        assert tables[1]._product(layer, y, up).tolist() == expected


@pytest.mark.parametrize("r192,direct", [(True, False), (False, True), (True, True)])
def test_individual_and_combined_variants(r192, direct):
    old = small_artifact_runtime("direct_e8")
    config, bundle = old.config, old.coefficients
    if r192:
        config["nonlinear"]["rms"] = dict(rms_silu.R192)
        del bundle["rms.seed_lut"]
        bundle[rms_silu.NODES] = rms_silu.r192_nodes()
    if direct:
        config["nonlinear"]["silu"] = dict(rms_silu.SILU_LUT)
        for key in ("gate_proj.output", "silu_output"):
            config["formats"]["model.layers.0.mlp."+key]["bits"] = 12
        bundle = {key: value for key, value in bundle.items() if ".pwl." not in key}
        bundle[rms_silu.silu_name(0)] = rms_silu.silu_table(1., 1.)
    config["table_sha256"] = rms_silu.table_hashes(bundle, 1, r192, direct)
    ids = torch.tensor([[0, 2, 5, 4, 6]])
    ref, fast = (cls.from_tensors(config, old.weights, bundle) for cls in (ContractRuntime, FastContractRuntime))
    assert torch.equal(ref(input_ids=ids).logit_codes, fast(input_ids=ids).logit_codes)


def test_reject_invalid_artifacts(tables):
    ref = tables[0]
    config, bundle = ref.config, ref.coefficients
    bad = {**config["nonlinear"], "rms": {"seed_entries": 64}}
    with pytest.raises(ValueError, match="inconsistent v2.0"):
        ContractRuntime({**config, "nonlinear": bad}, ref.weights, bundle)
    for key in ("rms.r192_nodes", "model.layers.11.mlp.silu_lut"):
        with pytest.raises(ValueError, match="missing"):
            ContractRuntime(config, ref.weights, {k: v for k, v in bundle.items() if k != key})
        with pytest.raises(ValueError, match="invalid"):
            ContractRuntime(config, ref.weights, {**bundle, key: bundle[key][:-1]})
        corrupt = bundle[key].clone()
        corrupt[40] += 1
        with pytest.raises(ValueError, match="SHA-256"):
            ContractRuntime(config, ref.weights, {**bundle, key: corrupt})


def test_old_result_cannot_overwrite_v2_baseline(tmp_path):
    with pytest.raises(ValueError, match="v2.0"):
        baseline_from_result({"mode": "full", "status": "complete", "identity": {}}, tmp_path/"old.json")


def test_residual_alignment_uses_eight_guard_bits(tables):
    """Contract §10 v2.0: c = 2^8 * delta_branch / delta_target, M16; y = sat16(RNE((L+R)/2^8))."""
    reference, fast = tables
    assert reference.residual_guard == fast.residual_guard == 8
    for layer in range(30):
        prefix = f"model.layers.{layer}"
        pairs = ((prefix+".residual_after_attention",
                  "model.embed_tokens.output" if layer == 0 else f"model.layers.{layer-1}.residual_after_ffn",
                  prefix+".self_attn.o_proj.output"),
                 (prefix+".residual_after_ffn", prefix+".residual_after_attention", prefix+".mlp.down_proj.output"))
        for target, left, right in pairs:
            for branch, source in (("left_to_guard", left), ("right_to_guard", right)):
                ratio = (Fraction(reference.formats[source].scale)*256)/Fraction(reference.formats[target].scale)
                exponent = 0
                while ratio >= 1:
                    ratio, exponent = ratio/2, exponent+1
                while ratio < Fraction(1, 2):
                    ratio, exponent = ratio*2, exponent-1
                scaled = ratio*65536
                multiplier = int(scaled)+(1 if scaled-int(scaled) > Fraction(1, 2)
                                          or (scaled-int(scaled) == Fraction(1, 2) and int(scaled) % 2) else 0)
                shift = 16-exponent
                if multiplier == 65536:
                    multiplier, shift = 32768, shift-1
                name = f"{target}.{branch}"
                assert int(reference.coefficients[name+".M"]) == multiplier
                assert int(reference.coefficients[name+".shift"]) == shift
    # One element checked by hand: layer 0, after attention (spec §6.11.1 example).
    left, right = torch.tensor([100]), torch.tensor([-2000])
    for runtime in (reference, fast):
        assert runtime._residual(0, "attention", left, right).tolist() == [9003]
