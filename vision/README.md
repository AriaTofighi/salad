# Salad's UI detector

Salad's optional vision detector finds icon-only buttons, checkboxes and toggles that apps don't expose to accessibility (PLAN.md §4.11). This folder turns an open-weights detector into the Core ML model Salad downloads.

The default source is **OmniParser v2.0 `icon_detect`** (`microsoft/OmniParser-v2.0` on Hugging Face). Its weights are **AGPL-3.0**: GPL-3.0 §13 allows combining them with Salad, and they ship as a separate, opt-in download with their own license file.

## Why the pipeline looks like this

The upstream weights are Python pickles (`model.pt`). Loading a pickle can run arbitrary code, so they never touch Salad, a developer laptop, or a networked machine:

1. **Download** at a pinned Hugging Face revision, then **verify** the file's SHA-256 against one you supply. A mismatch stops everything.
2. **Convert** inside a throwaway Docker container started with `--network none`.
3. **Check** the result: one image input of the expected size, one output shaped `[1, 4 + classes, N]`.
4. **Publish** only the zipped `.mlpackage`, its SHA-256 and the weights' license.

Salad verifies that SHA-256 again before installing, then compiles and loads only the Core ML model.

## Export settings

- **Input size and shape:** desktop windows are wide and toolbar icons are tiny (16–24 pt). Squashing a wide window into 640×640 shrinks icons to 4–5 px and kills recall, so compare 640, 1024 and 1280 square and a 16:10 rectangle (1280×800) with `benchmark.py`. Salad always letterboxes (pads), never stretches.
- **`nms=False`:** Salad runs non-maximum suppression in Swift, so the whole graph stays on the Neural Engine.
- **FP16** by default; INT8 only if the benchmark shows no recall loss.

## Running it

From GitHub: **Actions → Vision model → Run workflow**, with:

| Input | Meaning |
|---|---|
| `revision` | Hugging Face commit hash of `microsoft/OmniParser-v2.0` to use |
| `weights_sha256` | Expected SHA-256 of `icon_detect/model.pt` at that revision |
| `image_size` | Model input, e.g. `1280` or `800,1280` (height,width) |
| `publish` | Attach the model to a GitHub release (off by default) |

Then put the printed URL and SHA-256 into `ModelManifest.published` in `Sources/SaladVision/ModelStore.swift`.

To benchmark on a Mac: `python3 benchmark.py --model UIDetector.mlpackage --screenshots path/to/set` (see the script for the label format).
