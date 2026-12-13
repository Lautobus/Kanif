#!/bin/zsh
# Compile, sign, install in /Applications and relaunch Kanif.
#   ./build.sh               build + install
#   INSTALL=0 ./build.sh     build only (build/Kanif.app), used by scripts/make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Kanif"
EXECUTABLE="Kanif"
DEST="/Applications/$APP_NAME.app"
OLD_DEST="$HOME/Applications/$APP_NAME.app" # earlier install location
INSTALL="${INSTALL:-1}"
# Signing with the same certificate every time keeps macOS permissions across updates. By default:
# the Developer ID certificate if the keychain holds one (needed to notarize, see scripts/make-dmg.sh),
# else the personal "Lautobus Apps" certificate (scripts/make-signing-cert.sh), else ad hoc.
# SIGN_IDENTITY="…" picks another one.
# Tools carried inside the app (see scripts/fetch-tools.sh).
HELPERS=(yt-dlp ffmpeg ffprobe)
# Tool apps (own Dock icon) inside Kanif: "id|Name". Keep in sync with ToolApps.names.
TOOL_APPS=("download-video|Download Video" "convert-video|Convert Video" "convert-image|Convert Image")

echo "→ Compiling"
swift build -c release

./scripts/make-icon.sh # Kanif's icon, from KanifGlyph.swift
./scripts/fetch-tools.sh # does nothing when vendor/bin is already filled

echo "→ Assembling the app"
STAGE="build/$APP_NAME.app"
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD="$(date +%Y%m%d%H%M)"
rm -rf build
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources" "$STAGE/Contents/Helpers"
cp ".build/release/$EXECUTABLE" "$STAGE/Contents/MacOS/$EXECUTABLE"
for helper in $HELPERS; do cp "vendor/bin/$helper" "$STAGE/Contents/MacOS/$helper"; done
cp vendor/bin/yt-dlp.version "$STAGE/Contents/Resources/"
cp Resources/AppIcon.icns "$STAGE/Contents/Resources/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$STAGE/Contents/Info.plist"

# Updates (Sparkle): the public key that every update must match, and the framework itself.
# SPARKLE_PUBLIC_KEY="…" and SPARKLE_FEED_URL="…" override them, to try an update on this Mac
# (DEVELOPMENT.md, "Updates and releases"). Without a key, this build doesn't check for updates.
PUBLIC_KEY="${SPARKLE_PUBLIC_KEY:-$( [[ -f Resources/sparkle-public-key ]] && tr -d '[:space:]' < Resources/sparkle-public-key )}"
if [[ -n "$PUBLIC_KEY" ]]; then
  /usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $PUBLIC_KEY" "$STAGE/Contents/Info.plist"
else
  echo "   ⚠️  No Resources/sparkle-public-key: this build won't check for updates."
  /usr/libexec/PlistBuddy -c "Delete :SUPublicEDKey" "$STAGE/Contents/Info.plist"
fi
[[ -n "${SPARKLE_FEED_URL:-}" ]] && /usr/libexec/PlistBuddy -c "Set :SUFeedURL $SPARKLE_FEED_URL" "$STAGE/Contents/Info.plist"
mkdir -p "$STAGE/Contents/Frameworks"
ditto .build/release/Sparkle.framework "$STAGE/Contents/Frameworks/Sparkle.framework"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$STAGE/Contents/Resources/Sparkle-LICENSE.txt" # MIT: the notice travels with it

# Names an app's icon after its content (AppIcon-<hash>.icns): a changed icon is a new file for
# macOS and the Dock, which otherwise can keep showing an old picture from their caches.
name_icon_by_content() {
  local app="$1"
  local hash="$(md5 -q "$app/Contents/Resources/AppIcon.icns" | cut -c1-8)"
  mv "$app/Contents/Resources/AppIcon.icns" "$app/Contents/Resources/AppIcon-$hash.icns"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon-$hash" "$app/Contents/Info.plist"
}
name_icon_by_content "$STAGE"

TO_SIGN=()
for helper in $HELPERS; do TO_SIGN+=("$STAGE/Contents/MacOS/$helper"); done

# What each tool takes when files are dropped on its Dock icon (Alternate: never the default app).
document_types() {
  local plist="$2" types=()
  case "$1" in
    convert-video) types=(public.movie public.audiovisual-content) ;;
    convert-image) types=(public.image) ;;
    download-video) types=(public.plain-text com.apple.web-internet-location) ;;
    *) return ;;
  esac
  local pb=/usr/libexec/PlistBuddy
  $pb -c "Add :CFBundleDocumentTypes array" -c "Add :CFBundleDocumentTypes:0 dict" \
      -c "Add :CFBundleDocumentTypes:0:CFBundleTypeName string Files" \
      -c "Add :CFBundleDocumentTypes:0:CFBundleTypeRole string Viewer" \
      -c "Add :CFBundleDocumentTypes:0:LSHandlerRank string Alternate" \
      -c "Add :CFBundleDocumentTypes:0:LSItemContentTypes array" "$plist"
  local i=0
  for type in "${types[@]}"; do
    $pb -c "Add :CFBundleDocumentTypes:0:LSItemContentTypes:$i string $type" "$plist"
    i=$((i + 1))
  done
}

