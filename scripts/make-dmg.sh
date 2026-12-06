#!/bin/zsh
# Builds Kanif and packs it into dist/Kanif-<version>.dmg, to install it on another Mac:
# open the .dmg, drag Kanif onto Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0 ./build.sh
VERSION="$(tr -d '[:space:]' < VERSION)"
DMG="dist/Kanif-$VERSION.dmg"

echo "→ Disk image"
CONTENT="build/dmg"
rm -rf "$CONTENT"
mkdir -p "$CONTENT" dist
ditto build/Kanif.app "$CONTENT/Kanif.app"
ln -s /Applications "$CONTENT/Applications"
cat > "$CONTENT/Read Before Installing.txt" <<'EOF'
Kanif — installation

1. Drag Kanif onto the Applications folder.
2. Open Kanif. Since the app doesn't come from the App Store or from a developer
   registered with Apple, macOS blocks it the first time:
   System Settings › Privacy & Security › "Open Anyway".
3. Kanif lives in the menu bar (pocket knife icon, top right of the screen).
4. On the first capture, allow Kanif in
   System Settings › Privacy & Security › Screen & System Audio Recording.

Requirements: a Mac with Apple silicon (M1 or later), macOS 14 or later.
EOF

rm -f "$DMG"
hdiutil create -volname "Kanif $VERSION" -srcfolder "$CONTENT" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$CONTENT"
echo "✓ $DMG ($(du -h "$DMG" | cut -f1))"
