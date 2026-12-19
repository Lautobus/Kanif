#!/bin/zsh
# Gets the tools Kanif carries inside the app, so it depends on nothing installed on the Mac:
#   - yt-dlp: official standalone macOS build from github.com/yt-dlp, SHA-256 checked;
#   - gallery-dl: official standalone macOS build from github.com/gdl-org/builds, SHA-256 pinned;
#   - ffmpeg + ffprobe: compiled here from the official source (ffmpeg.org), using only Apple's
#     frameworks (VideoToolbox, AudioToolbox) and system libraries, with LAME (MP3) compiled in;
#     both programs share one set of libraries (vendor/Frameworks).
# Results go to vendor/bin and vendor/Frameworks (reused by build.sh). FORCE=1 refreshes every
# tool, FORCE="ffmpeg" (or "yt-dlp", "gallery-dl", several separated by spaces) only the ones named.
#   YTDLP_TAG=2026.11.20 FFMPEG_VERSION=9.0.3 ./scripts/fetch-tools.sh
set -euo pipefail
cd "$(dirname "$0")/.."

FFMPEG_VERSION="${FFMPEG_VERSION:-9.0.3}"
# LAME, the MP3 encoder: official release tarball from SourceForge (lame.sourceforge.io). Its SHA-256
# is pinned here, cross-checked with SourceForge's own MD5, Debian's archive and Homebrew's formula.
# Another LAME_VERSION needs its own LAME_SHA256.
LAME_VERSION="${LAME_VERSION:-3.100}"
LAME_SHA256="${LAME_SHA256:-ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e}"
# gallery-dl's stable releases come with executables for Windows and Linux only; its macOS build
# (arm64) comes from the project's own daily builds. The one of 2026.12.05 was made from the
# commit tagged v1.32.22 (its release notes name it). GitHub shows each file's SHA-256 on the
# release page: another GALLERYDL_TAG needs its own GALLERYDL_SHA256.
GALLERYDL_TAG="${GALLERYDL_TAG:-2026.12.05}"
GALLERYDL_SHA256="${GALLERYDL_SHA256:-32b99963731f1f38059be60bb99fa0af17fc49af90624be00757c40acce5a78b}"

VENDOR="$PWD/vendor"
BIN="$VENDOR/bin"
mkdir -p "$BIN" "$VENDOR/downloads"

# True when FORCE asks to refresh this tool (FORCE=1: every tool).
refresh() { [[ "${FORCE:-}" == 1 || " ${FORCE:-} " == *" $1 "* ]]; }

# Fails unless the file's SHA-256 is the expected one.
check_sha256() {
  local file="$1" expected="$2" name="$3"
  local actual="$(shasum -a 256 "$file" | cut -d' ' -f1)"
  if [[ -z "$expected" || "$expected" != "$actual" ]]; then
    echo "✗ $name's SHA-256 checksum does not match: file rejected." >&2
    exit 1
  fi
}

# ---------- yt-dlp ----------
if [[ ! -x "$BIN/yt-dlp" ]] || refresh yt-dlp; then
  TAG="${YTDLP_TAG:-$(curl -fsI https://github.com/yt-dlp/yt-dlp/releases/latest | awk -F/ 'tolower($1) ~ /^location:/ {print $NF}' | tr -d '\r\n')}"
  echo "→ yt-dlp $TAG"
  BASE="https://github.com/yt-dlp/yt-dlp/releases/download/$TAG"
  curl -fL --progress-bar -o "$VENDOR/downloads/yt-dlp_macos" "$BASE/yt-dlp_macos"
  curl -fsL -o "$VENDOR/downloads/SHA2-256SUMS" "$BASE/SHA2-256SUMS"
  check_sha256 "$VENDOR/downloads/yt-dlp_macos" "$(grep ' yt-dlp_macos$' "$VENDOR/downloads/SHA2-256SUMS" | cut -d' ' -f1)" yt-dlp
  install -m 755 "$VENDOR/downloads/yt-dlp_macos" "$BIN/yt-dlp"
  echo "$TAG" > "$BIN/yt-dlp.version"
  echo "✓ yt-dlp $TAG (checksum verified)"
