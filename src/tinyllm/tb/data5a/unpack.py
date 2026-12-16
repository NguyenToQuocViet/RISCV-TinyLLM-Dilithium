"""Independent §3.1 reader. Index bytes from original coordinates and TLLM."""
import math
import mmap
import struct

import numpy as np

from .source import SHARED, check_equal, require


def descriptor(image, base):
    require(base >= 0 and base % 64 == 0 and base+4096 <= len(image), "descriptor range/alignment")
    raw = image[base:base+4096]
    magic, version, size, count, *geometry = struct.unpack_from("<4s10I", raw)
    require(magic == b"TLLM", "descriptor magic")
    require(version == 1, "descriptor version")
    require(size == 4096, "descriptor length")
    require(count == 244, "descriptor count")
    require(geometry == [30, 576, 1536, 9, 3, 64, 49152], "descriptor model parameter")
    require(not any(raw[44:64]+raw[3968:]), "descriptor reserved words")
    sizes = (331776, 110592, 110592, 331776, 884736, 884736, 884736, 45056,
             28311552, 196608, 31457280, 12288)
    items = {}
    previous = 0
    for i, (tag, address, length) in enumerate(struct.iter_unpack("<IQI", raw[64:3968])):
        kind, layer = tag & 255, tag >> 8 & 255
        require(tag >> 16 == 0 and kind < 12, f"descriptor tag {i}")
        require(layer < 30 if kind < 8 else layer == 255, f"descriptor layer {i}")
        require(length == sizes[kind], f"descriptor item length {i}")
        require(address % 4096 == 0, f"descriptor item alignment {i}")
        end = address+length
        require(end <= 2**64 and end <= len(image), f"descriptor item range {i}")
        require(end <= base or address >= base+4096, f"descriptor table overlap {i}")
        key = (layer, kind)
        require(key not in items, f"descriptor duplicate {i}")
        require(address >= previous, f"descriptor order/overlap {i}")
        index = layer*8+kind if kind < 8 else kind+232
        items[key] = dict(address=address, size=length, u=index)
        previous = end
    return items


def verify_image(path, regions, config, weights, coefficients, patch=None):
    with path.open("rb") as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_COPY) as image:
        if patch:
            address, value = patch
            image[address:address+len(value)] = value
        return verify_bytes(image, regions, config, weights, coefficients)


