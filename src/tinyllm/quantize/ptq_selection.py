"""Selection thresholds and input identity shared by the contract evaluators."""
import hashlib
import json
from pathlib import Path

PIQA_MINIMUM_V11 = 605  # numerical_contract_v1.1.md §6
ROOT = Path(__file__).resolve().parent


def selection_digest(artifact, sources=()):
    """Hash the actual prepared inputs, selection data and evaluator code, not just paths."""
    artifact = Path(artifact)
    config = json.loads(artifact.read_text(encoding="utf-8"))
    paths = [artifact, artifact.parent/config["weights"], artifact.parent/config["coefficients"]]
    paths.extend(ROOT/"data"/name for name in ("wikitext_selection.json", "piqa_selection.json", "cache_cases.json"))
    paths.extend(ROOT/name for name in ("ptq_selection.py", "ptq_contract_runtime.py", "ptq_integer.py",
                                         "fp32_reference.py"))
    digest = hashlib.sha256()
    for path in [*paths, *sources]:
        with Path(path).open("rb") as stream:
            digest.update(hashlib.file_digest(stream, "sha256").digest())
    return digest.hexdigest()
