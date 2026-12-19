#!/bin/zsh
# Publishes a new version of Kanif. Before running it:
#   1. put the new number in VERSION (2.1.0);
#   2. write what's new in releases/<version>.md, in Markdown, for the people who use Kanif. That
#      text is the one source: Kanif's update window, the GitHub release and, later, the site.
# Then, on main:  ./scripts/release.sh
#
# It prepares, then publishes:
#   prepare  takes the latest yt-dlp (it runs from inside the app: a new Kanif is how it changes),
#            builds and notarizes the .dmg (make-dmg.sh), signs it for Sparkle with the private key
#            from the keychain, writes the .dmg's size, signature and checksum at the top of the
#            notes, and writes the GitHub text (build/github-notes.md) and site/public/appcast.xml.
#            Nothing leaves the Mac.
#   publish  the version, the .dmg and the source of FFmpeg and LAME on GitHub, and only once the
#            .dmg is online, the appcast pushed to the site. The site rebuilds and, within a day, every Kanif shows "Update to <version>".
# Between the two it asks "Publish?" in the terminal. The steps also run apart, for a Claude session
# (it can't answer that question) or to look at everything before deciding:
#
#   ./scripts/release.sh --prepare                     prepare only, then stop
#   ./scripts/release.sh --publish                     publish what --prepare made, without asking
#   DRY_RUN=1 ./scripts/release.sh                     prepare without the checks for publishing
#   SPARKLE_KEY_FILE=key ./scripts/release.sh          sign with a key file instead of the keychain
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(tr -d '[:space:]' < VERSION)"
NOTES="releases/$VERSION.md"
DMG="dist/Kanif-$VERSION.dmg"
APP="build/Kanif.app"
APPCAST="site/public/appcast.xml"
SPARKLE_BIN=".build/artifacts/sparkle/Sparkle/bin"
DRY_RUN="${DRY_RUN:-0}"
releases() { /usr/bin/python3 -I scripts/releases.py "$@"; }
fail() { print -u2 "✗ $*"; exit 1; }
# FFmpeg and LAME (LGPL), as compiled into the app: their source travels with every version, attached
# to its GitHub release next to the .dmg (where Kanif is downloaded from), as the LGPL asks.
# The prepare step copies the official archives fetch-tools.sh compiled into dist/.
source_archives() {
  local ffmpeg="$(tr -d '[:space:]' < vendor/bin/ffmpeg.version 2>/dev/null)"
  local lame="$(tr -d '[:space:]' < vendor/bin/lame.version 2>/dev/null)"
  [[ -n "$ffmpeg" && -n "$lame" ]] || fail "vendor/bin/ffmpeg.version or lame.version is missing: FORCE=ffmpeg ./scripts/fetch-tools.sh"
  SOURCES=("dist/ffmpeg-$ffmpeg.tar.xz" "dist/lame-$lame.tar.gz")
  SOURCES_SAID="FFmpeg $ffmpeg and LAME $lame"
}
# One fact written at the top of the notes by the prepare step (signature, size…), or nothing.
fact() { sed -n "2,/^---\$/s/^$1: //p" "$NOTES"; }

case "${1:-}" in
  "") MODE=all ;;
  --prepare) MODE=prepare ;;
  --publish) MODE=publish ;;
  *) fail "Unknown option ${1}: ./scripts/release.sh [--prepare | --publish]" ;;
esac
[[ "$DRY_RUN" != "1" || "$MODE" != "publish" ]] || fail "DRY_RUN publishes nothing: run --publish without it."

echo "→ Kanif $VERSION"
[[ -f "$NOTES" ]] || fail "$NOTES is missing: write what's new in Kanif $VERSION there first."
[[ -f Resources/sparkle-public-key ]] || fail "Resources/sparkle-public-key is missing (DEVELOPMENT.md, \"Updates and releases\")."
if [[ "$DRY_RUN" != "1" ]]; then
  [[ "$(git branch --show-current)" == "main" ]] || fail "Publish from main: the site is built from it."
  others="$(git status --porcelain -- . ":(exclude)VERSION" ":(exclude)$NOTES" ":(exclude)$APPCAST")"
  [[ -z "$others" ]] || fail "Changes not committed, besides VERSION, the notes and the appcast:\n$others"
  git fetch -q origin
  [[ "$(git rev-list --count HEAD..origin/main)" == "0" ]] || fail "GitHub has commits this copy lacks: git pull first."
  ! gh release view "v$VERSION" --repo Lautobus/Kanif >/dev/null 2>&1 || fail "Kanif $VERSION is already on GitHub: raise VERSION."
fi

KEY_ARGS=()
if [[ -n "${SPARKLE_KEY_FILE:-}" ]]; then
  KEY_ARGS=(--ed-key-file "$SPARKLE_KEY_FILE")
else
  # The key in the keychain must be the one whose public half every Kanif carries.
  [[ "$("$SPARKLE_BIN/generate_keys" -p 2>/dev/null)" == "$(tr -d '[:space:]' < Resources/sparkle-public-key)" ]] \
    || fail "The keychain's update key doesn't match Resources/sparkle-public-key (DEVELOPMENT.md, \"Updates and releases\")."
fi

