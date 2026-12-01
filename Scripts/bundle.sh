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

# SwiftPM (from Swift 6.4) links the binary as if built with the macOS 14 SDK, our minimum, and
# macOS then runs it in compatibility mode: no Liquid Glass or scroll edge effects. Record the
# real SDK version.
LINK_FLAGS=()
SDK_PATH="${SDKROOT:-$(xcrun --show-sdk-path 2>/dev/null || true)}"
if [[ -n "$SDK_PATH" && -f "$SDK_PATH/SDKSettings.plist" ]]; then
  SDK_VERSION="$(plutil -extract Version raw "$SDK_PATH/SDKSettings.plist")"
  MIN_MACOS="14.0"  # Package.swift's platforms
  LINK_FLAGS=(-Xlinker -platform_version -Xlinker macos -Xlinker "$MIN_MACOS" -Xlinker "$SDK_VERSION")
fi

swift build -c "$CONFIG" --product Salad ${LINK_FLAGS[@]+"${LINK_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path ${LINK_FLAGS[@]+"${LINK_FLAGS[@]}"})"

APP="$ROOT/build/$CONFIG/Salad.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/Salad" "$APP/Contents/MacOS/Salad"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/quirks.json "$APP/Contents/Resources/quirks.json"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/bin"
cp Resources/bin/salad "$APP/Contents/Resources/bin/salad"
chmod +x "$APP/Contents/Resources/bin/salad"

# SwiftPM resource bundles (none yet; picked up automatically once modules declare resources).
find "$BIN_DIR" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;

# Embedded frameworks (Sparkle). The executable looks in @executable_path/../Frameworks.
mkdir -p "$APP/Contents/Frameworks"
find "$BIN_DIR" -maxdepth 1 -name '*.framework' -exec cp -R {} "$APP/Contents/Frameworks/" \;

# Release builds get their version from the environment (the release workflow sets these).
# Local builds are named after the nearest tag, e.g. 0.9.1-5-g8b42342-dirty: five commits past
# 0.9.1, with uncommitted changes.
LOCAL_VERSION="$(git describe --tags --dirty 2>/dev/null | sed 's/^v//' || true)"
if [[ -n "${SALAD_VERSION:-$LOCAL_VERSION}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${SALAD_VERSION:-$LOCAL_VERSION}" "$APP/Contents/Info.plist"
fi
if [[ -n "${SALAD_BUILD:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $SALAD_BUILD" "$APP/Contents/Info.plist"
fi
if [[ -n "${SALAD_UPDATE_PUBLIC_KEY:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $SALAD_UPDATE_PUBLIC_KEY" "$APP/Contents/Info.plist"
fi

# Signs quietly: codesign notes every signature it overwrites, and Sparkle arrives signed by its
# developers, so those notes are expected. Anything else codesign says still shows.
sign() {
  local output
  if ! output="$(codesign "$@" 2>&1)"; then
    echo "$output" >&2
    return 1
  fi
  if [[ -n "$output" ]]; then grep -v ': replacing existing signature$' <<<"$output" >&2 || true; fi
}

# `security find-identity` without -v also lists self-signed (untrusted) identities, which codesign can still use.
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$IDENTITY\""; then
  SIGN=("$IDENTITY")
  echo "Signing with \"$IDENTITY\"."
else
  SIGN=(-)
  echo "warning: \"$IDENTITY\" not found; ad-hoc signed. Run 'make cert' once so permissions survive rebuilds." >&2
fi

# Inner code first (Sparkle's helpers and framework), then the app itself.
for framework in "$APP"/Contents/Frameworks/*.framework; do
  [[ -e "$framework" ]] || continue
  find "$framework" \( -name '*.xpc' -o -name '*.app' \) -prune -print0 | while IFS= read -r -d '' nested; do
    sign --force --sign "${SIGN[@]}" --timestamp=none "$nested"
  done
  if [[ -e "$framework/Versions/Current/Autoupdate" ]]; then
    sign --force --sign "${SIGN[@]}" --timestamp=none "$framework/Versions/Current/Autoupdate"
  fi
  sign --force --sign "${SIGN[@]}" --timestamp=none "$framework"
done
sign --force --sign "${SIGN[@]}" --identifier "$BUNDLE_ID" --timestamp=none "$APP"

codesign --verify --strict "$APP"
echo "Built $APP"
