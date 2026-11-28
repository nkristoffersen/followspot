#!/bin/bash
# Build Limelight.app (release, ad-hoc signed) into ./build/
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG" --product Limelight
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Limelight"

APP="build/Limelight.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Limelight"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# Sign with a stable identity so macOS privacy grants (Input Monitoring, Accessibility,
# Screen Recording) survive rebuilds. Defaults to the first "Apple Development" identity in
# the keychain; falls back to ad-hoc ("-"), where grants are lost on every rebuild.
if [ -z "${SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Apple Development/ { print $2; exit }')"
  SIGN_IDENTITY="${SIGN_IDENTITY:--}"
fi
codesign --force --sign "$SIGN_IDENTITY" --identifier dev.limelight.Limelight \
  --options runtime "$APP"
[ "$SIGN_IDENTITY" = "-" ] && echo "warning: ad-hoc signed; privacy permissions reset on each rebuild" >&2
echo "Built $APP"
