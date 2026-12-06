#!/bin/zsh
# App icon (.icns) of a tool app, drawn from its tile in the panel (ToolIcon.swift).
# Usage: scripts/make-tool-icon.sh <tool id> <out.icns>   (after `swift build -c release`)
set -euo pipefail
cd "$(dirname "$0")/.."
ID="$1"
OUT="$2"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/AppIcon.iconset"
.build/release/Kanif --render-icon "$ID" "$WORK/icon.png"
[[ -s "$WORK/icon.png" ]] || { echo "✗ The icon of \"$ID\" was not drawn." >&2; exit 1; }
for size in 16 32 128 256 512; do
  sips -z $size $size "$WORK/icon.png" --out "$WORK/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double "$WORK/icon.png" --out "$WORK/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/AppIcon.iconset" -o "$OUT"
