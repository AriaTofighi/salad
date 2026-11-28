# Contributing to Salad

Thanks for helping. Salad is GPL-3.0-or-later. By contributing, you agree your work is released under the same license.

## Ground rules

- **Clean-room only.** Build from observable behaviour and Apple's public documentation. Don't copy code, assets, icons, sounds or text from other apps, and don't decompile anything.
- **Privacy.** No telemetry and no network calls beyond updates and the optional vision model download.
- **Performance budgets** in [PLAN.md §9](PLAN.md) are requirements, not goals. Include timings in PRs that touch discovery, rendering or input.

## Developer Certificate of Origin

Every commit needs a `Signed-off-by` line certifying you wrote it or have the right to submit it under the project license ([developercertificate.org](https://developercertificate.org)). Add it automatically with:

```bash
git commit -s
```

There's no CLA.

## Setup

```bash
make cert   # once: self-signed certificate so Accessibility permission survives rebuilds
make run    # build and launch
make test   # unit tests
make lint   # formatting check (CI runs this)
```

## Code layout

`Sources/` has one module per subsystem (see [PLAN.md §3](PLAN.md)). `App/` is the menu bar app that wires them together. Each source file starts with:

```swift
// SPDX-License-Identifier: GPL-3.0-or-later
```

Style:

- Swift 6 with strict concurrency.
- Never run accessibility (AX) calls on the Swift concurrency thread pool (see PLAN.md §4.3).
- `make format` before pushing.

## App compatibility reports

If Salad mislabels or misses controls in an app, use the **App compatibility** issue template. Include the app's name and version, your macOS version, and a screenshot. Many fixes are a one-line entry in `quirks.json` (coming in Phase 4) and are a great first contribution.

## Pull requests

- Keep PRs focused, with one change each.
- Add or update tests for logic (label generation, matching, coordinates, settings).
- Describe how you tested it by hand, and in which apps.
