#!/bin/zsh
# Gets the video tools Kanif carries inside the app, so it depends on nothing installed on the Mac:
#   - yt-dlp: official standalone macOS build from github.com/yt-dlp, SHA-256 checked;
#   - ffmpeg + ffprobe: compiled here from the official source (ffmpeg.org), using only Apple's
#     frameworks (VideoToolbox, AudioToolbox) and system libraries.
# Results go to vendor/bin (reused by build.sh). Run again with FORCE=1 to refresh.
#   YTDLP_TAG=2026.11.20 FFMPEG_VERSION=9.0.3 ./scripts/fetch-tools.sh
set -euo pipefail
cd "$(dirname "$0")/.."

FFMPEG_VERSION="${FFMPEG_VERSION:-9.0.3}"
VENDOR="$PWD/vendor"
BIN="$VENDOR/bin"
mkdir -p "$BIN" "$VENDOR/downloads"

# ---------- yt-dlp ----------
if [[ ! -x "$BIN/yt-dlp" || -n "${FORCE:-}" ]]; then
  TAG="${YTDLP_TAG:-$(curl -fsI https://github.com/yt-dlp/yt-dlp/releases/latest | awk -F/ 'tolower($1) ~ /^location:/ {print $NF}' | tr -d '\r\n')}"
  echo "→ yt-dlp $TAG"
  BASE="https://github.com/yt-dlp/yt-dlp/releases/download/$TAG"
  curl -fL --progress-bar -o "$VENDOR/downloads/yt-dlp_macos" "$BASE/yt-dlp_macos"
  curl -fsL -o "$VENDOR/downloads/SHA2-256SUMS" "$BASE/SHA2-256SUMS"
  expected="$(grep ' yt-dlp_macos$' "$VENDOR/downloads/SHA2-256SUMS" | cut -d' ' -f1)"
  actual="$(shasum -a 256 "$VENDOR/downloads/yt-dlp_macos" | cut -d' ' -f1)"
  if [[ -z "$expected" || "$expected" != "$actual" ]]; then
    echo "✗ yt-dlp's SHA-256 checksum does not match: file rejected." >&2
    exit 1
  fi
  install -m 755 "$VENDOR/downloads/yt-dlp_macos" "$BIN/yt-dlp"
  echo "$TAG" > "$BIN/yt-dlp.version"
  echo "✓ yt-dlp $TAG (checksum verified)"
fi

# ---------- ffmpeg ----------
if [[ ! -x "$BIN/ffmpeg" || ! -x "$BIN/ffprobe" || -n "${FORCE:-}" ]]; then
  echo "→ ffmpeg $FFMPEG_VERSION (compiling)"
  SRC="$VENDOR/src/ffmpeg-$FFMPEG_VERSION"
  if [[ ! -d "$SRC" ]]; then
    curl -fL --progress-bar -o "$VENDOR/downloads/ffmpeg-$FFMPEG_VERSION.tar.xz" \
      "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
    mkdir -p "$VENDOR/src"
    tar -xf "$VENDOR/downloads/ffmpeg-$FFMPEG_VERSION.tar.xz" -C "$VENDOR/src"
  fi
  PREFIX="$VENDOR/ffmpeg-$FFMPEG_VERSION-install"
  (
    cd "$SRC"
    # Clean environment: nothing from Homebrew, Anaconda… can leak into the build.
    env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$HOME" \
      ./configure --prefix="$PREFIX" --cc=clang \
        --enable-static --disable-shared \
        --disable-autodetect \
        --enable-videotoolbox --enable-audiotoolbox \
        --enable-zlib --enable-bzlib \
        --disable-doc --disable-ffplay --disable-debug \
        --extra-cflags="-mmacosx-version-min=14.0" --extra-ldflags="-mmacosx-version-min=14.0" \
        > "$VENDOR/ffmpeg-configure.log"
    env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$HOME" make -j"$(sysctl -n hw.ncpu)" > "$VENDOR/ffmpeg-make.log" 2>&1
    env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$HOME" make install > /dev/null 2>&1
  )
  install -m 755 "$PREFIX/bin/ffmpeg" "$BIN/ffmpeg"
  install -m 755 "$PREFIX/bin/ffprobe" "$BIN/ffprobe"
  echo "$FFMPEG_VERSION" > "$BIN/ffmpeg.version"
  # Only system libraries and Apple frameworks are allowed.
  if otool -L "$BIN/ffmpeg" | tail -n +2 | grep -vE '^\s*(/usr/lib/|/System/Library/)'; then
    echo "✗ ffmpeg depends on an outside library (see above)." >&2
    exit 1
  fi
  echo "✓ ffmpeg $FFMPEG_VERSION (Apple frameworks only)"
fi
