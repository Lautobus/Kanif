# Third-party notices

Kanif's own code is under the MIT License (see [LICENSE](LICENSE)). The app built by `./build.sh`, and the `.dmg` on the Releases page, also carry the programs below. FFmpeg (with LAME inside it), Python and the yt-dlp and gallery-dl it runs are separate programs that Kanif runs; Sparkle is a framework Kanif links to. Their code is not part of this repository.

## FFmpeg (ffmpeg, ffprobe)

- **License:** GNU Lesser General Public License, version 2.1 or later (LGPL-2.1-or-later).
- **Source:** https://ffmpeg.org/download.html. `scripts/fetch-tools.sh` downloads the official release tarball (version in `FFMPEG_VERSION`) from ffmpeg.org and compiles it unmodified. That tarball is attached to every Kanif release on GitHub, next to the .dmg (`scripts/release.sh`).
- **Build:** as shared libraries (`libavcodec`, `libavformat`, `libavfilter`, `libavdevice`, `libavutil`, `libswscale`, `libswresample`) in the app's `Contents/Frameworks`, used by the `ffmpeg` and `ffprobe` programs, with Apple's frameworks only (VideoToolbox, AudioToolbox, zlib, bzip2) and LAME for MP3 (below). It is configured without `--enable-gpl` and without `--enable-nonfree`, so the result stays under the LGPL. The exact `configure` line is in `scripts/fetch-tools.sh`.

FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project.

## LAME (MP3 encoder, inside ffmpeg)

- **License:** GNU Library General Public License, version 2 or later (LGPL-2.0-or-later). Copyright the LAME Project and its authors (Mark Taylor, Takehiro Tominaga, Robert Hegemann, Gabriel Bouvigne, Alexander Leidinger…).
- **Source:** https://lame.sourceforge.io. `scripts/fetch-tools.sh` downloads the official release tarball from SourceForge (version in `LAME_VERSION`, 3.100), checks it against a SHA-256 written in the script, and compiles it unmodified. That tarball is attached to every Kanif release on GitHub, next to the .dmg.
- **Build:** the library only (`libmp3lame.a`): no `lame` command, no MP3 decoder. ffmpeg links it in with `--enable-libmp3lame`, which keeps ffmpeg under the LGPL. Everything needed to rebuild ffmpeg with another LAME is public: the two official sources and `scripts/fetch-tools.sh`.

Kanif uses LAME to encode MP3 (https://lame.sourceforge.io).

## yt-dlp

- **License:** The Unlicense (public domain), https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE.
- **Source:** https://github.com/yt-dlp/yt-dlp. `scripts/fetch-tools.sh` downloads the official zip (`yt-dlp`, with yt-dlp-ejs inside, also under the Unlicense, whose `lib.min.js` bundles astring, MIT, and meriyah, ISC, their notices inside it) and checks it against the release's `SHA2-256SUMS`. Kanif runs it, unmodified, with the Python below.

## gallery-dl

- **License:** GNU General Public License, version 2 (GPL-2.0-only). Copyright 2014-2026 Mike Fährmann. Its LICENSE file is "GNU GENERAL PUBLIC LICENSE, Version 2, June 1991", and each source file says it may be redistributed and modified "under the terms of the GNU General Public License version 2 as published by the Free Software Foundation".
- **What Kanif carries:** gallery-dl 1.32.22, its official wheel from PyPI (`gallery_dl-1.32.22-py3-none-any.whl`, SHA-256 in `scripts/python-packages.txt`), installed unmodified as a package of the Python below, compiled to bytecode. Its LICENSE file travels with it (`gallery_dl-1.32.22.dist-info`), and so does its complete source code: the release tarball from PyPI, unmodified, in the app at `Contents/Resources/python/sources/gallery_dl-1.32.22.tar.gz` (SHA-256 in `scripts/fetch-tools.sh`). Kanif runs it as a separate program, like ffmpeg: it is not linked to Kanif's code.
- **Source:** gallery-dl moved its development to https://codeberg.org/mikf/gallery-dl. The source of the version carried: https://codeberg.org/mikf/gallery-dl/src/tag/v1.32.22 (commit fcc8fb3118f5ffd80f39fd33df5e4c5b4669ce3f), and its release tarball on PyPI, https://pypi.org/project/gallery-dl/1.32.22/ (`gallery_dl-1.32.22.tar.gz`, SHA-256 4f5aa4ce08a192783bae93c97107faf93541a39b5780a979ea6a2e4793f4bc91).

## Python (for yt-dlp and gallery-dl)

- **License:** Python Software Foundation License Version 2 (PSF-2.0); its LICENSE.txt is in the app at `Contents/Resources/python/lib/python3.14/LICENSE.txt`.
- **Built into it:** Python's binaries carry OpenSSL 3 (Apache-2.0), libffi (MIT), bzip2 (bzip2-1.0.6), liblzma (0BSD), zstd (BSD-3-Clause), Expat (MIT), SQLite (public domain) and mpdecimal (BSD-2-Clause); zlib and libedit are macOS's own. curl_cffi's native module carries curl-impersonate (MIT), curl (curl license), BoringSSL (Apache-2.0 and OpenSSL/ISC terms), nghttp2, ngtcp2, nghttp3 and c-ares (MIT), zstd and brotli. Their license texts, with every package's and CPython's notices for the software it incorporates (Mersenne Twister, SipHash, dtoa, mimalloc…), are in the app at `Contents/Resources/python/THIRD_PARTY_LICENSES.txt` (`Resources/python-licenses.txt` here, made by `scripts/python-licenses.py` from yt-dlp's own THIRD_PARTY_LICENSES.txt, whose builds carry the same libraries, and CPython's `Doc/license.rst`).
- **What Kanif carries:** CPython 3.14, as built by the python-build-standalone project (https://github.com/astral-sh/python-build-standalone, release and SHA-256 pinned in `scripts/fetch-tools.sh`), unmodified but trimmed: modules neither tool uses removed (Tcl/Tk, IDLE, pip…), every module compiled to bytecode, the standard library zipped.
- **Packages** (from PyPI, unmodified, each wheel's version and SHA-256 in `scripts/python-packages.txt`; each one's license file travels with it in its `.dist-info` folder):
  - brotli: MIT
  - certifi: Mozilla Public License 2.0 (MPL-2.0)
  - cffi: MIT-0
  - charset-normalizer: MIT
  - curl_cffi: MIT
  - idna: BSD-3-Clause
  - pycparser: BSD-3-Clause
  - pycryptodomex: BSD and public domain
  - requests: Apache-2.0
  - urllib3: MIT
  - websockets: BSD-3-Clause
  - gallery-dl: GPL-2.0-only (above)

## Sparkle (updates)

- **License:** MIT License, Copyright (c) 2006-2013 Andy Matuschak and the Sparkle contributors. Its LICENSE file also lists the licenses of the code it includes (bsdiff, ed25519…).
- **Source:** https://github.com/sparkle-project/Sparkle. Swift Package Manager downloads the official release (version pinned in `Package.swift`); `build.sh` puts `Sparkle.framework` in `Kanif.app/Contents/Frameworks`, unmodified.

## Website (`site/`)

The website's components come from these MIT-licensed libraries, installed with the shadcn CLI:

- **Fluid Functionalism**, Copyright (c) 2026 Micka Touillaud, MIT License: https://github.com/mickadesign/fluid-functionalism
- **Magic UI**, Copyright (c) Magic UI, MIT License: https://github.com/magicuidesign/magicui

Other dependencies are listed in `site/package.json`, each under its own license.