def verify_bytes(image, regions, config, weights, coefficients):
    spec = descriptor(image, regions["descriptor_address"])
    require(len(image) == regions["image_size"], "image size")
    mapped = {(r["layer"], r["type"]): {k: r[k] for k in ("address", "size", "u")}
              for r in regions["regions"] if "type" in r}
    require(spec == mapped, "descriptor disagrees with region map")
    end = 0
    totals = dict(W8=0, W8_QK=0, W8_tied_each=0, coeff_pairs=0, QK_coeff_pairs=0,
                  padding_bytes=0, exp=0, exp_zero=0, exp_cutoff=0, rope=0, rope_added_c=0,
                  rope_added_s=0, r192_nodes=0, r192_codes=0, silu=0, epsilon=0,
                  descriptor_words=1024, descriptor_entries=244, descriptor_u=len(spec),
                  logit_guard_bytes=128)

    def pad(data, label):
        require(not np.any(np.frombuffer(data, "u1")), f"{label}: nonzero padding")
        totals["padding_bytes"] += len(data)

    for region in regions["regions"]:
        start = region["address"]
        require(start == region["offset"] and end <= start and start+region["size"] <= len(image),
                "region overlap/range")
        require(region["writable"] == (region["name"] == "logits"), "region write permission")
        pad(image[end:start], "image gap")
        end = start+region["size"]
    require(end == len(image) and regions["logits_address"] % 64 == 0, "image end / logits alignment")
    logits = regions["logits_address"]
    require(image[logits-64:logits] == b"\xa5"*64 and image[logits+49152:end] == b"\x5a"*64,
            "logits guard")
    pad(image[logits:logits+49152], "initial logits")

    def item(layer, kind):
        record = spec[layer, kind]
        a = record["address"]
        return image[a:a+record["size"]]

    def check_weight(data, name, qk=False):
        original = weights[name]
        rows, inputs = original.shape
        # Original channel d occupies 2*d mod 64 plus the half selector.
        raw = np.frombuffer(data, dtype="i1")
        for start in range(0, rows, 1024):
            row = np.arange(start, min(rows, start+1024))
            tile, dim = row // 64, row % 64
            byte = (2*dim % 64 + dim//32) if qk else dim
            indices = tile[:, None]*inputs*64 + 64*np.arange(inputs) + byte[:, None]
            check_equal(raw[indices], original[row], f"{name} rows from {start}")
        totals["W8"] += original.size
        if qk:
            totals["W8_QK"] += original.size

    def coeff(data, offset, name, count, qk=False):
        words = np.frombuffer(data, "<u4", count=count, offset=4*offset).astype(np.int64)
        if qk:
            dimension = np.arange(count) % 64
            words = words[np.arange(count)//64*64 + 2*dimension % 64 + dimension//32]
            totals["QK_coeff_pairs"] += count
        m = (words & 0x1FFFFFF) ^ 0x1000000
        s = (words >> 25) ^ 64
        check_equal(m-0x1000000, coefficients[name+".M"].reshape(-1), name+".M")
        check_equal(s-64, coefficients[name+".shift"].reshape(-1), name+".shift")
        totals["coeff_pairs"] += count

    for layer in range(30):
        prefix = f"model.layers.{layer}."
        for kind, name in enumerate(("self_attn.q_proj", "self_attn.k_proj", "self_attn.v_proj",
                                     "self_attn.o_proj", "mlp.gate_proj", "mlp.up_proj", "mlp.down_proj")):
            check_weight(item(layer, kind), prefix+name+".weight", kind in (0, 1))
        data = item(layer, 7)
        fields = [
            (0, 576, "self_attn.q_proj.output"), (576, 192, "self_attn.k_proj.output"),
            (768, 192, "self_attn.v_proj.to_v_cache"), (960, 576, "self_attn.o_proj.output"),
            (1536, 1536, "mlp.gate_proj.output"), (3072, 1536, "mlp.up_proj.output"),
            (4608, 576, "mlp.down_proj.output"), (5184, 576, "self_attn.pv_to_context"),
            (5760, 9, "self_attn.qk_to_score"), (5769, 9, "self_attn.q_rope_to_qk"),
            (5778, 3, "self_attn.k_rope_to_cache"),
            (6144, 576, "input_layernorm.gamma_output"), (6720, 576, "post_attention_layernorm.gamma_output"),
            (7296, 1, "input_layernorm.to_t"), (7297, 1, "post_attention_layernorm.to_t"),
            (7298, 1, "residual_after_attention.left_to_guard"), (7299, 1, "residual_after_attention.right_to_guard"),
            (7300, 1, "residual_after_ffn.left_to_guard"), (7301, 1, "residual_after_ffn.right_to_guard"),
            (7360, 1536, "mlp.product"),
        ]
        used = [(5824, 6112), (9216, 11264)]
        for offset, count, name in fields:
            coeff(data, offset, prefix+name, count, offset < 768)
            used.append((offset, offset+count))
        stop = 0
        for left, right in sorted(used):
            pad(data[4*stop:4*left], f"layer {layer} at word {stop}")
            stop = right
        exp = np.frombuffer(data, "u1", count=1152, offset=5824*4).reshape(9, 128)
        check_equal(exp[:, 0], np.full(9, 255), prefix+"exp[0]")
        scales = config["formats"][prefix+"self_attn.score"]["scale"]
        table = [[round(255*math.exp(-s*d)) for d in range(129)] for s in scales]
        check_equal(np.asarray(table)[:, 128], np.zeros(9), prefix+"exp cutoff")
        check_equal(exp, np.asarray(table)[:, :128], prefix+"exp FP64")
        check_equal(exp, coefficients[prefix+"self_attn.softmax_exp"], prefix+"exp artifact")
        check_equal(np.frombuffer(data, "<i2", offset=9216*4), coefficients[prefix+"mlp.silu_lut"],
                    prefix+"SiLU")
        totals["exp"] += exp.size
        totals["exp_zero"] += 9
        totals["exp_cutoff"] += 9
        totals["silu"] += 4096

    check_weight(item(255, 8), SHARED)
    coeff(item(255, 9), 0, "lm_head.output", 49152)
    embedding = np.frombuffer(item(255, 10), "u1").reshape(49152, 640)
    check_equal(embedding[:, :576].view("i1"), weights[SHARED], "embedding W")
    coeff(embedding[:, 576:580].tobytes(), 0, "embedding.to_residual", 49152)
    pad(embedding[:, 580:].tobytes(), "embedding")
    totals["W8_tied_each"] = 49152*576
    totals["W8"] += totals["W8_tied_each"]

    data = item(255, 11)
    omega = struct.unpack_from("<32I", data)
    tau = struct.unpack_from("<257I", data, 256)
    check_equal(omega, [round(2**28 * math.pow(100000, -j/32) / math.tau) for j in range(32)], "omega")
    check_equal(tau, [round(131068 * math.sin(i*math.pi/512)) for i in range(257)], "tau")
    for bit, name in enumerate(("cos", "sin")):
        original = coefficients[f"rope.{name}"]
        actual = np.empty((512, 32), dtype=np.int64)
        corrections = 0
        for p, j in np.ndindex(actual.shape):
            quadrant, fraction = divmod((p*omega[j]+(1-bit)*2**26) & 0xfffffff, 2**26)
            if quadrant & 1:
                fraction = 2**26-fraction
            i, f = divmod(fraction, 2**18)
            a, b = tau[i], tau[min(256, i+1)]
            g = ((a*(2**18-f)+b*f) * (-1 if quadrant >= 2 else 1)) // 2**20
            n = 32*p+j
            parity = (data[1536+n//4] >> (2*(n%4)+bit)) & 1
            adjustment = parity ^ (g & 1)
            actual[p, j] = g + adjustment
            corrections += adjustment
        check_equal(actual, original, f"RoPE {name}")
        totals["rope"] += actual.size
        totals[f"rope_added_{name[0]}"] = corrections
    nodes = np.frombuffer(data, "<u4", count=193, offset=5632).astype(np.int64)
    check_equal(nodes, coefficients["rms.r192_nodes"], "R192 nodes")
    f = np.arange(1024)
    expected_nodes = np.array([min(16383, round(16384/math.sqrt(1+i/64))) for i in range(193)])
    # Compare integer quotient/remainder with FP64 interpolation of source nodes.
    numerator = nodes[:-1, None]*1024 - np.diff(-nodes)[:, None]*f
    q, r = divmod(numerator, 1024)
    check_equal(q+((r > 512) | ((r == 512) & (q % 2 == 1))),
                np.rint(expected_nodes[:-1, None] + np.diff(expected_nodes)[:, None]*f/1024),
                "R192 interpolated codes")
    totals["r192_nodes"], totals["r192_codes"] = nodes.size, numerator.size
    coeff(data, 1664, "model.norm.gamma_output", 576)
    coeff(data, 2240, "model.norm.to_t", 1)
    check_equal(struct.unpack_from("<I", data, 8964)[0], coefficients["model.norm.epsilon"], "epsilon")
    totals["epsilon"] = 1
    for start, end in ((32, 64), (321, 384), (1601, 1664), (2242, 3072)):
        pad(data[start*4:end*4], f"global at {start}")
    return totals
