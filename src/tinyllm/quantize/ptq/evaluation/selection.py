"""Selection thresholds and input identity shared by the contract evaluators."""
import hashlib
import json
from pathlib import Path

from ptq import ROOT

PIQA_MINIMUM_V11 = 605  # numerical_contract.md §14.3 (since v1.1)


def selection_digest(artifact, sources=()):
    """Hash the actual prepared inputs, selection data and evaluator code, not just paths."""
    artifact = Path(artifact)
    config = json.loads(artifact.read_text(encoding="utf-8"))
    paths = [artifact, artifact.parent/config["weights"], artifact.parent/config["coefficients"]]
    paths.extend(ROOT/"data"/name for name in ("wikitext_selection.json", "piqa_selection.json", "cache_cases.json"))
    paths.extend((Path(__file__), ROOT/"ptq/contract/runtime.py", ROOT/"ptq/contract/integer.py",
                  ROOT/"ptq/contract/rms_silu.py", ROOT/"ptq/contract/softmax.py",
                  ROOT/"ptq/reference/fp32.py"))
    digest = hashlib.sha256()
    for path in [*paths, *sources]:
        with Path(path).open("rb") as stream:
            digest.update(hashlib.file_digest(stream, "sha256").digest())
    return digest.hexdigest()