for entry in $TOOL_APPS; do
  id="${entry%%|*}"
  name="${entry#*|}"
  echo "   + $name"
  TOOL="$STAGE/Contents/Helpers/$name.app"
  mkdir -p "$TOOL/Contents/MacOS" "$TOOL/Contents/Resources"
  cp ".build/release/$EXECUTABLE" "$TOOL/Contents/MacOS/$EXECUTABLE"
  sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" -e "s/__TOOL_ID__/$id/g" -e "s/__TOOL_NAME__/$name/g" \
    Resources/ToolInfo.plist > "$TOOL/Contents/Info.plist"
  document_types "$id" "$TOOL/Contents/Info.plist"
  ./scripts/make-tool-icon.sh "$id" "$TOOL/Contents/Resources/AppIcon.icns"
  name_icon_by_content "$TOOL"
  TO_SIGN+=("$TOOL")
done

echo "→ Signature"
DEVELOPER_ID="$(security find-identity -v -p codesigning | awk -F'"' '/"Developer ID Application: / {print $2; exit}')"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  SIGN="$SIGN_IDENTITY"
elif [[ -n "$DEVELOPER_ID" ]]; then
  SIGN="$DEVELOPER_ID"
elif security find-identity -p codesigning | grep -q '"Lautobus Apps"'; then
  SIGN="Lautobus Apps"
else
  echo "   ⚠️  No signing certificate found: ad hoc signature."
  echo "      macOS will ask for its permissions again after every update."
  echo "      To avoid it: ./scripts/make-signing-cert.sh (once)."
  SIGN="-"
fi
[[ "$SIGN" != "-" ]] && echo "   $SIGN"
SIGN_FLAGS=(--force --sign "$SIGN" --options runtime)
# A Developer ID signature carries a secure timestamp, which notarization requires.
[[ "$SIGN" == "Developer ID Application: "* ]] && SIGN_FLAGS+=(--timestamp)
# Hardened runtime (no injected libraries, no debugger, no DYLD_ variables) on everything:
# notarization requires it. yt-dlp, a packaged Python that loads the libraries it unpacks at run
# time, gets one exception (Resources/yt-dlp.entitlements). Inner parts first, then the app. The
# keychain asks at most once per call, and never again once Always Allow has been chosen.
# Sparkle's own programs, inner ones first (as its documentation says: no --deep).
SPARKLE="$STAGE/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign "${SIGN_FLAGS[@]}" "$SPARKLE/XPCServices/Installer.xpc"
codesign "${SIGN_FLAGS[@]}" --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
codesign "${SIGN_FLAGS[@]}" "$SPARKLE/Autoupdate" "$SPARKLE/Updater.app"
codesign "${SIGN_FLAGS[@]}" "$STAGE/Contents/Frameworks/Sparkle.framework"
YTDLP_SIGN=()
OTHER_SIGN=()
for item in "${TO_SIGN[@]}"; do
  if [[ "$(basename "$item")" == "yt-dlp" ]]; then YTDLP_SIGN+=("$item"); else OTHER_SIGN+=("$item"); fi
done
[[ ${#YTDLP_SIGN[@]} -gt 0 ]] && codesign "${SIGN_FLAGS[@]}" --entitlements Resources/yt-dlp.entitlements "${YTDLP_SIGN[@]}"
codesign "${SIGN_FLAGS[@]}" "${OTHER_SIGN[@]}" "$STAGE"

if [[ "$INSTALL" == "0" ]]; then
  echo "✓ Kanif $VERSION ($BUILD) assembled in $STAGE (not installed)."
  exit 0
fi

echo "→ Installing in $DEST"
# Fingerprint of every app icon (Kanif and its tool apps), to know whether they changed.
icons_fingerprint() { [[ -d "$1" ]] && find "$1" -name 'AppIcon*.icns' | sort | while read -r f; do echo "$f $(md5 -q "$f")"; done | md5 -q || echo none; }
OLD_ICONS="$(icons_fingerprint "$DEST")"
pkill -x "$EXECUTABLE" 2>/dev/null && sleep 0.5 || true # Kanif and its tool apps
rm -rf "$DEST"
ditto "$STAGE" "$DEST"
[[ -d "$OLD_DEST" ]] && rm -rf "$OLD_DEST" && echo "   Old copy removed from ~/Applications."
if [[ "$OLD_ICONS" != "$(icons_fingerprint "$DEST")" ]]; then
  # The Dock keeps its own copy of app icons, in a cache it reads again as it restarts: re-register
  # the apps, empty that cache (the Dock rebuilds it at once) and restart it so it shows the new ones.
  LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  "$LSREGISTER" -f -R "$DEST" 2>/dev/null || true
  sleep 1 # let macOS take the new icons in before the Dock reads them again
  rm -f "$(getconf DARWIN_USER_CACHE_DIR)com.apple.dock.iconcache"
  killall Dock 2>/dev/null || true
  echo "   Icons changed: Dock refreshed."
fi
open "$DEST"
echo "✓ Kanif $VERSION ($BUILD) installed and running."
