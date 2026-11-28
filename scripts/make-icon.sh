#!/bin/bash
# Regenerate Resources/AppIcon.icns from design/logo/concept-2.svg (the chosen logo).
# Rasterizes the SVG with AppKit (scripts/rasterize-svg.swift), so no extra tools are needed.
set -euo pipefail
cd "$(dirname "$0")/.."
SVG="${1:-design/logo/concept-2.svg}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
SRC="$TMP/icon-1024.png"
swift scripts/rasterize-svg.swift "$SVG" "$SRC" 1024
SET="$TMP/AppIcon.iconset"
mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$SRC" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$SRC" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
