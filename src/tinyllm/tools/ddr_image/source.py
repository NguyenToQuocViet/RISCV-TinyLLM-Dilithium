"""Load and validate v2.0 input tensors."""
import hashlib
import json
from pathlib import Path

import numpy as np
from safetensors.numpy import load_file

QUANTIZE = Path(__file__).resolve().parents[2] / "quantize"
ARTIFACT = QUANTIZE / "results/numerical/shared_smooth/artifact_fold"
SHARED = "shared_embedding_lm_head.weight"
FILES = ("config.json", "coefficients.safetensors", "weights.safetensors")
CANDIDATE = "w8a12kv8_smoothquant_shared_fold_d_e8_r192_silu_lut_g8"


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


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


def load_source(artifact):
    config = json.loads((artifact / FILES[0]).read_text())
    require((config["contract_version"], config["name"], config["artifact_format"]) ==
            ("2.0", CANDIDATE, "tinyllm_integer_contract_v1"), "numerical version or format")
    require(config["nonlinear"] == {
        "rms": {"algorithm": "r192", "segments": 192, "t_fractional_bits": 40},
        "rope": {"coefficient_bits": 16},
        "softmax": {"algorithm": "direct_e8", "exp_bits": 8, "table_entries": 128,
                    "probability_bits": 12, "ratio_shift_offset": 5},
        "silu": {"algorithm": "silu_lut", "entries": 4096},
        "residual": {"guard_bits": 8},
    }, "nonlinear configuration")
    return config, load_file(artifact / FILES[2]), load_file(artifact / FILES[1])
