#!/usr/bin/env bash
# Renders Resources/AppIcon.svg into Resources/AppIcon.icns with tools macOS
# already has: Quick Look draws the SVG, sips scales it, iconutil packs it.
# The committed .icns is what the build uses; this is only for when the SVG
# changes.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SVG="$ROOT/Resources/AppIcon.svg"
OUT="${1:-$ROOT/Resources/AppIcon.icns}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

qlmanage -t -s 1024 -o "$WORK" "$SVG" >/dev/null
PNG="$WORK/AppIcon.svg.png"
SET="$WORK/AppIcon.iconset"
mkdir "$SET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$PNG" --out "$SET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$PNG" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$OUT"
echo "==> $OUT"
