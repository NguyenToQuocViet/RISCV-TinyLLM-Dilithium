"""Locked inputs for the 5A.2 data campaign."""
import hashlib
import json
from pathlib import Path

import numpy as np
from safetensors.numpy import load_file

QUANTIZE = Path(__file__).resolve().parents[2] / "quantize"
ARTIFACT = QUANTIZE / "results/numerical/shared_smooth/artifact_fold"
SELECTION = QUANTIZE / "data/wikitext_selection.json"
REVISION = "3c119d6"
EXPECTED = {
    "config.json": "cf5770c3aa005b471fb5c86570bc3dff3cc5a55a14311ae471df13b2da518ade",
    "coefficients.safetensors": "3566e0face59ab5e9ca93deaa8b3f9e7d890b90818ae90c76a917d965a6ab9ed",
    "weights.safetensors": "c7cb6163c8c9b83a2d7b944566e6c363effa3d49bc25fa562ce0c83b58534d10",
    "wikitext_selection.json": "12c706626b23b68e701d84d2be25892ff0936e666eda68dac8e2729cdb4d541c",
}
SHARED = "shared_embedding_lm_head.weight"


def sha(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_equal(actual, expected, label):
    actual, expected = np.asarray(actual), np.asarray(expected)
    require(actual.shape == expected.shape, f"{label}: {actual.shape} != {expected.shape}")
    equal = actual == expected
    if not np.all(equal):
        index = np.unravel_index(np.argmin(equal), equal.shape)
        raise ValueError(f"{label}{index}: actual {actual[index]}, expected {expected[index]}")


def load_source(artifact=ARTIFACT):
    paths = [artifact / name for name in EXPECTED if name != SELECTION.name] + [SELECTION]
    for path in paths:
        actual = sha(path)
        require(actual == EXPECTED[path.name], f"{path}: SHA-256 {actual}, expected {EXPECTED[path.name]}")
    config = json.loads(paths[0].read_text())
    weights = load_file(paths[2])
    coefficients = load_file(paths[1])
    require(config["contract_version"] == "2.0" and config["name"] ==
            "w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut_g8", "numerical version")
    require(config["nonlinear"] == {
        "rms": {"algorithm": "r192", "segments": 192, "t_fractional_bits": 40},
        "rope": {"coefficient_bits": 16},
        "softmax": {"algorithm": "direct_e8", "exp_bits": 8, "table_entries": 128,
                    "probability_bits": 12, "ratio_shift_offset": 5},
        "silu": {"algorithm": "silu_lut", "entries": 4096},
        "residual": {"guard_bits": 8},
    }, "nonlinear configuration")
    for name, arrays in {
        "rms.r192_nodes": [coefficients["rms.r192_nodes"]],
        "silu_lut": [coefficients[f"model.layers.{layer}.mlp.silu_lut"] for layer in range(30)],
    }.items():
        digest = hashlib.sha256()
        for array in arrays:
            digest.update(array.astype("<i2").tobytes())
        require(digest.hexdigest() == config["table_sha256"][name], f"{name}: table_sha256")
    return config, weights, coefficients
