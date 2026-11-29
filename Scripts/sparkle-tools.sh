#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Downloads Sparkle's command-line tools (generate_keys, sign_update) at the version Salad
# uses, verifies the download's SHA-256, and prints the folder they're in.
#
# Usage: Scripts/sparkle-tools.sh [destination]   (default: .build/sparkle-tools)

set -euo pipefail

VERSION="2.10.1"
SHA256="1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27"
DEST="${1:-.build/sparkle-tools}"

if [[ -x "$DEST/bin/sign_update" ]]; then
  echo "$DEST/bin"
  exit 0
fi

mkdir -p "$DEST"
archive="$DEST/Sparkle-$VERSION.tar.xz"
curl -fsSL -o "$archive" "https://github.com/sparkle-project/Sparkle/releases/download/$VERSION/Sparkle-$VERSION.tar.xz"
echo "$SHA256  $archive" | shasum -a 256 --check --status || { echo "error: Sparkle download checksum mismatch" >&2; exit 1; }
tar -xJf "$archive" -C "$DEST"
echo "$DEST/bin"
