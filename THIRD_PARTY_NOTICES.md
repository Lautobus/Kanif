# Third-party notices

Kanif's own code is under the MIT License (see [LICENSE](LICENSE)). The app built by `./build.sh`, and the `.dmg` on the Releases page, also carry the programs below. FFmpeg (with LAME inside it), yt-dlp and gallery-dl are separate programs that Kanif runs; Sparkle is a framework Kanif links to. Their code is not part of this repository.

## FFmpeg (ffmpeg, ffprobe)

- **License:** GNU Lesser General Public License, version 2.1 or later (LGPL-2.1-or-later).
- **Source:** https://ffmpeg.org/download.html. `scripts/fetch-tools.sh` downloads the official release tarball (version in `FFMPEG_VERSION`) from ffmpeg.org and compiles it unmodified.
- **Build:** as shared libraries (`libavcodec`, `libavformat`, `libavfilter`, `libavdevice`, `libavutil`, `libswscale`, `libswresample`) in the app's `Contents/Frameworks`, used by the `ffmpeg` and `ffprobe` programs, with Apple's frameworks only (VideoToolbox, AudioToolbox, zlib, bzip2) and LAME for MP3 (below). It is configured without `--enable-gpl` and without `--enable-nonfree`, so the result stays under the LGPL. The exact `configure` line is in `scripts/fetch-tools.sh`.

FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project.

## LAME (MP3 encoder, inside ffmpeg)

- **License:** GNU Library General Public License, version 2 or later (LGPL-2.0-or-later). Copyright the LAME Project and its authors (Mark Taylor, Takehiro Tominaga, Robert Hegemann, Gabriel Bouvigne, Alexander Leidinger…).
- **Source:** https://lame.sourceforge.io. `scripts/fetch-tools.sh` downloads the official release tarball from SourceForge (version in `LAME_VERSION`, 3.100), checks it against a SHA-256 written in the script, and compiles it unmodified.
- **Build:** the library only (`libmp3lame.a`): no `lame` command, no MP3 decoder. ffmpeg links it in with `--enable-libmp3lame`, which keeps ffmpeg under the LGPL. Everything needed to rebuild ffmpeg with another LAME is public: the two official sources and `scripts/fetch-tools.sh`.

Kanif uses LAME to encode MP3 (https://lame.sourceforge.io).

## yt-dlp

- **License:** The Unlicense (public domain), https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE.
- **Source:** https://github.com/yt-dlp/yt-dlp. `scripts/fetch-tools.sh` downloads the official standalone macOS build (`yt-dlp_macos`) and checks it against the release's `SHA2-256SUMS`.
- The standalone build bundles a Python interpreter and libraries, each under its own license; yt-dlp lists them in https://github.com/yt-dlp/yt-dlp/blob/master/THIRD_PARTY_LICENSES.txt.

## gallery-dl

- **License:** GNU General Public License, version 2 (GPL-2.0-only). Copyright 2014-2026 Mike Fährmann. Its LICENSE file is "GNU GENERAL PUBLIC LICENSE, Version 2, June 1991", and each source file says it may be redistributed and modified "under the terms of the GNU General Public License version 2 as published by the Free Software Foundation".
- **What Kanif carries:** gallery-dl 1.32.22, as the project's standalone macOS build (`gallery-dl_macos`) of 5 December 2026: https://github.com/gdl-org/builds/releases/tag/2026.12.05. It was made by the project's own workflow (`.github/workflows/executables.yml`, PyInstaller) from the commit tagged v1.32.22. `scripts/fetch-tools.sh` downloads it and checks it against a SHA-256 written in the script. Kanif runs it unmodified, as a separate program, like ffmpeg: it is not linked to Kanif's code.
- **Source:** gallery-dl moved its development to https://codeberg.org/mikf/gallery-dl. The source of the version carried: https://codeberg.org/mikf/gallery-dl/src/tag/v1.32.22 (commit fcc8fb3118f5ffd80f39fd33df5e4c5b4669ce3f), and its release tarball on PyPI, https://pypi.org/project/gallery-dl/1.32.22/ (`gallery_dl-1.32.22.tar.gz`, SHA-256 4f5aa4ce08a192783bae93c97107faf93541a39b5780a979ea6a2e4793f4bc91).
- The standalone build bundles a Python interpreter and libraries (requests, yt-dlp, PySocks, PyYAML, truststore…), each under its own license.

## Sparkle (updates)

- **License:** MIT License, Copyright (c) 2006-2013 Andy Matuschak and the Sparkle contributors. Its LICENSE file also lists the licenses of the code it includes (bsdiff, ed25519…).
- **Source:** https://github.com/sparkle-project/Sparkle. Swift Package Manager downloads the official release (version pinned in `Package.swift`); `build.sh` puts `Sparkle.framework` in `Kanif.app/Contents/Frameworks`, unmodified.

## Website (`site/`)

The website's components come from these MIT-licensed libraries, installed with the shadcn CLI:

- **Fluid Functionalism**, Copyright (c) 2026 Micka Touillaud, MIT License: https://github.com/mickadesign/fluid-functionalism
- **Magic UI**, Copyright (c) Magic UI, MIT License: https://github.com/magicuidesign/magicui

Other dependencies are listed in `site/package.json`, each under its own license.
