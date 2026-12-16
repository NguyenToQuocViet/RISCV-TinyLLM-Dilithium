"""Export original-coordinate integer vectors from the v2.0 golden."""
import json
import re

import numpy as np
import torch

from ptq.contract.fast_runtime import exact_matmul
from ptq.contract.integer import multiply_shift, round_divide, round_shift
from ptq.reference.fp32 import configure_runtime
from tb.golden import blocks
from tb.golden.model import GoldenModel

from .source import EXPECTED, REVISION, SELECTION, check_equal, require, write_json

# Suffix, point, logical bits, scale axis, scale count, tensor axes (without batch).
LAYER_FORMATS = (
    ("input_layernorm.output", "norm_y", 12, -1, 576, ("token", "channel")),
    ("self_attn.q_proj.output", "sat", 8, -1, 576, ("token", "channel")),
    ("self_attn.k_proj.output", "sat", 8, -1, 192, ("token", "channel")),
    ("self_attn.query_post_rope", "result", 8, 1, 9, ("head", "token", "dim")),
    ("self_attn.score", "sat", 8, 1, 9, ("head", "token", "key")),
    ("self_attn.context", "sat", 12, -1, 576, ("token", "channel")),
    ("self_attn.o_proj.output", "sat", 16, None, 1, ("token", "channel")),
    ("residual_after_attention", "result", 16, None, 1, ("token", "channel")),
    ("post_attention_layernorm.output", "norm_y", 12, -1, 576, ("token", "channel")),
    ("mlp.gate_proj.output", "sat", 12, None, 1, ("token", "channel")),
    ("mlp.up_proj.output", "sat", 12, None, 1, ("token", "channel")),
    ("mlp.silu_output", "result", 12, None, 1, ("token", "channel")),
    ("mlp.gate_product", "result", 12, -1, 1536, ("token", "channel")),
    ("mlp.down_proj.output", "sat", 16, None, 1, ("token", "channel")),
    ("residual_after_ffn", "result", 16, None, 1, ("token", "channel")),
)
GLOBAL_FORMATS = (
    ("model.embed_tokens.output", "emb_x", 8, None, 1, ("token", "channel")),
    ("model.norm.output", "norm_y", 12, None, 1, ("token", "channel")),
    ("lm_head.output", "sat", 8, None, 1, ("token", "channel")),
)


def formats(config):
    expected = {row[0]: (None, *row[1:]) for row in GLOBAL_FORMATS}
    for layer in range(30):
        expected.update({f"model.layers.{layer}.{row[0]}": (layer, *row[1:]) for row in LAYER_FORMATS})
    require(expected.keys() == config["formats"].keys(), "453 exact format names")
    for name, (_, _, bits, axis, count, _) in expected.items():
        fmt = config["formats"][name]
        scale = np.asarray(fmt["scale"])
        require(fmt["bits"] == bits and fmt["signed"] is True and fmt["axis"] == axis
                and fmt["zero_point"] == 0 and fmt["container_bits"] == (8 if bits == 8 else 16)
                and fmt["code_range"] == [-2**(bits-1), 2**(bits-1)-1]
                and scale.shape == (() if axis is None else (count,))
                and np.all(np.isfinite(scale) & (scale > 0)), f"{name}: format")
    return expected


class Export:
    def __init__(self, directory):
        self.directory = directory
        self.tensors = {}
        self.runs = {}
        self.blocks = {}
        self.sequences = {}
        self.data = (directory/"tensors.bin").open("wb")

    def tensor(self, run, point, name, value, axes, bits, *, layer=None, signed=True, token_origin=None):
        array = value.detach().cpu().numpy()
        require(array.ndim == len(axes), f"{name}: axes/shape")
        low = -2**(bits-1) if signed else 0
        high = 2**(bits-int(signed))-1
        require(array.dtype.kind in "iu" and np.all((array >= low) & (array <= high)), f"{name}: code range")
        width = next(n for n in (1, 2, 4, 8) if n*8 >= bits)
        dtype = f"<{'i' if signed else 'u'}{width}"
        payload = array.astype(dtype, copy=False).tobytes()
        key = f"{run}/{point}/{name}"
        require(key not in self.tensors, f"{key}: duplicate")
        offset = self.data.tell()
        self.data.write(payload)
        self.tensors[key] = dict(run=run, point=point, name=name, layer=layer, axes=axes,
                                 bits=bits, signed=signed, dtype=dtype, shape=array.shape,
                                 path="tensors.bin", offset=offset, size=len(payload),
                                 code_range=(low, high), token_origin=token_origin)
        return key

    def close(self, sample):
        self.data.close()
        write_json(self.directory/"manifest.json", dict(
            schema_version=1, source_revision=REVISION, source_sha256=EXPECTED,
            byte_order="little", order="C", tensors=self.tensors, runs=self.runs,
            blocks=self.blocks, sequences=self.sequences, samples=[sample]))


