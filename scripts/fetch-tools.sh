#!/bin/zsh
# Gets the tools Kanif carries inside the app, so it depends on nothing installed on the Mac:
#   - Python: one CPython (python-build-standalone, Apple Silicon), SHA-256 pinned, for yt-dlp and
#     gallery-dl, with the packages in scripts/python-packages.txt (each wheel's SHA-256 pinned);
#   - yt-dlp: its official zip from github.com/yt-dlp, SHA-256 checked, run by that Python;
#   - gallery-dl: a package of that Python (official wheel from PyPI);
#   - ffmpeg + ffprobe: compiled here from the official source (ffmpeg.org), using only Apple's
#     frameworks (VideoToolbox, AudioToolbox) and system libraries, with LAME (MP3) compiled in;
#     both programs share one set of libraries (vendor/Frameworks).
# Results go to vendor/python, vendor/bin and vendor/Frameworks (reused by build.sh). FORCE=1
# refreshes every tool, FORCE="ffmpeg" (or "python", "yt-dlp", several separated by spaces) only
# the ones named.
#   YTDLP_TAG=2026.11.20 FFMPEG_VERSION=9.0.3 ./scripts/fetch-tools.sh
set -euo pipefail
cd "$(dirname "$0")/.."

FFMPEG_VERSION="${FFMPEG_VERSION:-9.0.3}"
# FFmpeg's source tarball from ffmpeg.org: its SHA-256 pinned here. 9.0.3's was checked on 2026-12-19
# against a fresh download from ffmpeg.org (no package manager carried 9.0.3: Homebrew, MacPorts and
# FreeBSD went from 9.0.2 to 9.1). For another FFMPEG_VERSION, its own FFMPEG_SHA256, cross-checked
# with Homebrew's formula or the release's signature (ffmpeg.org/download.html).
FFMPEG_SHA256="${FFMPEG_SHA256:-ca9648b3add91f598ae8fecdddc18d8e58adc210efff22fd14a3ed39664aa7da}"
# LAME, the MP3 encoder: official release tarball from SourceForge (lame.sourceforge.io). Its SHA-256
# is pinned here, cross-checked with SourceForge's own MD5, Debian's archive and Homebrew's formula.
# Another LAME_VERSION needs its own LAME_SHA256.
LAME_VERSION="${LAME_VERSION:-3.100}"
LAME_SHA256="${LAME_SHA256:-ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e}"
# Python: python-build-standalone's CPython for Apple Silicon, "install_only_stripped". Its SHA-256
# is in the release's SHA256SUMS: another PYTHON_VERSION or PYTHON_RELEASE needs its own PYTHON_SHA256.
PYTHON_VERSION="${PYTHON_VERSION:-3.14.11}"
PYTHON_RELEASE="${PYTHON_RELEASE:-20261215}"
PYTHON_SHA256="${PYTHON_SHA256:-31560ea435133f1f81691492e56a84471e618ce242a835eb87e24c79c57c993c}"
# gallery-dl is under the GPL: its source, the release tarball from PyPI (the version in
# python-packages.txt), travels with the app. Another version needs its own GALLERYDL_SOURCE_SHA256
# (PyPI shows it).
GALLERYDL_SOURCE_SHA256="${GALLERYDL_SOURCE_SHA256:-4f5aa4ce08a192783bae93c97107faf93541a39b5780a979ea6a2e4793f4bc91}"

VENDOR="$PWD/vendor"
BIN="$VENDOR/bin"
mkdir -p "$BIN" "$VENDOR/downloads"

# True when FORCE asks to refresh this tool (FORCE=1: every tool).
refresh() { [[ "${FORCE:-}" == 1 || " ${FORCE:-} " == *" $1 "* ]]; }

