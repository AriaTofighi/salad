#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds Salad with SwiftPM and assembles build/<config>/Salad.app.
#
# Usage: Scripts/bundle.sh [debug|release]
#
# Signing: uses the "Salad Code Signing" certificate when it's in your keychain
# (create it once with `make cert`), so macOS keeps Accessibility permission
# across rebuilds. Without it the app is ad-hoc signed and you'll have to
# re-grant permission after every build. Override with SALAD_SIGN_IDENTITY.

set -euo pipefail

CONFIG="${1:-debug}"
case "$CONFIG" in
  debug|release) ;;
  *) echo "usage: $0 [debug|release]" >&2; exit 64 ;;
esac

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

IDENTITY="${SALAD_SIGN_IDENTITY:-Salad Code Signing}"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Resources/Info.plist)"

swift build -c "$CONFIG" --product Salad
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="$ROOT/build/$CONFIG/Salad.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/Salad" "$APP/Contents/MacOS/Salad"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/quirks.json "$APP/Contents/Resources/quirks.json"
mkdir -p "$APP/Contents/Resources/bin"
cp Resources/bin/salad "$APP/Contents/Resources/bin/salad"
chmod +x "$APP/Contents/Resources/bin/salad"

# SwiftPM resource bundles (none yet; picked up automatically once modules declare resources).
find "$BIN_DIR" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;

# `security find-identity` without -v also lists self-signed (untrusted) identities, which codesign can still use.
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$IDENTITY\""; then
  codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" --timestamp=none "$APP"
  echo "Signed with \"$IDENTITY\"."
else
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
  echo "warning: \"$IDENTITY\" not found; ad-hoc signed. Run 'make cert' once so permissions survive rebuilds." >&2
fi

codesign --verify --strict "$APP"
echo "Built $APP"
