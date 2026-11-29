# SPDX-License-Identifier: GPL-3.0-or-later
"""Measure a converted detector on labelled macOS screenshots (macOS only: runs Core ML).

The screenshot folder holds PNGs plus labels.json:
    {"window.png": [[x, y, width, height], ...], ...}   # boxes in image pixels
Prints recall and precision at IoU 0.5 and the median latency, so export variants
(input size, FP16 vs INT8) can be compared.
"""

import argparse
import json
import statistics
import time
from pathlib import Path


def iou(a, b) -> float:
    ax2, ay2, bx2, by2 = a[0] + a[2], a[1] + a[3], b[0] + b[2], b[1] + b[3]
    w = max(0.0, min(ax2, bx2) - max(a[0], b[0]))
    h = max(0.0, min(ay2, by2) - max(a[1], b[1]))
    inter = w * h
    union = a[2] * a[3] + b[2] * b[3] - inter
    return inter / union if union > 0 else 0.0


def letterbox(image, size):
    from PIL import Image

    height, width = (size, size) if isinstance(size, int) else size
    scale = min(width / image.width, height / image.height)
    resized = image.resize((round(image.width * scale), round(image.height * scale)))
    canvas = Image.new("RGB", (width, height), (114, 114, 114))
    pad = ((width - resized.width) // 2, (height - resized.height) // 2)
    canvas.paste(resized, pad)
    return canvas, scale, pad


def detect(model, image, size, threshold=0.3):
    import numpy as np

    canvas, scale, pad = letterbox(image.convert("RGB"), size)
    start = time.perf_counter()
    output = next(iter(model.predict({model.get_spec().description.input[0].name: canvas}).values()))
    elapsed = time.perf_counter() - start
    array = np.asarray(output)[0]
    if array.shape[0] > array.shape[1]:
        array = array.T
    boxes = []
    for cx, cy, w, h, *scores in array.T:
        if max(scores) >= threshold:
            x, y = (cx - w / 2 - pad[0]) / scale, (cy - h / 2 - pad[1]) / scale
            boxes.append([x, y, w / scale, h / scale])
    return boxes, elapsed


def main() -> None:
    import coremltools as ct
    from PIL import Image

    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--screenshots", type=Path, required=True)
    parser.add_argument("--image-size", default="1280")
    args = parser.parse_args()
    parts = [int(p) for p in args.image_size.split(",")]
    size = parts[0] if len(parts) == 1 else tuple(parts)

    model = ct.models.MLModel(str(args.model))
    labels = json.loads((args.screenshots / "labels.json").read_text())
    found = expected = predicted = 0
    times = []
    for name, truth in labels.items():
        boxes, elapsed = detect(model, Image.open(args.screenshots / name), size)
        times.append(elapsed)
        expected += len(truth)
        predicted += len(boxes)
        found += sum(1 for t in truth if any(iou(t, b) >= 0.5 for b in boxes))
    print(
        json.dumps(
            {
                "recall": round(found / max(expected, 1), 3),
                "precision": round(found / max(predicted, 1), 3),
                "median_ms": round(statistics.median(times) * 1000, 1) if times else None,
            }
        )
    )


if __name__ == "__main__":
    main()
