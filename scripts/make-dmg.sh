#!/bin/zsh
# Builds Kanif and packs it into dist/Kanif-<version>.dmg, to install it on another Mac:
# open the .dmg, drag Kanif onto Applications.
#
# When build.sh signed the app with a Developer ID certificate, the app and the .dmg are also
# notarized by Apple and the tickets stapled to them, so macOS opens Kanif without any warning,
# even offline. That needs the notary service's credentials, saved once in the keychain under the
# profile "kanif-notary" (DEVELOPMENT.md, "Notarize").
#   NOTARIZE=0 ./scripts/make-dmg.sh             a .dmg without notarization
#   NOTARY_PROFILE=other ./scripts/make-dmg.sh   another saved profile
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0 ./build.sh
VERSION="$(tr -d '[:space:]' < VERSION)"
APP="build/Kanif.app"
DMG="dist/Kanif-$VERSION.dmg"
PROFILE="${NOTARY_PROFILE:-kanif-notary}"
NOTARIZE="${NOTARIZE:-1}"

# The Developer ID the app was signed with, if any.
DEVELOPER_ID="$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=\(Developer ID Application: .*\)$/\1/p' | head -1)"
if [[ -z "$DEVELOPER_ID" && "$NOTARIZE" == "1" ]]; then
  echo "   ⚠️  The app is not signed with a Developer ID: the .dmg will not be notarized."
  NOTARIZE=0
fi
if [[ "$NOTARIZE" == "1" ]] && ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  echo "✗ The notary profile \"$PROFILE\" is missing from the keychain or doesn't work (or no connection)." >&2
  echo "  See DEVELOPMENT.md, \"Notarize\". NOTARIZE=0 makes a .dmg without notarization." >&2
  exit 1
fi

# Sends a file to Apple's notary service and waits for the answer (usually a few minutes).
notarize() {
  local file="$1" out id
  echo "   Sent to Apple, waiting for the answer…"
  out="$(xcrun notarytool submit "$file" --keychain-profile "$PROFILE" --wait 2>&1)" || true
  if ! grep -q "status: Accepted" <<<"$out"; then
    echo "$out" >&2
    id="$(awk '/^ *id: / {print $2; exit}' <<<"$out")"
    [[ -n "$id" ]] && xcrun notarytool log "$id" --keychain-profile "$PROFILE" >&2
    echo "✗ Apple refused $(basename "$file") (details above)." >&2
    exit 1
  fi
  echo "   ✓ Accepted"
}

if [[ "$NOTARIZE" == "1" ]]; then
  echo "→ Notarizing the app"
  ditto -c -k --keepParent "$APP" build/Kanif.zip
  notarize build/Kanif.zip
  rm -f build/Kanif.zip
  xcrun stapler staple -q "$APP"
fi

echo "→ Disk image"
CONTENT="build/dmg"
rm -rf "$CONTENT"
mkdir -p "$CONTENT" dist
ditto "$APP" "$CONTENT/Kanif.app"
ln -s /Applications "$CONTENT/Applications"
if [[ "$NOTARIZE" == "1" ]]; then
  cat > "$CONTENT/Read Before Installing.txt" <<'EOF'
Kanif — installation

1. Drag Kanif onto the Applications folder.
2. Open Kanif. It lives in the menu bar (a small cube with a face, top right of the screen).
3. On the first capture, allow Kanif in
   System Settings › Privacy & Security › Screen & System Audio Recording.

Requirements: a Mac with Apple silicon (M1 or later), macOS 14 or later.
EOF
else
  cat > "$CONTENT/Read Before Installing.txt" <<'EOF'
Kanif — installation

1. Drag Kanif onto the Applications folder.
2. Open Kanif. This copy isn't notarized by Apple, so macOS blocks it the first time:
   System Settings › Privacy & Security › "Open Anyway".
3. Kanif lives in the menu bar (a small cube with a face, top right of the screen).
4. On the first capture, allow Kanif in
   System Settings › Privacy & Security › Screen & System Audio Recording.

Requirements: a Mac with Apple silicon (M1 or later), macOS 14 or later.
EOF
fi

rm -f "$DMG"
hdiutil create -volname "Kanif $VERSION" -srcfolder "$CONTENT" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$CONTENT"

if [[ "$NOTARIZE" == "1" ]]; then
  echo "→ Notarizing the disk image"
  codesign --sign "$DEVELOPER_ID" --timestamp "$DMG"
  notarize "$DMG"
  xcrun stapler staple -q "$DMG"
  # What Gatekeeper will say on another Mac.
  spctl --assess --type open --context context:primary-signature -v "$DMG" 2>&1 | sed 's/^/   /'
  echo "✓ $DMG ($(du -h "$DMG" | cut -f1)), notarized"
else
  echo "✓ $DMG ($(du -h "$DMG" | cut -f1)), not notarized"
fi
