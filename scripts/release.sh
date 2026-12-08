#!/bin/zsh
# Publishes a new version of Kanif. Before running it:
#   1. put the new number in VERSION (2.1.0);
#   2. write what's new in releases/<version>.md, in Markdown, for the people who use Kanif. That
#      text is the one source: Kanif's update window, the GitHub release and, later, the site.
# Then, on main:  ./scripts/release.sh
#
# It builds and notarizes the .dmg (make-dmg.sh), signs it for Sparkle with the private key from
# the keychain, writes the .dmg's size, signature and checksum at the top of the notes, and asks
# before publishing anything. Then: the version and the .dmg on GitHub, and only once the .dmg is
# online, the version added to site/public/appcast.xml and pushed. The site rebuilds and, within a
# day, every Kanif shows "Update to <version>".
#
#   DRY_RUN=1 ./scripts/release.sh                     everything but publishing (no GitHub, no push)
#   SPARKLE_KEY_FILE=key ./scripts/release.sh          sign with a key file instead of the keychain
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(tr -d '[:space:]' < VERSION)"
NOTES="releases/$VERSION.md"
DMG="dist/Kanif-$VERSION.dmg"
APP="build/Kanif.app"
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
DRY_RUN="${DRY_RUN:-0}"
releases() { /usr/bin/python3 -I scripts/releases.py "$@"; }
fail() { print -u2 "✗ $*"; exit 1; }

echo "→ Kanif $VERSION"
[[ -f "$NOTES" ]] || fail "$NOTES is missing: write what's new in Kanif $VERSION there first."
[[ -f Resources/sparkle-public-key ]] || fail "Resources/sparkle-public-key is missing (DEVELOPMENT.md, \"Updates and releases\")."
if [[ "$DRY_RUN" != "1" ]]; then
  [[ "$(git branch --show-current)" == "main" ]] || fail "Publish from main: the site is built from it."
  others="$(git status --porcelain -- . ":(exclude)VERSION" ":(exclude)$NOTES")"
  [[ -z "$others" ]] || fail "Changes not committed, besides VERSION and the notes:\n$others"
  git fetch -q origin
  [[ "$(git rev-list --count HEAD..origin/main)" == "0" ]] || fail "GitHub has commits this copy lacks: git pull first."
  ! gh release view "v$VERSION" --repo Lautobus/Kanif >/dev/null 2>&1 || fail "Kanif $VERSION is already on GitHub: raise VERSION."
fi

./scripts/make-dmg.sh

if [[ "$DRY_RUN" != "1" ]]; then
  # Read codesign's answer whole first: piped straight into grep -q, codesign is cut off as soon as
  # grep finds the line, and pipefail takes that for a failure even when the signature is right.
  signature="$(codesign -dvv "$APP" 2>&1)"
  [[ "$signature" == *$'\n'"Authority=Developer ID Application"* ]] \
    || fail "The app isn't signed with a Developer ID: macOS would block the update."
  xcrun stapler validate -q "$DMG" || fail "$DMG isn't notarized."
fi

echo "→ Signing the update"
KEY_ARGS=()
if [[ -n "${SPARKLE_KEY_FILE:-}" ]]; then
  KEY_ARGS=(--ed-key-file "$SPARKLE_KEY_FILE")
else
  # The key in the keychain must be the one whose public half every Kanif carries.
  [[ "$("$SPARKLE_BIN/generate_keys" -p 2>/dev/null)" == "$(tr -d '[:space:]' < Resources/sparkle-public-key)" ]] \
    || fail "The keychain's update key doesn't match Resources/sparkle-public-key (DEVELOPMENT.md, \"Updates and releases\")."
fi
SIGNATURE="$("$SPARKLE_BIN/sign_update" -p "${KEY_ARGS[@]}" "$DMG")"
"$SPARKLE_BIN/sign_update" --verify "${KEY_ARGS[@]}" "$DMG" "$SIGNATURE" >/dev/null || fail "The signature doesn't verify."

releases stamp "$NOTES" \
  "version=$VERSION" \
  "build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")" \
  "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  "minimumSystemVersion=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")" \
  "size=$(stat -f %z "$DMG")" \
  "signature=$SIGNATURE" \
  "sha256=$(shasum -a 256 "$DMG" | cut -d' ' -f1)"
releases github "$NOTES" > build/github-notes.md
releases appcast releases site/public/appcast.xml

if [[ "$DRY_RUN" == "1" ]]; then
  echo "✓ Ready, nothing published (DRY_RUN): $DMG, $NOTES, build/github-notes.md, site/public/appcast.xml"
  exit 0
fi

echo
echo "  GitHub: version v$VERSION with $DMG, text in build/github-notes.md"
echo "  Then kanif.tools/appcast.xml: every Kanif will offer $VERSION within a day."
read -q "?Publish Kanif $VERSION? [y/N] " || { echo; fail "Nothing published."; }
echo

echo "→ GitHub"
git add VERSION "$NOTES"
git commit -q -m "Kanif $VERSION"
git push -q origin main
gh release create "v$VERSION" "$DMG" --repo Lautobus/Kanif --target "$(git rev-parse HEAD)" \
  --title "Kanif $VERSION" --notes-file build/github-notes.md

# The .dmg is online: only now do the installed copies hear of it.
echo "→ Announcing the update (kanif.tools/appcast.xml)"
git add site/public/appcast.xml
git commit -q -m "Kanif $VERSION: announce the update"
git push -q origin main
echo "✓ Kanif $VERSION published. The site rebuilds in a minute or two (GitHub › Actions › Site)."
