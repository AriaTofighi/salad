#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# One-time: creates the EdDSA key pair that signs Salad's updates (PLAN.md §7.1).
#
# The private key is saved in your login keychain by Sparkle's generate_keys, and exported to
# a file for the SPARKLE_PRIVATE_KEY repository secret. The public key goes into the
# SALAD_UPDATE_PUBLIC_KEY repository variable, which release builds put in Info.plist.
#
# Usage: Scripts/create-update-keys.sh [output-dir]   (default: ~/salad-signing)

set -euo pipefail

OUT="${1:-$HOME/salad-signing}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$("$ROOT/Scripts/sparkle-tools.sh" "$ROOT/.build/sparkle-tools" | tail -1)"

mkdir -p "$OUT"
chmod 700 "$OUT"

# Creates the key in the keychain (or reuses an existing one) and prints the public key.
"$BIN/generate_keys" --account io.github.ariatofighi.salad
"$BIN/generate_keys" --account io.github.ariatofighi.salad -x "$OUT/sparkle-private-key.txt"
chmod 600 "$OUT/sparkle-private-key.txt"

echo
echo "Public key (set as the SALAD_UPDATE_PUBLIC_KEY repository variable):"
"$BIN/generate_keys" --account io.github.ariatofighi.salad -p
echo
echo "Private key exported to $OUT/sparkle-private-key.txt"
echo "Add its contents as the SPARKLE_PRIVATE_KEY repository secret, back it up with the .p12, then delete the file."
