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

# Ad-hoc signature with a stable identifier so macOS privacy grants (Input Monitoring,
# Accessibility) are tied to the bundle ID. Re-grant may be needed after rebuilds.
codesign --force --sign "${SIGN_IDENTITY:--}" --identifier dev.limelight.Limelight \
  --options runtime "$APP"
echo "Built $APP"
