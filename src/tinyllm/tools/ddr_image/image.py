"""Create and independently check a DDR image for the SmolLM2-135M core."""
import argparse
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

from .pack import make_entries, write_image
from .source import ARTIFACT, load_source, sha
from .verify import verify_image


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("pack", "verify"))
    parser.add_argument("image", type=Path)
    parser.add_argument("--artifact", type=Path, default=ARTIFACT)
    parser.add_argument("--load-address", type=lambda value: int(value, 0), default=0x10000)
    args = parser.parse_args()
    metadata_path = args.image.with_suffix(args.image.suffix + ".json")
    try:
        inputs = load_source(args.artifact)
        if args.action == "pack":
            entries = make_entries(*inputs)
            args.image.parent.mkdir(parents=True, exist_ok=True)
            with TemporaryDirectory(dir=args.image.parent) as directory:
                staged = Path(directory) / args.image.name
                metadata = write_image(staged, entries, args.load_address)
                totals = verify_image(staged, metadata, *inputs)
                metadata["sha256"] = sha(staged)
                staged_metadata = staged.with_suffix(staged.suffix + ".json")
                staged_metadata.write_text(json.dumps(metadata, indent=2) + "\n")
                staged.replace(args.image)
                staged_metadata.replace(metadata_path)
        else:
            metadata = json.loads(metadata_path.read_text())
            totals = verify_image(args.image, metadata, *inputs)
        print(json.dumps({"image": metadata, "verified": totals}))
        return 0
    except (ValueError, OSError, KeyError, TypeError) as error:
        print(f"{args.action} failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
