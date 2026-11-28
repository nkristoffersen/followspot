#!/bin/bash
# Build Followspot.app (release) into ./build/.
#   ARCHS="arm64 x86_64"  universal binary (used by CI)
#   SIGN_IDENTITY=-       force ad-hoc signing
#   SIGN_IDENTITY="Developer ID Application: …"  release signing (see docs/RELEASING.md)
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
ARCH_FLAGS=()
for a in ${ARCHS:-}; do ARCH_FLAGS+=(--arch "$a"); done
swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --product Followspot
BIN="$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/Followspot"

APP="build/Followspot.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Followspot"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Sign with a stable identity so macOS privacy grants (Input Monitoring, Accessibility,
# Screen Recording) survive rebuilds. Defaults to the first "Apple Development" identity in
# the keychain; falls back to ad-hoc ("-"), where grants are lost on every rebuild.
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Apple Development/ { print $2; exit }')"
  SIGN_IDENTITY="${SIGN_IDENTITY:--}"
fi
# Hardened runtime always; a secure timestamp for real identities (notarization requires it).
TIMESTAMP=(--timestamp)
[ "$SIGN_IDENTITY" = "-" ] && TIMESTAMP=(--timestamp=none)
codesign --force --sign "$SIGN_IDENTITY" --identifier com.github.nkristoffersen.followspot \
  --options runtime "${TIMESTAMP[@]}" "$APP"
[ "$SIGN_IDENTITY" = "-" ] && echo "warning: ad-hoc signed; privacy permissions reset on each rebuild" >&2
echo "Built $APP"
