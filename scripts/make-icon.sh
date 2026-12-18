#!/bin/zsh
# Builds Resources/AppIcon.icns from Resources/AppIcon-1024.png, the cube « Coussin » of December 2026
# (on a transparent background, its body at 824 of 1024 as in macOS's icon grid).
# Called by build.sh on every build, so the icon always matches the artwork.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/AppIcon.iconset"
cp Resources/AppIcon-1024.png "$WORK/icon-1024.png"
[[ -s "$WORK/icon-1024.png" ]] || { echo "✗ Kanif's icon artwork is missing (Resources/AppIcon-1024.png)." >&2; exit 1; }
for size in 16 32 128 256 512; do
  sips -z $size $size "$WORK/icon-1024.png" --out "$WORK/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z $double $double "$WORK/icon-1024.png" --out "$WORK/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$WORK/AppIcon.iconset" -o Resources/AppIcon.icns