fi

# ---------- gallery-dl ----------
if [[ ! -x "$BIN/gallery-dl" ]] || refresh gallery-dl; then
  echo "→ gallery-dl (build $GALLERYDL_TAG)"
  curl -fL --progress-bar -o "$VENDOR/downloads/gallery-dl_macos" \
    "https://github.com/gdl-org/builds/releases/download/$GALLERYDL_TAG/gallery-dl_macos"
  check_sha256 "$VENDOR/downloads/gallery-dl_macos" "$GALLERYDL_SHA256" gallery-dl
  install -m 755 "$VENDOR/downloads/gallery-dl_macos" "$BIN/gallery-dl"
  # What it says of itself ("1.32.22:2026.12.05": version, then build date). No configuration file.
  "$BIN/gallery-dl" --config-ignore --version > "$BIN/gallery-dl.version"
  echo "✓ gallery-dl $(< "$BIN/gallery-dl.version") (checksum verified)"
fi

# ---------- ffmpeg (with LAME) ----------
# ffmpeg and ffprobe share one set of libraries (libavcodec…), in vendor/Frameworks: beside
# vendor/bin, as Contents/Frameworks is beside Contents/MacOS in the app, where build.sh copies them.
# Built as static programs, each carried its own copy of every codec (21 MB).
LIBS="$VENDOR/Frameworks"
ffmpeg_libraries=("$LIBS"/libavcodec.*.dylib(N))
if [[ ! -x "$BIN/ffmpeg" || ! -x "$BIN/ffprobe" ]] || (( ! ${#ffmpeg_libraries} )) || refresh ffmpeg; then
  # Clean environment: nothing from Homebrew, Anaconda… can leak into the builds.
  CLEAN=(env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$HOME")

  # LAME first, as a static library only (no lame command, no MP3 decoder: ffmpeg has its own).
  LAME_PREFIX="$VENDOR/lame-$LAME_VERSION-install"
  if [[ ! -f "$LAME_PREFIX/lib/libmp3lame.a" ]] || refresh ffmpeg; then
    echo "→ LAME $LAME_VERSION (compiling)"
    LAME_SRC="$VENDOR/src/lame-$LAME_VERSION"
    if [[ ! -d "$LAME_SRC" ]]; then
      curl -fL --progress-bar -o "$VENDOR/downloads/lame-$LAME_VERSION.tar.gz" \
        "https://downloads.sourceforge.net/project/lame/lame/$LAME_VERSION/lame-$LAME_VERSION.tar.gz"
      check_sha256 "$VENDOR/downloads/lame-$LAME_VERSION.tar.gz" "$LAME_SHA256" LAME
      mkdir -p "$VENDOR/src"
      tar -xzf "$VENDOR/downloads/lame-$LAME_VERSION.tar.gz" -C "$VENDOR/src"
    fi
    (
      cd "$LAME_SRC"
      "${CLEAN[@]}" ./configure \
          --enable-static --disable-shared \
          --disable-frontend --disable-decoder --disable-gtktest \
          --disable-dependency-tracking \
          CC=clang CFLAGS="-O2 -mmacosx-version-min=14.0" LDFLAGS="-mmacosx-version-min=14.0" \
          > "$VENDOR/lame-configure.log"
      "${CLEAN[@]}" make -j"$(sysctl -n hw.ncpu)" > "$VENDOR/lame-make.log" 2>&1
    )
    # No `make install`: libtool cannot install into a path with a space ("Lautobus App").
    # ffmpeg needs only these two files.
    rm -rf "$LAME_PREFIX"
    install -d "$LAME_PREFIX/lib" "$LAME_PREFIX/include/lame"
    install -m 644 "$LAME_SRC/libmp3lame/.libs/libmp3lame.a" "$LAME_PREFIX/lib/"
    install -m 644 "$LAME_SRC/include/lame.h" "$LAME_PREFIX/include/lame/"
  fi

  echo "→ ffmpeg $FFMPEG_VERSION (compiling)"
  SRC="$VENDOR/src/ffmpeg-$FFMPEG_VERSION"
  if [[ ! -d "$SRC" ]]; then
    curl -fL --progress-bar -o "$VENDOR/downloads/ffmpeg-$FFMPEG_VERSION.tar.xz" \
      "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
    mkdir -p "$VENDOR/src"
    tar -xf "$VENDOR/downloads/ffmpeg-$FFMPEG_VERSION.tar.xz" -C "$VENDOR/src"
  fi
  PREFIX="$VENDOR/ffmpeg-$FFMPEG_VERSION-install"
  # LAME's headers and library, from ffmpeg's source folder (vendor/src/ffmpeg-…): a relative
  # path, because configure cannot carry the space in this folder's absolute path ("Lautobus App").
  LAME_FROM_SRC="../../lame-$LAME_VERSION-install"
  (
    cd "$SRC"
    # A source folder built before (static, or another version of the options) starts clean.
    [[ -f Makefile ]] && "${CLEAN[@]}" make distclean > /dev/null 2>&1 || true
    # LGPL only: no --enable-gpl, no --enable-nonfree. LAME (libmp3lame) is LGPL too, and goes
    # inside libavcodec. Each library is named by where it will be: Contents/Frameworks, next to
    # Contents/MacOS where ffmpeg and ffprobe are.
    "${CLEAN[@]}" ./configure --prefix="$PREFIX" --cc=clang \
        --enable-shared --disable-static \
        --install-name-dir='@executable_path/../Frameworks' \
        --disable-autodetect \
        --enable-videotoolbox --enable-audiotoolbox \
        --enable-zlib --enable-bzlib \
        --enable-libmp3lame \
        --disable-doc --disable-ffplay --disable-debug \
        --extra-cflags="-mmacosx-version-min=14.0 -I$LAME_FROM_SRC/include" \
        --extra-ldflags="-mmacosx-version-min=14.0 -L$LAME_FROM_SRC/lib" \
        > "$VENDOR/ffmpeg-configure.log"
    "${CLEAN[@]}" make -j"$(sysctl -n hw.ncpu)" > "$VENDOR/ffmpeg-make.log" 2>&1
    "${CLEAN[@]}" make install > /dev/null 2>&1
  )
  install -m 755 "$PREFIX/bin/ffmpeg" "$BIN/ffmpeg"
  install -m 755 "$PREFIX/bin/ffprobe" "$BIN/ffprobe"
  # Each library once, under the name ffmpeg asks for (libavcodec.62.dylib), not its links.
  rm -rf "$LIBS"
  install -d "$LIBS"
  for library in "$PREFIX"/lib/*.dylib; do
    [[ -L "$library" ]] && continue
    install -m 644 "$library" "$LIBS/$(basename "$(otool -D "$library" | tail -n 1)")"
  done
  echo "$FFMPEG_VERSION" > "$BIN/ffmpeg.version"
  # Only system libraries, Apple frameworks and ffmpeg's own libraries beside the app's programs
  # are allowed (LAME is inside libavcodec, not beside it).
  for file in "$BIN/ffmpeg" "$BIN/ffprobe" "$LIBS"/*.dylib; do
    if otool -L "$file" | tail -n +2 | grep -vE '^\s*(/usr/lib/|/System/Library/|@executable_path/\.\./Frameworks/lib(av|sw)[a-z]+\.[0-9]+\.dylib )'; then
      echo "✗ $(basename "$file") depends on an outside library (see above)." >&2
      exit 1
    fi
  done
  echo "✓ ffmpeg $FFMPEG_VERSION with LAME $LAME_VERSION, $(ls "$LIBS" | wc -l | tr -d ' ') shared libraries (Apple frameworks only)"
fi