if [[ "$MODE" != "publish" ]]; then
  # yt-dlp runs from inside the signed app and changes only with Kanif: every version takes the
  # latest, and its notes say which (the "ytdlp" fact, read by .github/workflows/yt-dlp.yml).
  FORCE=yt-dlp ./scripts/fetch-tools.sh
  ./scripts/make-dmg.sh
  source_archives
  for archive in $SOURCES; do
    cp "vendor/downloads/${archive:t}" "$archive" 2>/dev/null || fail "vendor/downloads/${archive:t} is missing: FORCE=ffmpeg ./scripts/fetch-tools.sh"
  done

  if [[ "$DRY_RUN" != "1" ]]; then
    # Read codesign's answer whole first: piped straight into grep -q, codesign is cut off as soon
    # as grep finds the line, and pipefail takes that for a failure even when the signature is right.
    signature="$(codesign -dvv "$APP" 2>&1)"
    [[ "$signature" == *$'\n'"Authority=Developer ID Application"* ]] \
      || fail "The app isn't signed with a Developer ID: macOS would block the update."
    xcrun stapler validate -q "$DMG" || fail "$DMG isn't notarized."
  fi

  echo "→ Signing the update"
  SIGNATURE="$("$SPARKLE_BIN/sign_update" -p "${KEY_ARGS[@]}" "$DMG")"
  "$SPARKLE_BIN/sign_update" --verify "${KEY_ARGS[@]}" "$DMG" "$SIGNATURE" >/dev/null || fail "The signature doesn't verify."

  releases stamp "$NOTES" \
    "version=$VERSION" \
    "build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")" \
    "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "minimumSystemVersion=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")" \
    "size=$(stat -f %z "$DMG")" \
    "signature=$SIGNATURE" \
    "sha256=$(shasum -a 256 "$DMG" | cut -d' ' -f1)" \
    "ytdlp=$(tr -d '[:space:]' < vendor/bin/yt-dlp.version)"
else
  # Publish exactly what --prepare made: the .dmg must still be the one the notes describe.
  echo "→ Checking what --prepare made"
  [[ -n "$(fact signature)" && "$(fact version)" == "$VERSION" ]] \
    || fail "$NOTES hasn't been prepared for $VERSION: run ./scripts/release.sh --prepare first."
  [[ -f "$DMG" ]] || fail "$DMG is missing: run ./scripts/release.sh --prepare again."
  xcrun stapler validate -q "$DMG" || fail "$DMG isn't notarized: run ./scripts/release.sh --prepare again."
  [[ "$(stat -f %z "$DMG")" == "$(fact size)" && "$(shasum -a 256 "$DMG" | cut -d' ' -f1)" == "$(fact sha256)" ]] \
    || fail "$DMG has changed since it was prepared: run ./scripts/release.sh --prepare again."
  "$SPARKLE_BIN/sign_update" --verify "${KEY_ARGS[@]}" "$DMG" "$(fact signature)" >/dev/null 2>&1 \
    || fail "The update signature in $NOTES doesn't match $DMG: run ./scripts/release.sh --prepare again."
  source_archives
  for archive in $SOURCES; do
    [[ -f "$archive" ]] || fail "$archive is missing: run ./scripts/release.sh --prepare again."
  done
fi
releases github "$NOTES" > build/github-notes.md
printf '\n%s\n' "The source code of $SOURCES_SAID, as compiled into Kanif (LGPL), is attached below." >> build/github-notes.md
releases appcast releases "$APPCAST"

if [[ "$DRY_RUN" == "1" ]]; then
  echo "✓ Ready, nothing published (DRY_RUN): $DMG, $NOTES, build/github-notes.md, $APPCAST"
  exit 0
fi
if [[ "$MODE" == "prepare" ]]; then
  echo "✓ Kanif $VERSION is ready, nothing published yet. To look at before publishing:"
  printf '    %-25s %s\n' "$NOTES" "what's new, and the .dmg's facts at the top" \
    build/github-notes.md "the text of the GitHub release" \
    "${SOURCES[1]}, ${SOURCES[2]:t}" "the source attached beside the .dmg (LGPL)" \
    "$APPCAST" "what every installed Kanif will read"
  echo "  yt-dlp inside: $(fact ytdlp) (the latest)"
  echo "  Then: ./scripts/release.sh --publish"
  exit 0
fi

echo
names=(${SOURCES:t})
echo "  GitHub: version v$VERSION with $DMG ($(fact size) bytes) and ${names[*]}, text in build/github-notes.md"
echo "  Then kanif.tools/appcast.xml: every Kanif will offer $VERSION within a day."
if [[ "$MODE" == "all" ]]; then
  read -q "?Publish Kanif $VERSION? [y/N] " || { echo; fail "Nothing published."; }
  echo
fi

echo "→ GitHub"
git add VERSION "$NOTES"
git diff --cached --quiet || git commit -q -m "Kanif $VERSION"
git push -q origin main
gh release create "v$VERSION" "$DMG" "${SOURCES[@]}" --repo Lautobus/Kanif --target "$(git rev-parse HEAD)" \
  --title "Kanif $VERSION" --notes-file build/github-notes.md

# The .dmg is online: only now do the installed copies hear of it.
echo "→ Announcing the update (kanif.tools/appcast.xml)"
git add "$APPCAST"
git diff --cached --quiet || git commit -q -m "Kanif $VERSION: announce the update"
git push -q origin main
echo "✓ Kanif $VERSION published. The site rebuilds in a minute or two (GitHub › Actions › Site)."