def export_vectors(directory, config, weights, coefficients):
    configure_runtime()
    torch.set_num_threads(4)
    geometry = formats(config)
    weights = {k: torch.from_numpy(v.copy()) for k, v in weights.items()}
    coefficients = {k: torch.from_numpy(v.copy()) for k, v in coefficients.items()}
    golden = GoldenModel(config, weights, coefficients)
    selection = json.loads(SELECTION.read_text())
    require(selection[0]["id"] == "wikitext2:validation:480", "selection record 0")
    tokens = selection[0]["input_ids"]
    directory.mkdir()
    export = Export(directory)
    cache_axes = ("head", "position", "dim")
    sample = None

    def execute(run, ids, prior, source):
        nonlocal sample
        previous = 0 if prior is None else prior[0][0].shape[-2]
        positions = torch.arange(previous, previous+len(ids))
        traces = {}

        def observe(name, codes):
            require(name in geometry and name not in traces, f"{run}: unexpected {name}")
            traces[name] = codes[0]

        output = golden.forward(ids, positions, prior, observe=observe)
        require(traces.keys() == geometry.keys(), f"{run}: missing formats")
        records = {}
        for name, (layer, point, bits, axis, count, axes) in geometry.items():
            tensor = traces[name]
            # Check the model boundary shape prior to applying RTL's token selection.
            dims = {"head": 9, "token": len(ids), "dim": 64, "key": previous+len(ids)}
            if "channel" in axes:
                dims["channel"] = (49152 if name == "lm_head.output" else
                                   192 if name.endswith(".k_proj.output") else
                                   1536 if re.search(r"(gate_proj.output|up_proj.output|silu_output|gate_product)$", name) else 576)
            require(tensor.shape == tuple(dims[a] for a in axes), f"{run}: {name} shape")
            origin = 0
            if (name in ("lm_head.output", "model.norm.output") or
                    layer == 29 and not name.endswith(("input_layernorm.output", "k_proj.output"))):
                origin = len(ids)-1
                tensor = tensor.narrow(axes.index("token"), origin, 1)
            records[name] = export.tensor(run, point, name, tensor, axes, bits, layer=layer, token_origin=origin)
        kv = {"before": {}, "after": {}, "new": {}}
        for layer, pair in enumerate(output.cache):
            for i, name in enumerate(("K", "V")):
                new = pair[i][0]
                old = new[:, :0] if prior is None else prior[layer][i][0]
                check_equal(new[:, :previous].numpy(), old.numpy(), f"{run} KV prefix {layer}/{name}")
                for phase, codes in (("before", old), ("after", new), ("new", new[:, previous:])):
                    key = f"{layer}/{name}"
                    axes = ("head", "token", "dim") if phase == "new" else cache_axes
                    point = ("result" if name == "K" else "sat") if phase == "new" else "kv_"+phase
                    kv[phase][key] = export.tensor(run, point, f"kv/{key}", codes, axes, 8, layer=layer,
                                                  token_origin=0 if phase == "new" else None)
        logits = output.logit_codes[0, -1]
        token = output.token_ids[0, -1]
        token_ref = export.tensor(run, "token", "next_id", token, (), 16, signed=False)
        best_ref = export.tensor(run, "argmax", "best_logit", logits.max(), (), 8)
        export.runs[run] = dict(input_ids=ids, positions=positions.tolist(), L_prev=previous, T=len(ids),
                                source=source, formats=records, kv=kv, logits=records["lm_head.output"],
                                next_id=token_ref, best_logit=best_ref, next_id_value=int(token),
                                causal_key_domain="key <= L_prev + token")
        if sample is None:
            name = "model.embed_tokens.output"
            sample = dict(run=run, point="emb_x", name=name, layer=None, coordinate=[0, 0],
                          bits=8, signed=True, value=int(traces[name][0, 0]), tensor=records[name])
        return output, traces

    def seed_metadata(index, stop):
        return dict(file=SELECTION.name, record_index=index, id=selection[index]["id"], start=0, stop=stop)

    run = "smoke-prefill"
    output, traces = execute(run, tokens[:3], None, seed_metadata(0, 3))
    decode, decode_traces = execute("smoke-decode", tokens[3:4], output.cache,
                                    {**seed_metadata(0, 4), "start": 3})
    export.sequences["smoke"] = dict(runs=[run, "smoke-decode"], kind="fixed_ids")

    for selected_run, capture, previous_run in ((run, traces, None), ("smoke-decode", decode_traces, run)):
        boundaries = export.runs[selected_run]["formats"]
        for layer in range(30):
            prefix = f"model.layers.{layer}."
            input_name = "model.embed_tokens.output" if layer == 0 else f"model.layers.{layer-1}.residual_after_ffn"
            residual = capture[input_name]
            after_attention = capture[prefix+"residual_after_attention"]
            sums = {}
            for point, value in (("input", residual), ("after_attention", after_attention)):
                sums[point] = export.tensor(selected_run, "sum_q", f"layer/{layer}/{point}",
                                            (value.long()**2).sum(-1), ("token",), 40, layer=layer, signed=False)
            export.runs[selected_run].setdefault("layers", {})[str(layer)] = dict(
                input_residual=boundaries[input_name], sum_q=sums,
                boundaries={k: v for k, v in boundaries.items() if k.startswith(prefix)},
                kv_before={k: export.runs[selected_run]["kv"]["before"][f"{layer}/{k}"] for k in ("K", "V")},
                kv_after={k: export.runs[selected_run]["kv"]["after"][f"{layer}/{k}"] for k in ("K", "V")},
                previous_run=previous_run)

    block_vectors(export, golden, traces, output, tokens[:3])

    prompt = [504, 1977, 436, 690, 30, 198, 15964, 36588]
    for label, ids, limit, index in (("gen-eos", prompt, 4, None),
                                      ("gen-limit", tokens[:100], 4, 0),
                                      ("gen-alt", selection[1]["input_ids"][:9], 4, 1),
                                      ("gen-ctx", tokens[:511], 4, 0)):
        runs, generated, cache = [], [], None
        source = {"directed": "GEN-EOS"} if index is None else seed_metadata(index, len(ids))
        for step in range(limit):
            name = f"{label}-{step}"
            result, _ = execute(name, ids, cache, source)
            cache = result.cache
            selected = int(result.token_ids[0, -1])
            runs.append(name)
            generated.append(selected)
            if selected == 0 or cache[0][0].shape[-2] == 512:
                break
            ids, source = [selected], {"previous_greedy": name}
        stop = "generation_limit"
        if generated[-1] == 0:
            stop = "eos"
        elif cache[0][0].shape[-2] == 512:
            stop = "context_limit"
        export.sequences[label] = dict(runs=runs, kind="greedy", token_ids=generated,
                                       final_cache_len=cache[0][0].shape[-2],
                                       stop=stop)
    export.close(sample)
    return dict(tensors=len(export.tensors), runs=len(export.runs), blocks=len(export.blocks),
                sequences={k: v.get("token_ids") for k, v in export.sequences.items()})


