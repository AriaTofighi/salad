# SPDX-License-Identifier: GPL-3.0-or-later
"""Convert a YOLO-style detector to Core ML for Salad (see README.md).

Run only inside an offline, throwaway container: loading the .pt weights unpickles them,
which can run code. The weights' SHA-256 is checked before anything loads them.
"""

import argparse
import hashlib
import json
import shutil
import sys
from pathlib import Path


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def parse_size(text: str):
    parts = [int(part) for part in text.split(",")]
    return parts[0] if len(parts) == 1 else (parts[0], parts[1])


def check(package: Path, size) -> None:
    """The model must have one image input of the requested size and one [1, 4+C, N] output."""
    import coremltools as ct

    spec = ct.utils.load_spec(str(package))
    inputs = spec.description.input
    outputs = spec.description.output
    if len(inputs) != 1 or inputs[0].type.WhichOneof("Type") != "imageType":
        sys.exit("expected exactly one image input")
    image = inputs[0].type.imageType
    height, width = (size, size) if isinstance(size, int) else size
    if (image.height, image.width) != (height, width):
        sys.exit(f"input is {image.height}x{image.width}, expected {height}x{width}")
    if len(outputs) != 1:
        sys.exit(f"expected one output (export with nms=False), got {len(outputs)}")
    print(json.dumps({"input": [image.height, image.width], "output": outputs[0].name}))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--weights", type=Path, required=True)
    parser.add_argument("--weights-sha256", required=True)
    parser.add_argument("--image-size", default="1280")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    actual = sha256(args.weights)
    if actual != args.weights_sha256.lower():
        sys.exit(f"weights checksum mismatch: {actual}")

    from ultralytics import YOLO  # imported only after the checksum passed

    size = parse_size(args.image_size)
    exported = Path(YOLO(str(args.weights)).export(format="coreml", imgsz=size, nms=False, half=True))
    check(exported, size)
    args.out.mkdir(parents=True, exist_ok=True)
    target = args.out / "UIDetector.mlpackage"
    if target.exists():
        shutil.rmtree(target)
    shutil.move(str(exported), target)
    print(f"wrote {target}")


if __name__ == "__main__":
    main()