# Clean environment: nothing from Homebrew, Anaconda… can leak into the builds.
CLEAN=(env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$HOME")

# Fails unless the file's SHA-256 is the expected one.
check_sha256() {
  local file="$1" expected="$2" name="$3"
  local actual="$(shasum -a 256 "$file" | cut -d' ' -f1)"
  if [[ -z "$expected" || "$expected" != "$actual" ]]; then
    echo "✗ $name's SHA-256 checksum does not match: file rejected." >&2
    exit 1
  fi
}

# ---------- Python, for yt-dlp and gallery-dl ----------
# One Python for both: as standalone programs, each carried its own Python and unpacked it at every
# launch (8 s for yt-dlp, 4 s for gallery-dl). Kept small: no Tcl/Tk, IDLE, pip, headers or tests,
# Apple Silicon only, every module compiled ahead without its source, the standard library in one
# zip. Nothing is left for Python to write in the signed app (Kanif runs it with -B).
# Made in a staging folder, put in place only once it works, with a stamp of what it was made from
# (the Python's and the package list's SHA-256): an interrupted preparation, or a changed list, is
# made again, never reused as it is.
PYTHON="$VENDOR/python"
PYTHON_STAMP="$VENDOR/python.stamp"
python_made_from="$PYTHON_SHA256 $(shasum -a 256 scripts/python-packages.txt | cut -d' ' -f1) $GALLERYDL_SOURCE_SHA256"
if [[ ! -x "$PYTHON/bin/python3.14" || "$(cat "$PYTHON_STAMP" 2>/dev/null)" != "$python_made_from" ]] || refresh python; then
  echo "→ Python $PYTHON_VERSION ($PYTHON_RELEASE)"
  STAGING="$VENDOR/python-staging"
  ARCHIVE="cpython-$PYTHON_VERSION+$PYTHON_RELEASE-aarch64-apple-darwin-install_only_stripped.tar.gz"
  curl -fL --progress-bar -o "$VENDOR/downloads/$ARCHIVE" \
    "https://github.com/astral-sh/python-build-standalone/releases/download/$PYTHON_RELEASE/${ARCHIVE//+/%2B}"
  check_sha256 "$VENDOR/downloads/$ARCHIVE" "$PYTHON_SHA256" Python
  rm -rf "$STAGING" "$VENDOR/python-unpacked"
  mkdir -p "$VENDOR/python-unpacked"
  tar -xzf "$VENDOR/downloads/$ARCHIVE" -C "$VENDOR/python-unpacked"
  mv "$VENDOR/python-unpacked/python" "$STAGING"
  rmdir "$VENDOR/python-unpacked"
  PY=("${CLEAN[@]}" "$STAGING/bin/python3.14" -I)
  LIB="$STAGING/lib/python3.14"

  # The packages, each wheel checked against its SHA-256, then unpacked as it is: no installer runs.
  WHEELS="$VENDOR/downloads/wheels"
  rm -rf "$WHEELS"
  mkdir -p "$WHEELS"
  "${PY[@]}" -m pip download --quiet --disable-pip-version-check --no-deps --require-hashes \
      --only-binary :all: --platform macosx_14_0_arm64 --python-version 3.14 --implementation cp \
      --dest "$WHEELS" -r scripts/python-packages.txt
  rm -rf "$LIB/site-packages"
  mkdir -p "$LIB/site-packages"
  "${PY[@]}" -c 'import sys, zipfile; [zipfile.ZipFile(w).extractall(sys.argv[1]) for w in sys.argv[2:]]' \
      "$LIB/site-packages" "$WHEELS"/*.whl

  # gallery-dl's source (GPL), checked, in python/sources.
  GALLERYDL_VERSION="$(sed -n 's/^gallery-dl==\([^ ]*\) .*/\1/p' scripts/python-packages.txt)"
  curl -fsSL -o "$VENDOR/downloads/gallery_dl-$GALLERYDL_VERSION.tar.gz" \
    "https://files.pythonhosted.org/packages/source/g/gallery_dl/gallery_dl-$GALLERYDL_VERSION.tar.gz"
  check_sha256 "$VENDOR/downloads/gallery_dl-$GALLERYDL_VERSION.tar.gz" "$GALLERYDL_SOURCE_SHA256" "gallery-dl's source"
  install -d "$STAGING/sources"
  install -m 644 "$VENDOR/downloads/gallery_dl-$GALLERYDL_VERSION.tar.gz" "$STAGING/sources/"

  # What neither tool uses.
  find "$STAGING/bin" -mindepth 1 ! -name python3.14 -exec rm -rf {} +
  rm -rf "$STAGING"/{include,share}(N) "$STAGING"/lib/{itcl,tcl,tk,thread}*(N) \
      "$STAGING"/lib/{libpython3.14.dylib,libpython3.14.tbd.in,pkgconfig}(N) "$STAGING"/lib/libtcl*(N) \
      "$LIB"/{config-3.14-darwin,ensurepip,idlelib,pydoc_data,tkinter,turtle.py,turtledemo,venv}(N) \
      "$LIB"/lib-dynload/{_tkinter,_xxtestfuzz,xxsubtype,_curses,_curses_panel}.*.so(N) \
      "$LIB"/site-packages/Cryptodome/SelfTest(N) "$LIB"/site-packages/*.data(N)
  # Apple Silicon only, like Kanif: the Intel half of universal libraries goes.
  for file in "$STAGING"/**/*.(so|dylib)(N.); do
    if lipo -archs "$file" | grep -q x86_64; then
      lipo -thin arm64 "$file" -output "$file.arm64"
      mv "$file.arm64" "$file"
    fi
  done
  # Every module compiled ahead, without its source, then the standard library in one zip
  # (lib/python314.zip, on Python's path by default): 11 MB of files become 5.
  # Their file names as "python/lib/…", not this Mac's folders (they would be in the app).
  "${PY[@]}" -m compileall -q -b -j0 -s "$STAGING" -p python "$LIB" > /dev/null
  find "$LIB" -name '*.py' -delete
  find "$LIB" -name __pycache__ -type d -prune -exec rm -rf {} +
  # Kept as files: native modules, packages, the build's settings, and Python's license.
  KEPT=(lib-dynload site-packages _sysconfigdata__darwin_darwin.pyc _sysconfig_vars__darwin_darwin.json LICENSE.txt)
  ( cd "$LIB" && /usr/bin/zip -q -r -9 -X "$STAGING/lib/python314.zip" . -x 'lib-dynload/*' 'site-packages/*' \
      '_sysconfigdata__darwin_darwin.pyc' '_sysconfig_vars__darwin_darwin.json' 'LICENSE.txt' )
  for item in "$LIB"/*(N); do
    (( ${KEPT[(Ie)${item:t}]} )) || rm -rf "$item"
  done
  # Only system libraries and Apple frameworks are allowed.
  for file in "$STAGING"/bin/python3.14 "$STAGING"/**/*.(so|dylib)(N.); do
    if otool -L "$file" | tail -n +2 | grep -vE '^\s*(/usr/lib/|/System/Library/)'; then
      echo "✗ $(basename "$file") depends on an outside library (see above)." >&2
      exit 1
    fi
  done
  "${PY[@]}" -B -c 'import ssl, sqlite3, ctypes, curl_cffi, Cryptodome.Cipher.AES, brotli, websockets, requests, gallery_dl' \
    || { echo "✗ Python can't load its packages." >&2; exit 1; }
  if grep -rlqF --binary-files=binary "$VENDOR" "$STAGING"; then
    echo "✗ Python keeps this Mac's folder names in its files." >&2
    exit 1
  fi
  rm -rf "$PYTHON" "$PYTHON_STAMP"
  mv "$STAGING" "$PYTHON"
  echo "$python_made_from" > "$PYTHON_STAMP"
  echo "✓ Python $PYTHON_VERSION with $(ls "$WHEELS" | wc -l | tr -d ' ') packages, $(du -sh "$PYTHON" | cut -f1 | tr -d ' ')"
fi

# ---------- yt-dlp ----------
# Its official zip (yt-dlp's code with yt-dlp-ejs), run by the Python above. Kanif copies it to
# Application Support, where it updates itself (-U).
if [[ ! -f "$BIN/yt-dlp.zip" ]] || refresh yt-dlp; then
  TAG="${YTDLP_TAG:-$(curl -fsI https://github.com/yt-dlp/yt-dlp/releases/latest | awk -F/ 'tolower($1) ~ /^location:/ {print $NF}' | tr -d '\r\n')}"
  echo "→ yt-dlp $TAG"
  BASE="https://github.com/yt-dlp/yt-dlp/releases/download/$TAG"
  curl -fL --progress-bar -o "$VENDOR/downloads/yt-dlp" "$BASE/yt-dlp"
  curl -fsL -o "$VENDOR/downloads/SHA2-256SUMS" "$BASE/SHA2-256SUMS"
  check_sha256 "$VENDOR/downloads/yt-dlp" "$(grep ' yt-dlp$' "$VENDOR/downloads/SHA2-256SUMS" | cut -d' ' -f1)" yt-dlp
  install -m 644 "$VENDOR/downloads/yt-dlp" "$BIN/yt-dlp.zip"
  echo "$TAG" > "$BIN/yt-dlp.version"
  echo "✓ yt-dlp $TAG (checksum verified)"
fi

# ---------- ffmpeg (with LAME) ----------
# ffmpeg and ffprobe share one set of libraries (libavcodec…), in vendor/Frameworks: beside
# vendor/bin, as Contents/Frameworks is beside Contents/MacOS in the app, where build.sh copies them.
# Built as static programs, each carried its own copy of every codec (21 MB).
LIBS="$VENDOR/Frameworks"
ffmpeg_libraries=("$LIBS"/libavcodec.*.dylib(N))
# Made again when the versions asked for aren't the ones it was made from (ffmpeg.version and
# lame.version, written once it is made).
if [[ ! -x "$BIN/ffmpeg" || ! -x "$BIN/ffprobe" ]] || (( ! ${#ffmpeg_libraries} )) \
    || [[ "$(cat "$BIN/ffmpeg.version" 2>/dev/null)" != "$FFMPEG_VERSION" || "$(cat "$BIN/lame.version" 2>/dev/null)" != "$LAME_VERSION" ]] \
    || refresh ffmpeg; then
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
    check_sha256 "$VENDOR/downloads/ffmpeg-$FFMPEG_VERSION.tar.xz" "$FFMPEG_SHA256" FFmpeg
    mkdir -p "$VENDOR/src"
    tar -xf "$VENDOR/downloads/ffmpeg-$FFMPEG_VERSION.tar.xz" -C "$VENDOR/src"
  fi
  # Installed under a neutral prefix (/ffmpeg) inside this folder: ffmpeg writes its configure line
  # into every library, and this Mac's folders have no place in the app.
  PREFIX="$VENDOR/ffmpeg-$FFMPEG_VERSION-install"
  rm -rf "$PREFIX"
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
    "${CLEAN[@]}" ./configure --prefix=/ffmpeg --cc=clang \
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
    "${CLEAN[@]}" make install DESTDIR="$PREFIX" > /dev/null 2>&1
  )
  # The programs and their libraries are checked in a staging folder, then put in place together:
  # a failed check leaves the previous ones, never a mix.
  STAGING="$VENDOR/ffmpeg-staging"
  rm -rf "$STAGING"
  install -d "$STAGING/bin" "$STAGING/Frameworks"
  install -m 755 "$PREFIX/ffmpeg/bin/ffmpeg" "$PREFIX/ffmpeg/bin/ffprobe" "$STAGING/bin/"
  # Each library once, under the name ffmpeg asks for (libavcodec.<major>.dylib), not its links.
  for library in "$PREFIX"/ffmpeg/lib/*.dylib; do
    [[ -L "$library" ]] && continue
    install -m 644 "$library" "$STAGING/Frameworks/$(basename "$(otool -D "$library" | tail -n 1)")"
  done
  # Only system libraries, Apple frameworks and ffmpeg's own libraries beside the app's programs
  # are allowed (LAME is inside libavcodec, not beside it).
  for file in "$STAGING"/bin/* "$STAGING"/Frameworks/*.dylib; do
    if otool -L "$file" | tail -n +2 | grep -vE '^\s*(/usr/lib/|/System/Library/|@executable_path/\.\./Frameworks/lib(av|sw)[a-z]+\.[0-9]+\.dylib )'; then
      echo "✗ $(basename "$file") depends on an outside library (see above)." >&2
      exit 1
    fi
  done
  if grep -rlqF --binary-files=binary "$VENDOR" "$STAGING"; then
    echo "✗ ffmpeg keeps this Mac's folder names in its files." >&2
    exit 1
  fi
  rm -rf "$LIBS"
  mv "$STAGING/Frameworks" "$LIBS"
  mv -f "$STAGING/bin/ffmpeg" "$STAGING/bin/ffprobe" "$BIN/"
  rm -rf "$STAGING"
  echo "$FFMPEG_VERSION" > "$BIN/ffmpeg.version"
  echo "$LAME_VERSION" > "$BIN/lame.version" # release.sh attaches both sources to every version
  echo "✓ ffmpeg $FFMPEG_VERSION with LAME $LAME_VERSION, $(ls "$LIBS" | wc -l | tr -d ' ') shared libraries (Apple frameworks only)"
fi
