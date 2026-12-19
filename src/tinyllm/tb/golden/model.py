"""Compose the v2.0 arithmetic blocks for prefill and cached decode."""
from dataclasses import dataclass

import torch

from tb.golden import blocks


@dataclass(frozen=True)
class GoldenOutput:
    logit_codes: torch.Tensor
    token_ids: torch.Tensor
    cache: tuple[tuple[torch.Tensor, torch.Tensor], ...]


def _ignore_boundary(name, codes):
    pass


class GoldenModel:
    def __init__(self, config, weights, coefficients):
        if config.get("contract_version") != "2.0":
            raise ValueError("GoldenModel requires numerical contract v2.0")
        self.config = config
        self.weights = weights
        self.coefficients = coefficients
        self.geometry = config["model"]
        self.query_heads = self.geometry["query_heads"]
        self.native_kv_heads = self.geometry["kv_heads"]
        self.head_dim = self.geometry["head_dim"]
        self.kv_head_map = torch.arange(self.query_heads) // (self.query_heads // self.native_kv_heads)

    def _linear(self, name, source, *, to_v_cache=False):
        weight = self.weights[blocks.TIED_WEIGHT if name == "lm_head" else name+".weight"]
        key = name+(".to_v_cache" if to_v_cache else ".output")
        bounds = (-128, 127) if to_v_cache else self.config["formats"][key]["code_range"]
        return blocks.linear(source, weight, self.coefficients[key+".M"], self.coefficients[key+".shift"], bounds)

    def _norm(self, name, source, observe):
        boundaries = blocks.rmsnorm(name, source, self.coefficients)
        for key, codes in boundaries.items():
            observe(key, codes)
        return boundaries[name+".output"]

    def _heads(self, codes, count):
        return codes.unflatten(-1, (count, self.head_dim)).transpose(1, 2)

    def _attention(self, layer, source, positions, old_kv, observe):
        prefix = layer+".self_attn"
        coeff = self.coefficients
        q = self._linear(prefix+".q_proj", source)
        k = self._linear(prefix+".k_proj", source)
        v = self._linear(prefix+".v_proj", source, to_v_cache=True)
        observe(prefix+".q_proj.output", q)
        observe(prefix+".k_proj.output", k)
        q = blocks.rope(self._heads(q, self.query_heads), positions, coeff["rope.cos"], coeff["rope.sin"])
        k = blocks.rope(self._heads(k, self.native_kv_heads), positions, coeff["rope.cos"], coeff["rope.sin"])
        q = blocks.requant(q, coeff, prefix+".q_rope_to_qk", (1, -1, 1, 1)).clamp(-128, 127)
        k = blocks.requant(k, coeff, prefix+".k_rope_to_cache", (1, -1, 1, 1)).clamp(-128, 127)
        observe(prefix+".query_post_rope", q)
        cache = blocks.append_kv(old_kv, k, self._heads(v, self.native_kv_heads))
        keys, values = cache
        scores = blocks.qk(q, keys, self.kv_head_map, coeff, prefix)
        observe(prefix+".score", scores)
        allowed = torch.arange(keys.shape[-2]) <= positions[:, None]
        exponential, denominator = blocks.softmax(scores, allowed, coeff[prefix+".softmax_exp"])
        context = blocks.pv(exponential, denominator, values, self.kv_head_map, coeff, prefix)
        context = context.transpose(1, 2).flatten(-2)
        observe(prefix+".context", context)
        output = self._linear(prefix+".o_proj", context)
        observe(prefix+".o_proj.output", output)
        return output, cache

    @torch.inference_mode()
    def forward(self, ids, positions, cache=None, *, observe=_ignore_boundary, final_token_only=False):
        """Run a contiguous block. Call observe(name, codes) at each config.formats boundary.

        The returned cache contains the entire prefix and new K/V in native head order.
        The input cache can be reused unchanged for another invocation.
        With final_token_only, the final norm and head evaluate only the last position.
        """
        ids = torch.as_tensor(ids, dtype=torch.long)
        if ids.ndim == 2 and ids.shape[0] == 1:
            ids = ids[0]
        if ids.ndim != 1:
            raise ValueError("input_ids must have shape [sequence] or [1, sequence]")
        positions = torch.as_tensor(positions, dtype=torch.long).reshape(-1)
        layers = self.geometry["layers"]
        if cache is not None and len(cache) != layers:
            raise ValueError("wrong number of layers in KV cache")
        previous = 0 if cache is None else cache[0][0].shape[-2]
        if not 0 < ids.numel() <= self.geometry["max_positions"]-previous:
            raise ValueError("invalid context length")
        if not torch.equal(positions, torch.arange(previous, previous+ids.numel())):
            raise ValueError("positions must continue the KV prefix")
        if not ((ids >= 0) & (ids < self.geometry["vocab_size"])).all():
            raise ValueError("token ID outside the vocabulary")

        updated_cache = []
        hidden = blocks.embedding(ids[None], self.weights[blocks.TIED_WEIGHT], self.coefficients)
        observe("model.embed_tokens.output", hidden)
        for index in range(layers):
            layer = f"model.layers.{index}"
            normalized = self._norm(layer+".input_layernorm", hidden, observe)
            attention, kv = self._attention(layer, normalized, positions, None if cache is None else cache[index], observe)
            updated_cache.append(kv)
            name = layer+".residual_after_attention"
            hidden = blocks.residual(name, hidden, attention, self.coefficients)
            observe(name, hidden)
            normalized = self._norm(layer+".post_attention_layernorm", hidden, observe)
            mlp = layer+".mlp"
            gate = self._linear(mlp+".gate_proj", normalized)
            up = self._linear(mlp+".up_proj", normalized)
            observe(mlp+".gate_proj.output", gate)
            observe(mlp+".up_proj.output", up)
            product = blocks.ffn_product(index, gate, up, self.coefficients)
            for name, codes in product.items():
                observe(name, codes)
            down = self._linear(mlp+".down_proj", product[mlp+".gate_product"])
            observe(mlp+".down_proj.output", down)
            name = layer+".residual_after_ffn"
            hidden = blocks.residual(name, hidden, down, self.coefficients)
            observe(name, hidden)
        final = self._norm("model.norm", hidden[:, -1:] if final_token_only else hidden, observe)
        logits = self._linear("lm_head", final)
        observe("lm_head.output", logits)
        return GoldenOutput(logits, blocks.greedy(logits), tuple(updated_cache))
