"""Shared small models, artifact fixtures and independent scalar oracles."""
from fractions import Fraction

import numpy as np
import torch
from transformers import LlamaConfig, LlamaForCausalLM

from ptq.contract import adapter as contract
from ptq.contract import softmax as softmax_contract
from ptq.contract.runtime import ContractRuntime


def reference_divide(numerator, denominator):
    """Fraction.__round__ implements nearest/even independently of the DUT."""
    return round(Fraction(int(numerator), int(denominator)))


def reference_shift(value, shift):
    if shift >= 0:
        return reference_divide(value, 1 << shift)
    return int(value) * (1 << -shift)


def reference_clamp(value, bits, signed=True):
    lower = -(1 << (bits - 1)) if signed else 0
    upper = (1 << (bits - int(signed))) - 1
    return min(upper, max(lower, int(value)))


def tiny_model():
    torch.manual_seed(1234)
    return LlamaForCausalLM(LlamaConfig(vocab_size=23, hidden_size=12, intermediate_size=24,
        num_hidden_layers=2, num_attention_heads=3, num_key_value_heads=1,
        tie_word_embeddings=True, attn_implementation="eager")).eval()


def small_artifact_runtime(softmax="index_p12"):
    """One-layer artifact; softmax="direct_e8" gives the contract v1.2 Softmax instead of IndexSoftmax P12."""
    hidden, intermediate, vocab, query_heads, kv_heads, head_dim = 4, 6, 7, 2, 1, 2
    formats = {}

    def add_format(name, bits=8, scale=1., axis=None, signed=True):
        formats[name] = contract.Format(bits, scale, axis, not signed).dictionary()

    add_format("model.embed_tokens.output")
    for layer in range(1):
        prefix = f"model.layers.{layer}"
        add_format(prefix+".input_layernorm.output")
        add_format(prefix+".post_attention_layernorm.output")
        add_format(prefix+".residual_after_attention")
        add_format(prefix+".residual_after_ffn")
        attention = prefix+".self_attn"
        add_format(attention+".q_proj.output", scale=[1.]*hidden, axis=-1)
        add_format(attention+".k_proj.output", scale=[1.]*kv_heads*head_dim, axis=-1)
        add_format(attention+".query_post_rope", scale=[1.]*query_heads, axis=1)
        add_format(attention+".score", scale=[1.]*query_heads, axis=1)
        add_format(attention+".probability_unmasked", bits=12, scale=1/4095, signed=False)
        add_format(attention+".context")
        add_format(attention+".o_proj.output")
        mlp = prefix+".mlp"
        for name, count in (("gate_proj.output", intermediate), ("up_proj.output", intermediate),
                            ("silu_output", intermediate), ("gate_product", intermediate),
                            ("down_proj.output", hidden)):
            add_format(mlp+"."+name)
    add_format("model.norm.output")
    add_format("lm_head.output")

    rng = np.random.default_rng(29)
    weights = {"shared_embedding_lm_head.weight": torch.from_numpy(rng.integers(-4, 5, (vocab, hidden), dtype=np.int8))}
    for name, shape in {
        "model.layers.0.self_attn.q_proj.weight":(hidden, hidden),
        "model.layers.0.self_attn.k_proj.weight":(kv_heads*head_dim, hidden),
        "model.layers.0.self_attn.v_proj.weight":(kv_heads*head_dim, hidden),
        "model.layers.0.self_attn.o_proj.weight":(hidden, hidden),
        "model.layers.0.mlp.gate_proj.weight":(intermediate, hidden),
        "model.layers.0.mlp.up_proj.weight":(intermediate, hidden),
        "model.layers.0.mlp.down_proj.weight":(hidden, intermediate),
    }.items():
        weights[name] = torch.from_numpy(rng.integers(-4, 5, shape, dtype=np.int8))

    coefficients = {}

    def pair(name, value):
        multiplier, shift = contract.encode_multiplier(value, 24)
        coefficients[name+".M"] = multiplier.to(torch.int32)
        coefficients[name+".shift"] = shift.to(torch.int16)

    pair("embedding.to_residual", torch.ones(vocab))
    linear_shapes = {
        "model.layers.0.self_attn.q_proj":hidden,
        "model.layers.0.self_attn.k_proj":kv_heads*head_dim,
        "model.layers.0.self_attn.v_proj":kv_heads*head_dim,
        "model.layers.0.self_attn.o_proj":hidden,
        "model.layers.0.mlp.gate_proj":intermediate,
        "model.layers.0.mlp.up_proj":intermediate,
        "model.layers.0.mlp.down_proj":hidden,
        "lm_head":vocab,
    }
    for name, _ in linear_shapes.items():
        pair(name+".smooth", 1.)
        if name.endswith(".v_proj"):
            pair(name+".to_v_cache", torch.ones(kv_heads*head_dim))
        else:
            pair(name+".output", 1.)
    pair("model.layers.0.self_attn.q_rope_to_qk", torch.ones(query_heads))
    pair("model.layers.0.self_attn.k_rope_to_cache", torch.ones(kv_heads))
    pair("model.layers.0.self_attn.qk_to_score", torch.ones(query_heads))
    pair("model.layers.0.self_attn.score_to_index", (32-1)/8)
    pair("model.layers.0.self_attn.pv_to_context", torch.full((query_heads,), 1/4095))
    for name in ("model.layers.0.residual_after_attention", "model.layers.0.residual_after_ffn"):
        pair(name+".left_to_guard", 1 << 20)
        pair(name+".right_to_guard", 1 << 20)
    for name in ("model.layers.0.input_layernorm", "model.layers.0.post_attention_layernorm", "model.norm"):
        pair(name+".to_t", (1 << 40)/hidden)
        pair(name+".gamma_output", torch.ones(hidden))
        coefficients[name+".epsilon"] = torch.tensor(round(1e-5*(1 << 40)), dtype=torch.int32)
    pwl = "model.layers.0.mlp.pwl."
    coefficients[pwl+"breakpoints"] = torch.tensor([-1000, 1000], dtype=torch.int32)
    coefficients[pwl+"slopes"] = torch.tensor([1], dtype=torch.int32)
    coefficients[pwl+"intercepts"] = torch.tensor([0], dtype=torch.int32)
    coefficients[pwl+"shifts"] = torch.tensor([0], dtype=torch.int16)
    pair("model.layers.0.mlp.pwl.positive", 1.)
    pair("model.layers.0.mlp.product", 1.)
    coefficients["rope.cos"] = torch.full((512, head_dim//2), (1 << 15)-1, dtype=torch.int16)
    coefficients["rope.sin"] = torch.zeros((512, head_dim//2), dtype=torch.int16)
    coefficients["softmax.exp_lut"] = contract.softmax_lut(8, 32).to(torch.uint8)
    coefficients["rms.seed_lut"] = contract.rms_seed_lut(64).to(torch.int16)
    config = {
        "artifact_format":"tinyllm_integer_contract_v1",
        "formats":formats,
        "model":{"layers":1,"hidden_size":hidden,"intermediate_size":intermediate,
                 "vocab_size":vocab,"query_heads":query_heads,"kv_heads":kv_heads,
                 "head_dim":head_dim,"rope_theta":100000.,"max_positions":512},
        "nonlinear":{"rms":{"seed_entries":64},"rope":{"coefficient_bits":16},
                     "softmax":{"entries":32,"c":8,"probability_bits":12},
                     "silu":{"segments":1,"threshold":8}},
        "nonlinear_contract":{"rms_t_fractional_bits":40},
        "aligned_norm_inputs":{},
    }
    if softmax == "direct_e8":
        attention = "model.layers.0.self_attn"
        del coefficients["softmax.exp_lut"], coefficients[attention+".score_to_index.M"], \
            coefficients[attention+".score_to_index.shift"], formats[attention+".probability_unmasked"]
        coefficients[softmax_contract.table_name(attention)] = softmax_contract.direct_exp_table(
            formats[attention+".score"]["scale"], formats[attention+".score"]["bits"])
        config["nonlinear"]["softmax"] = dict(softmax_contract.DIRECT_E8)
    elif softmax != "index_p12":
        raise ValueError(softmax)
    return ContractRuntime.from_tensors(config, weights, coefficients)
