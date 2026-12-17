"""Write the §3.1 / §8.2.1 DDR representation of the verified v2.0 bundle."""
from dataclasses import dataclass
import math
import struct

import numpy as np

from .source import SHARED, check_equal, require

PAGE = 4096
PARAMETERS = (30, 576, 1536, 9, 3, 64, 49152)
PROJECTIONS = ("self_attn.q_proj", "self_attn.k_proj", "self_attn.v_proj", "self_attn.o_proj",
               "mlp.gate_proj", "mlp.up_proj", "mlp.down_proj")
SHAPES = ((576, 576), (192, 576), (192, 576), (576, 576),
          (1536, 576), (1536, 576), (576, 1536))
PERM = np.arange(64).reshape(2, 32).T.ravel()
EPSILON = 10995116


def coeff_word(multiplier, shift, interval, label, kind="scale"):
    m, s = np.asarray(multiplier), np.asarray(shift)
    require(m.shape == s.shape and m.dtype.kind in "iu" and s.dtype.kind in "iu", label)
    low, high = interval
    require(np.all((s >= low) & (s <= high)), f"{label}: shift outside [{low}, {high}]")
    if kind == "scale":
        valid = (m >= 32768) & (m <= 65535)
    else:
        magnitude = np.abs(m.astype(np.int64)) if kind == "gamma" else m
        valid = (magnitude >= 2**23) & (magnitude < 2**24)
    require(np.all(valid), f"{label}: multiplier outside {kind} class")
    return ((m.astype("<u4") & 0x1FFFFFF) | ((s.astype("<u4") & 127) << 25)).astype("<u4")


def softmax_table(scale, source):
    require(scale.shape == (9,) and np.all(np.isfinite(scale) & (scale > 0)), "score scale")
    table = np.rint(255 * np.exp(-scale[:, None] * np.arange(129)))
    require(np.all(table[:, 128] == 0), "softmax cutoff at 128")
    require(np.all(source[:, 0] == 255), "softmax T[0]")
    check_equal(source, table[:, :128], "softmax FP64")
    return source.astype("u1")


def rope_bytes(coeff):
    j = np.arange(32, dtype=np.float64)
    omega = np.rint(2**28 * 100000**(-j/32) / (2*np.pi)).astype("<u4")
    tau = np.rint(131068 * np.sin(np.arange(257)*np.pi/512)).astype("<u4")
    phase = np.arange(512)[:, None] * omega
    correction = np.zeros((512, 32), dtype=np.uint8)
    for bit, (name, offset) in enumerate((("cos", 2**26), ("sin", 0))):
        target = coeff[f"rope.{name}"].astype(np.int64)
        require(target.shape == (512, 32) and np.all(np.abs(target) <= 32767), f"RoPE {name}")
        angle = (phase + offset) % 2**28
        sign, mirror = np.where(angle >> 27, -1, 1), (angle >> 26) & 1
        index, fraction = (angle >> 18) & 255, angle & (2**18 - 1)
        a = tau[np.where(mirror, 256-index, index)].astype(np.int64)
        b = tau[np.where(mirror, 255-index, index+1)].astype(np.int64)
        base = sign * (a * 2**18 + fraction * (b-a)) // 2**20
        check_equal(target, base + ((base ^ target) & 1), f"RoPE {name} reconstruction")
        correction |= ((target & 1) << bit).astype(np.uint8)
    packed = np.bitwise_or.reduce(correction.ravel().reshape(-1, 4) << np.arange(0, 8, 2), axis=1)
    return omega.tobytes(), tau.tobytes(), packed.astype("u1").tobytes()


def put(buffer, word, data):
    data = data if isinstance(data, bytes) else data.tobytes()
    end = word * 4 + len(data)
    require(end <= len(buffer), "coefficient block overflow")
    buffer[word*4:end] = data


@dataclass
class Entry:
    kind: int
    layer: int
    name: str
    data: bytes


