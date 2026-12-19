"""Verify the DDR image against the recorded numerical artifact."""
import hashlib
import json
import mmap
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

from safetensors.numpy import load_file, save_file

from tools.ddr_image.source import ARTIFACT, CANDIDATE, FILES, sha
from tools.ddr_image.verify import descriptor
from tb.sim.case import PYTHON, ROOT, execute, require

BASELINE = ARTIFACT.parent / "heldout_v2.json"


def check_provenance(artifact):
    stage4 = json.loads(BASELINE.read_text())["protocol"]
    require((stage4["contract_version"], stage4["artifact_name"]) == ("2.0", CANDIDATE),
            "Stage 4 reference version")
    hashes = {}
    for name in FILES:
        hashes[name] = sha(artifact / name)
        require(hashes[name] == stage4["artifact_sha256"][name], f"{name}: Stage 4 SHA-256 mismatch")
    return hashes


def image_command(action, path, artifact):
    return [PYTHON, "-m", "tools.ddr_image.image", action, str(path), "--artifact", str(artifact)]


def shared_image(out, artifact, hashes):
    tools = {path.name: sha(path) for path in (ROOT / "tools/ddr_image").glob("*.py")}
    inputs = json.dumps({"artifact": hashes, "tools": tools}, sort_keys=True).encode()
    cache = ROOT / "tb/out/ddr-cache"
    entry = cache / hashlib.sha256(inputs).hexdigest()
    image = entry / "model.bin"
    if entry.is_dir():
        return image, None

    cache.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=cache) as temporary:
        staged = Path(temporary) / "ddr"
        pack = execute("pack", image_command("pack", staged / image.name, artifact), out)
        try:
            staged.rename(entry)
        except OSError:
            # Another run may have published the same complete entry first.
            if not image.is_file() or not image.with_suffix(".bin.json").is_file():
                raise
    return image, pack


def check_bad_inputs(out, artifact, image, metadata):
    with TemporaryDirectory(dir=out) as tmp:
        temporary = Path(tmp)
        config, coeff_path, weights = FILES
        # The unchanged files are inputs. Only the cloned coefficient file is edited.
        for name in (config, weights):
            (temporary / name).symlink_to((artifact / name).resolve())
        coeff = load_file(artifact / coeff_path)
        key = "model.layers.0.self_attn.q_proj.output.shift"
        coeff[key].flat[0] = 17
        save_file(coeff, temporary / coeff_path)
        rejected = temporary / "rejected.bin"
        bad_coeff = execute("invalid-shift", image_command("pack", rejected, temporary),
                            out, expected=1, match="q_proj.output: shift outside [18, 33]")
        require(not rejected.exists() and not rejected.with_suffix(".bin.json").exists(),
                "invalid input published an image or manifest")
        bad_coeff["changed"] = {"tensor": key, "index": 0, "value": 17}
        bad_coeff["diagnostic"] = (out / "invalid-shift.log").read_text().strip()

        corrupt = temporary / "corrupt.bin"
        shutil.copyfile(image, corrupt)
        shutil.copyfile(image.with_suffix(".bin.json"), corrupt.with_suffix(".bin.json"))
        with corrupt.open("r+b") as stream:
            with mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
                entries = descriptor(data, metadata["load_address"], metadata["descriptor_address"])
            entry = entries[255, 11]
            offset = entry["address"] - metadata["load_address"] + 4*1408
            stream.seek(offset)
            value = stream.read(1)[0]
            stream.seek(offset)
            stream.write(bytes([value ^ 1]))
        bad_image = execute("corrupt-r192", image_command("verify", corrupt, artifact),
                            out, expected=1, match="R192 nodes")
        bad_image["changed"] = {"offset": offset, "old_byte": value, "new_byte": value ^ 1}
        bad_image["diagnostic"] = (out / "corrupt-r192.log").read_text().strip()
        return {"invalid_shift": bad_coeff, "corrupt_r192": bad_image}


def roundtrip(out, artifact):
    hashes = check_provenance(artifact)
    directory = out / "ddr"
    directory.mkdir()
    image = directory / "model.bin"
    shared, pack = shared_image(directory, artifact, hashes)
    image.symlink_to(shared)
    image.with_suffix(".bin.json").symlink_to(shared.with_suffix(".bin.json"))
    verify = execute("verify", image_command("verify", image, artifact), directory)
    decoded = json.loads((directory / "verify.log").read_text())
    require(sha(image) == decoded["image"]["sha256"], "image SHA-256 mismatch")
    reference = {"path": str(BASELINE.relative_to(ROOT)), "sha256": sha(BASELINE)}
    return {"source_reference": reference, "inputs_sha256": hashes, "shared_image": str(shared), "pack": pack,
            "verify": verify, **decoded}


def rejection(out, artifact):
    directory = out / "ddr"
    image = directory / "model.bin"
    metadata = json.loads((directory / "model.bin.json").read_text())
    return check_bad_inputs(directory, artifact, image, metadata)