def block_vectors(export, golden, traces, output, token_ids):
    coeff = golden.coefficients
    prefix = "model.layers.0."
    att = prefix+"self_attn."

    def block(name, inputs, expected, source=None):
        def store(point, tensors):
            return {key: export.tensor("block-"+name, point, key, value, axes, bits, signed=signed)
                    for key, (value, axes, bits, signed) in tensors.items()}
        export.blocks[name] = dict(inputs=store("input", inputs), expected=store("expected", expected),
                                   source=source)

    def vec(value, bits=8, signed=True):
        return (torch.as_tensor(value), ("index",), bits, signed)

    q = torch.tensor([-129, -128, -7, -5, -3, -1, 1, 3, 5, 7, 127, 128])
    for shift in (-2, 0, 1, 7, 12):
        y = multiply_shift(q, torch.ones_like(q), torch.full_like(q, shift))
        block(f"NUM-shift-{shift}", {"q": vec(q, 12), "shift": vec([shift], 7)},
              {"rounded": vec(y, 12), "sat8": vec(y.clamp(-128, 127))})
    softmax = torch.tensor([[[[127, 0, -1, -128]]]])
    allowed = torch.ones((1, 4), dtype=torch.bool)
    table = torch.round(255*torch.exp(-torch.arange(128, dtype=torch.float64)*np.log(510)/127.5)).to(torch.uint8)
    e, s = blocks.softmax(softmax, allowed, table[None])
    block("ATT-cutoff", {"score": vec(softmax.flatten()), "exp_table": vec(table, 8, False)},
          {"E": vec(e.flatten(), 8, False), "S": vec(s.flatten(), 17, False)})

    q_input = traces[att+"q_proj.output"].unflatten(-1, (9, 64)).transpose(0, 1)
    rotated = blocks.rope(q_input, torch.arange(3), coeff["rope.cos"], coeff["rope.sin"])
    block("ROPE", {"q": (q_input, ("head", "token", "dim"), 8, True),
                   "positions": vec(torch.arange(3), 9, False)},
          {"rotated": (rotated, ("head", "token", "dim"), 10, True),
           "requant": (traces[att+"query_post_rope"], ("head", "token", "dim"), 8, True)},
          "layer 0 q_rope_to_qk and ROM")
    scores = traces[att+"score"]
    e, s = blocks.softmax(scores[None], torch.ones((3, 3), dtype=torch.bool).tril(), coeff[att+"softmax_exp"])
    context = blocks.pv(e, s, output.cache[0][1], golden.kv_head_map, coeff, att[:-1])
    block("ATT-PV", {"score": (scores, ("head", "token", "key"), 8, True),
                     "V": (output.cache[0][1][0], ("head", "key", "dim"), 8, True)},
          {"E": (e[0], ("head", "token", "key"), 8, False),
           "S": (s[0, ..., 0], ("head", "token"), 17, False),
           "context": (context[0], ("head", "token", "dim"), 12, True)}, "layer 0")
    gate, up = (traces[prefix+f"mlp.{p}_proj.output"][0] for p in ("gate", "up"))
    block("FFN", {"gate": vec(gate, 12), "up": vec(up, 12)},
          {name: vec(codes, 12) for name, codes in blocks.ffn_product(0, gate, up, coeff).items()}, "layer 0")
    residual = traces["model.embed_tokens.output"][0]
    block("NORM", {"residual": vec(residual), "sum_q": vec([(residual.long()**2).sum()], 40, False)},
          {name: vec(codes, 12) for name, codes in blocks.rmsnorm(prefix+"input_layernorm", residual, coeff).items()},
          "layer 0")
    ids = torch.tensor(token_ids, dtype=torch.long)
    tied = golden.weights[blocks.TIED_WEIGHT]
    block("EMB", {"ids": vec(ids, 16, False), "W_rows": (tied[ids], ("token", "channel"), 8, True)},
          {"residual": (blocks.embedding(ids[None], tied, coeff)[0], ("token", "channel"), 8, True)},
          "embedding.to_residual by ID")
    name = att+"q_proj"
    weight = golden.weights[name+".weight"][:64]
    a12 = traces[prefix+"input_layernorm.output"][0]
    accumulator = exact_matmul(a12[None], weight.T).long()[0]
    multiplier = coeff[name+".output.M"][:64]
    shift = coeff[name+".output.shift"][:64]
    rounded = multiply_shift(accumulator, multiplier, shift)
    actual = blocks.linear(a12, weight, multiplier, shift, (-128, 127))
    check_equal(actual.numpy(), traces[name+".output"][0, :64].numpy(), "block q")
    block("MAC-POST", {"A": vec(a12, 12), "W": (weight, ("output", "input"), 8, True),
                       "M": vec(multiplier, 16, False), "s": vec(shift, 7)},
          {"accumulator": vec(accumulator, 30), "rounded": vec(rounded, 29), "sat": vec(actual)},
          "layer 0 Q, tile 0 in original row order")
    query = traces[att+"query_post_rope"][None]
    keys = output.cache[0][0]
    block("ATT-QK", {"Q": (query[0], ("head", "token", "dim"), 8, True),
                     "K": (keys[0], ("head", "key", "dim"), 8, True)},
          {"score": (blocks.qk(query, keys, golden.kv_head_map, coeff, att[:-1])[0],
                     ("head", "token", "key"), 8, True)}, "layer 0 GQA")
    denominator = torch.arange(255, 130561, dtype=torch.long)
    power = torch.tensor([int(value).bit_length()+4 for value in denominator], dtype=torch.long)
    reciprocal = round_divide(4095 << power, denominator)
    block("DIV", {"S": vec(denominator, 17, False)},
          {"k": vec(power, 5, False), "R": vec(reciprocal, 17, False)}, "all legal row sums")

    name = prefix+"residual_after_attention"
    right = traces[att+"o_proj.output"][0]
    left_guard = blocks.requant(residual, coeff, name+".left_to_guard")
    right_guard = blocks.requant(right, coeff, name+".right_to_guard")
    block("RES", {"left": vec(residual), "right": vec(right, 16)},
          {"left_guard": vec(left_guard, 31), "right_guard": vec(right_guard, 26),
           "rounded": vec(round_shift(left_guard+right_guard, 8), 24),
           "result": vec(blocks.residual(name, residual, right, coeff), 16)}, "layer 0 O")
    tie = torch.tensor([-128, 42, 41, 42, -3])
    block("HEAD-tie", {"logits": vec(tie)}, {"id": vec(blocks.greedy(tie[None]), 16, False)})