def make_entries(config, weights, coeff):
    model = config["model"]
    require(tuple(model[k] for k in ("layers", "hidden_size", "intermediate_size", "query_heads",
                                    "kv_heads", "head_dim", "vocab_size")) == PARAMETERS,
            "model geometry")
    require(config["nonlinear"]["rope"]["coefficient_bits"] == 16 and
            model["rope_theta"] == 100000 and model["max_positions"] == 512, "RoPE16 geometry")
    require(config["nonlinear"]["residual"]["guard_bits"] == 8, "residual g8")
    entries = []

    def words(key, interval, size, kind="scale", permute=False):
        result = coeff_word(coeff[key+".M"], coeff[key+".shift"], interval, key, kind)
        require(result.size == size, f"{key}: coefficient count")
        return result.reshape(-1, 64)[:, PERM].ravel() if permute else result.ravel()

    def tiled(name, shape, permute=False):
        w = weights[name]
        require(w.shape == shape and w.dtype == np.int8, f"{name}: W8 shape/dtype")
        rows = w.reshape(-1, 64, shape[1])
        if permute:
            rows = rows[:, PERM, :]
        return rows.transpose(0, 2, 1).tobytes()

    for key, value in coeff.items():
        if key.endswith(".smooth.M"):
            require(np.all(value == 32768) and np.all(coeff[key[:-1]+"shift"] == 15),
                    f"{key}: nonidentity smoothing")

    def norm(buffer, name, gamma_offset, total_offset):
        put(buffer, gamma_offset, words(name+".gamma_output", (15, 32), 576, "gamma"))
        put(buffer, total_offset, words(name+".to_t", (-6, 19), 1, "total"))
        check_equal(coeff[name+".epsilon"], EPSILON, name+".epsilon")
        m, s = int(coeff[name+".to_t.M"]), int(coeff[name+".to_t.shift"])
        product = 576 * 2**30 * m
        if s >= 0:
            divisor = 1 << s
            q, r = divmod(product, divisor)
            maximum = q + (2*r > divisor or (2*r == divisor and q & 1))
        else:
            maximum = product << -s
        maximum += EPSILON
        require(product < 2**64 and maximum < 2**70, f"{name}: norm intermediate overflow")
        for mu in (EPSILON, maximum):
            e = (mu.bit_length()-41)//2
            gamma_shift = coeff[name+".gamma_output.shift"].astype(np.int64) + 14 + e
            require(6 <= 24+2*e <= 52 and np.all((gamma_shift >= 20) & (gamma_shift <= 60)),
                    f"{name}: derived norm shift")

    def residual_word(target, source, branch, interval):
        formats = config["formats"]
        ratio = 256 * (formats[source]["scale"] / formats[target]["scale"])
        require(math.isfinite(ratio) and ratio > 0, f"{target}: residual scale")
        fraction, exponent = math.frexp(ratio)
        m, s = round(fraction * 65536), 16 - exponent
        if m == 65536:
            m, s = m // 2, s - 1
        key = target + branch
        check_equal(np.asarray(m), coeff[key+".M"].reshape(()), key+".M")
        check_equal(np.asarray(s), coeff[key+".shift"].reshape(()), key+".shift")
        return coeff_word(m, s, interval, key)

    for layer in range(30):
        prefix = f"model.layers.{layer}."
        block = bytearray(45056)
        for kind, (name, shape, offset) in enumerate(zip(
                PROJECTIONS, SHAPES, (0, 576, 768, 960, 1536, 3072, 4608))):
            key = prefix+name
            entries.append(Entry(kind, layer, key+".weight", tiled(key+".weight", shape, kind < 2)))
            suffix = ".to_v_cache" if kind == 2 else ".output"
            put(block, offset, words(key+suffix, (18, 33), shape[0], permute=kind < 2))
        attn = prefix+"self_attn."
        put(block, 5184, words(attn+"pv_to_context", (18, 33), 576))
        put(block, 5760, words(attn+"qk_to_score", (18, 33), 9))
        put(block, 5769, words(attn+"q_rope_to_qk", (15, 16), 9))
        put(block, 5778, words(attn+"k_rope_to_cache", (15, 16), 3))
        put(block, 5824, softmax_table(np.asarray(config["formats"][attn+"score"]["scale"]),
                                      coeff[attn+"softmax_exp"]))
        norm(block, prefix+"input_layernorm", 6144, 7296)
        norm(block, prefix+"post_attention_layernorm", 6720, 7297)
        after_attention = prefix+"residual_after_attention"
        after_ffn = prefix+"residual_after_ffn"
        previous = ("model.embed_tokens.output" if layer == 0 else
                    f"model.layers.{layer-1}.residual_after_ffn")
        for i, (target, left, right) in enumerate((
                (after_attention, previous, attn+"o_proj.output"),
                (after_ffn, after_attention, prefix+"mlp.down_proj.output"))):
            put(block, 7298+2*i, residual_word(target, left, ".left_to_guard", (1, 15)))
            put(block, 7299+2*i, residual_word(target, right, ".right_to_guard", (6, 18)))
        put(block, 7360, words(prefix+"mlp.product", (20, 27), 1536))
        silu = coeff[prefix+"mlp.silu_lut"]
        require(silu.shape == (4096,) and silu.dtype.kind == "i"
                and np.all((silu >= -2048) & (silu <= 2047)) and silu[2048] == 0,
                f"{prefix}SiLU S12")
        put(block, 9216, silu.astype("<i2"))
        entries.append(Entry(7, layer, prefix+"coefficients", bytes(block)))

    shared = weights[SHARED]
    head = tiled(SHARED, (49152, 576))
    embedding = np.zeros((49152, 640), dtype=np.uint8)
    embedding[:, :576] = shared.view("u1")
    embedding[:, 576:580] = words("embedding.to_residual", (15, 18), 49152).view("u1").reshape(-1, 4)
    check_equal(np.frombuffer(head, dtype="u1").reshape(-1, 576, 64).transpose(0, 2, 1)
                .reshape(-1, 576), embedding[:, :576], "tied W8")
    entries.extend((Entry(8, 255, "lm_head.weight", head),
                    Entry(9, 255, "lm_head.coefficients", words("lm_head.output", (18, 33), 49152).tobytes()),
                    Entry(10, 255, "embedding", embedding.tobytes())))
    block = bytearray(12288)
    for offset, data in zip((0, 64, 384), rope_bytes(coeff)):
        put(block, offset, data)
    nodes = coeff["rms.r192_nodes"]
    require(nodes.shape == (193,) and np.all((nodes >= 8192) & (nodes <= 16383)), "R192 nodes")
    put(block, 1408, nodes.astype("<u4"))
    norm(block, "model.norm", 1664, 2240)
    put(block, 2241, np.asarray([EPSILON], dtype="<u4"))
    entries.append(Entry(11, 255, "global.coefficients", bytes(block)))
    require(len(weights) == 211 and len(entries) == 244, "tensor or descriptor count")
    return entries


def write_image(path, entries, base):
    """Write a contiguous image for the default 31-bit byte-addressed port."""
    require(base >= 0 and base % PAGE == 0, "image base must be 4 KiB aligned")
    address = base + PAGE
    descriptor = bytearray(PAGE)
    struct.pack_into("<4s10I", descriptor, 0, b"TLLM", 1, PAGE, 244, *PARAMETERS)
    layout = []
    for index, entry in enumerate(entries):
        length = (len(entry.data) + PAGE - 1) // PAGE * PAGE
        require(length > 0 and address + length <= 2**31, f"{entry.name}: DDR range")
        struct.pack_into("<IQI", descriptor, 64+index*16,
                         entry.kind | entry.layer << 8, address, length)
        layout.append((entry, length))
        address += length
    with path.open("wb") as stream:
        stream.write(descriptor)
        for entry, length in layout:
            stream.write(entry.data)
            stream.write(bytes(length-len(entry.data)))
    return dict(format_version=1, contract_version="2.0", load_address=base,
                descriptor_address=base, image_size=address-base, word_bytes=64)
