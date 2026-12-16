"""Generate and check the 5A.2 model image, vectors, and failure variants."""
import argparse
import json
import shutil
import struct
import sys
from pathlib import Path

import numpy as np

from .check_samples import selftest
from .pack import coeff_word, make_entries, softmax_table, write_image
from .source import ARTIFACT, EXPECTED, REVISION, load_source, require, sha, write_json
from .unpack import verify_image


def mutate(image, regions, source):
    table = regions["descriptor_address"]
    items = {r.get("u"): r["address"] for r in regions["regions"]}
    layer0 = items[7]
    global_base = items[243]
    variants = {}
    results = {}

    def add(name, address, new, category, diagnostic):
        with image.open("rb") as f:
            f.seek(address)
            old = f.read(len(new))
        require(old != new and len(old) == len(new), f"{name}: ineffective image mutation")
        variants[name] = dict(first_handler=category, address=address, old_hex=old.hex(),
                              new_hex=new.hex(), expected=diagnostic,
                              changed_bits=sum((a ^ b).bit_count() for a, b in zip(old, new)))

        try:
            verify_image(image, regions, *source, patch=(address, new))
        except ValueError as error:
            require(diagnostic in str(error), f"{name}: {error}, expected {diagnostic}")
            results[name] = dict(status="PASS", hits=1, rejection=str(error))
        else:
            raise ValueError(f"{name}: mutation accepted")

    def word(name, address, value, category, diagnostic):
        add(name, address, struct.pack("<I", value), category, diagnostic)

    for name, word_index, value, diagnostic in (
        ("magic", 0, 0, "magic"), ("version", 1, 2, "version"), ("length", 2, 64, "length"),
        ("count", 3, 243, "count"), ("reserved", 11, 1, "reserved"), ("last_word", 1023, 1, "reserved"),
        ("entry_tag", 16, 65536, "tag"), ("entry_type", 16, 12, "tag"),
        ("entry_layer", 16, 30 << 8, "layer"), ("entry_length", 19, 0, "item length"),
        ("entry_alignment", 17, items[0]+64, "alignment"),
        ("descriptor_overlap", 17, 0, "table overlap"),
        ("entry_overlap", 21, items[0]+4096, "order/overlap"),
        ("entry_bit63", 18, 2**31, "item range"),
    ):
        word("DESC-"+name, table+word_index*4, value, "DESC", diagnostic)
    for index, name in enumerate(("n_layer", "d_model", "d_ff", "n_head", "n_kv_head", "d_head", "vocab")):
        word("DESC-"+name, table+(4+index)*4, 1, "DESC", "model parameter")
    add("DESC-U64-overflow", table+68, struct.pack("<Q", 2**64-4096), "DESC", "item range")
    with image.open("rb") as f:
        f.seek(table+64)
        first_two = f.read(32)
    add("DESC-duplicate", table+80, first_two[:16], "DESC", "duplicate")
    add("DESC-order", table+64, first_two[16:]+first_two[:16], "DESC", "order/overlap")

    for name, address, diagnostic, mask in (
        ("W8", items[0], "q_proj.weight", 1),
        ("tied-embedding", items[242], "embedding W", 1),
        ("rope", global_base+1536, "RoPE cos", 1),
        ("R192", global_base+5632, "R192 nodes", 1),
        ("SiLU", layer0+9216*4, "SiLU", 1),
        ("exp-zero", layer0+5824*4, "exp[0]", 1),
        ("padding", layer0+5781*4, "nonzero padding", 1),
    ):
        with image.open("rb") as f:
            f.seek(address)
            new = bytes([f.read(1)[0] ^ mask])
        add("PACK-"+name, address, new, "PACK", diagnostic)
    def at(address):
        with image.open("rb") as f:
            f.seek(address)
            return int.from_bytes(f.read(4), "little")

    original_word = at(layer0)
    word("LOAD-q-scale", layer0, original_word ^ 1, "LOAD", "q_proj.output.M")

    for name, offset, value, diagnostic in (
        ("gamma-zero", 6144, at(layer0+6144*4) & 0xFE000000, "gamma_output.M"),
        ("post-shift-17", 0, (17 << 25)|(original_word & 0x1FFFFFF), "q_proj.output.shift"),
        ("post-shift-34", 0, (34 << 25)|(original_word & 0x1FFFFFF), "q_proj.output.shift"),
        ("ffn-shift-19", 7360, (19 << 25)|(at(layer0+7360*4) & 0x1FFFFFF), "mlp.product.shift"),
        ("ffn-shift-28", 7360, (28 << 25)|(at(layer0+7360*4) & 0x1FFFFFF), "mlp.product.shift"),
    ):
        word("BAD-"+name, layer0+offset*4, value, "BAD", diagnostic)
    variants["CMD-descriptor-unaligned"] = dict(first_handler="CMD", cmd_model_addr=table+1,
                                              expected="Reject before DMA")
    variants["ERR-read-response"] = dict(first_handler="ERR", expected="DDR R response error",
                                        schedule=dict(schema_version=1, blocks=[],
                                                      faults=[dict(channel="r", transaction=0, beat=0,
                                                                   kind="response", code=2)]))
    return variants, results


def check_rejections():
    results = {}
    invalid = {
        "post-M-low": (32767, 18, (18, 33), "scale"),
        "post-M-high-bit": (65536, 18, (18, 33), "scale"),
        "post-shift-low": (32768, 17, (18, 33), "scale"),
        "post-shift-high": (32768, 34, (18, 33), "scale"),
        "gamma-zero": (0, 15, (15, 32), "gamma"),
        "gamma-shift": (-2**23, 33, (15, 32), "gamma"),
        "norm-M-negative": (-2**23, 0, (-6, 19), "total"),
        "norm-shift": (2**23, -7, (-6, 19), "total"),
        "rope-shift": (32768, 14, (15, 16), "scale"),
        "ffn-shift": (32768, 19, (20, 27), "scale"),
        "embedding-shift": (32768, 19, (15, 18), "scale"),
        "left-shift": (32768, 0, (1, 15), "scale"),
        "right-shift": (32768, 5, (6, 18), "scale"),
    }

    def rejects(name, function, diagnostic):
        try:
            function()
        except ValueError as error:
            require(diagnostic in str(error), f"{name}: unexpected {error}")
            results[name] = dict(status="PASS", hits=1, rejection=str(error))
        else:
            raise ValueError(f"{name}: accepted invalid input")

    for name, (m, shift, limits, kind) in invalid.items():
        rejects(name, lambda: coeff_word(m, shift, limits, name, kind), name)
    scale = np.full(9, np.log(510)/127.5)
    table = np.rint(255*np.exp(-scale[:, None]*np.arange(129))).astype("u1")
    # k = bitlen(S)+4. Divide using integer quotient and remainder over the legal domain.
    denominator = np.arange(255, 130561, dtype=np.int64)
    k = np.array([int(s).bit_length()+4 for s in denominator])
    q, r = np.divmod(4095 << k, denominator)
    reciprocal = q + ((2*r > denominator) | ((2*r == denominator) & ((q & 1) == 1)))
    require((k.min(), k.max(), reciprocal.min(), reciprocal.max()) == (12, 21, 65521, 131040),
            "derived PV shifts and reciprocals")
    results["derived-PV"] = dict(status="PASS", hits=denominator.size, shift=[12, 21],
                                 reciprocal=[65521, 131040])
    require(np.all(table[:, 127] == 1) and np.all(table[:, 128] == 0), "directed exp boundary")
    softmax_table(scale, table[:, :128])
    results["directed-exp-127/128"] = dict(status="PASS", hits=9)
    rejects("exp-cutoff", lambda: softmax_table(np.full(9, np.log(510)/128.5), table[:, :128]), "cutoff")
    table[0, 0] = 254
    rejects("exp-zero", lambda: softmax_table(scale, table[:, :128]), "T[0]")
    return results


def pack_campaign(root, source):
    directory = root/"ddr"
    directory.mkdir(exist_ok=True)
    pending = directory/"model.pending"
    entries = make_entries(*source)
    evidence = dict(packer_version=1, descriptor_format_version=1, layouts={},
                    input_rejections=check_rejections())
    for layout in ("gapped", "reversed", "contiguous"):
        regions = write_image(pending, entries, layout)
        counts = verify_image(pending, regions, *source)
        evidence["layouts"][layout] = dict(status="PASS", hits=counts, first_mismatch=None,
                                           sha256=sha(pending), image_size=regions["image_size"],
                                           descriptor_address=regions["descriptor_address"],
                                           logits_address=regions["logits_address"])
        write_json(directory/f"regions-{layout}.json", regions)
        filename = "model.bin" if layout == "contiguous" else f"model-{layout}.bin"
        pending.replace(directory/filename)
    image = directory/"model.bin"
    write_json(directory/"regions.json", regions)
    variants, evidence["image_checks"] = mutate(image, regions, source)
    write_json(directory/"variants.json", dict(schema_version=1, source_sha256=sha(image), variants=variants))
    write_json(root/"pack.json", evidence)
    return evidence


def apply_variant(image, manifest, name, output):
    document = json.loads(manifest.read_text())
    require(sha(image) == document["source_sha256"], "variant base hash mismatch")
    entry = document["variants"][name]
    require("address" in entry, f"{name}: variant uses command or schedule fields")
    with image.open("rb") as source, output.open("xb") as target:
        shutil.copyfileobj(source, target)
        source.seek(entry["address"])
        old = bytes.fromhex(entry["old_hex"])
        require(source.read(len(old)) == old, f"{name}: old bytes mismatch")
        target.seek(entry["address"])
        target.write(bytes.fromhex(entry["new_hex"]))
    digest = sha(output)
    print(f"{digest}  {output}")
    return digest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("pack", "vectors", "verify", "mutate", "selftest", "hashes"))
    parser.add_argument("output", type=Path)
    parser.add_argument("--artifact", type=Path, default=ARTIFACT)
    parser.add_argument("--variant")
    parser.add_argument("--variant-output", type=Path)
    args = parser.parse_args()
    root = args.output
    root.mkdir(parents=True, exist_ok=True)
    if args.action == "selftest":
        write_json(root/"v-mau.json", selftest())
    elif args.action == "hashes":
        files = [p for p in root.rglob("*") if p.is_file() and p.name != "sha256.json"
                 and "out" not in p.relative_to(root).parts and p.suffix != ".log"
                 and p.relative_to(root).parts[0] in
                 ("ddr", "golden", "case.json", "pack.json", "v-mau.json")]
        write_json(root/"sha256.json", dict(source_revision=REVISION, inputs=EXPECTED,
                                          outputs={str(p.relative_to(root)): sha(p) for p in sorted(files)}))
    elif args.action == "mutate":
        require(args.variant and args.variant_output, "mutate requires --variant and --variant-output")
        apply_variant(root/"ddr/model.bin", root/"ddr/variants.json", args.variant, args.variant_output)
    else:
        source = load_source(args.artifact)
        if args.action == "pack":
            print(json.dumps(pack_campaign(root, source)["layouts"], indent=2))
        elif args.action == "verify":
            regions = json.loads((root/"ddr/regions.json").read_text())
            print(json.dumps(verify_image(root/"ddr/model.bin", regions, *source), indent=2))
        else:
            from .vectors import export_vectors
            print(json.dumps(export_vectors(root/"golden", *source), indent=2))
    if args.action in ("pack", "vectors"):
        write_json(root/"case.json", dict(schema_version=1, case_id="5A-smoke", seed=1234,
                                        golden_manifest="golden/manifest.json", ddr_image="ddr/model.bin",
                                        ddr_regions="ddr/regions.json", output_dir="out"))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError) as error:
        sys.exit(str(error))
