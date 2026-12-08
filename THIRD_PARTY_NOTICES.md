# Third-party notices

Kanif's own code is under the MIT License (see [LICENSE](LICENSE)). The app built by `./build.sh`, and the `.dmg` on the Releases page, also carry the programs below. FFmpeg and yt-dlp are separate programs that Kanif runs; Sparkle is a framework Kanif links to. Their code is not part of this repository.

## FFmpeg (ffmpeg, ffprobe)

- **License:** GNU Lesser General Public License, version 2.1 or later (LGPL-2.1-or-later).
- **Source:** https://ffmpeg.org/download.html. `scripts/fetch-tools.sh` downloads the official release tarball (version in `FFMPEG_VERSION`) from ffmpeg.org and compiles it unmodified.
- **Build:** static, with Apple's frameworks only (VideoToolbox, AudioToolbox, zlib, bzip2). It is configured without `--enable-gpl` and without `--enable-nonfree`, so the result stays under the LGPL. The exact `configure` line is in `scripts/fetch-tools.sh`.

FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project.

## yt-dlp

- **License:** The Unlicense (public domain), https://github.com/yt-dlp/yt-dlp/blob/master/LICENSE.
- **Source:** https://github.com/yt-dlp/yt-dlp. `scripts/fetch-tools.sh` downloads the official standalone macOS build (`yt-dlp_macos`) and checks it against the release's `SHA2-256SUMS`.
- The standalone build bundles a Python interpreter and libraries, each under its own license; yt-dlp lists them in https://github.com/yt-dlp/yt-dlp/blob/master/THIRD_PARTY_LICENSES.txt.

## Sparkle (updates)

- **License:** MIT License, Copyright (c) 2006-2013 Andy Matuschak and the Sparkle contributors. Its LICENSE file also lists the licenses of the code it includes (bsdiff, ed25519…).
- **Source:** https://github.com/sparkle-project/Sparkle. Swift Package Manager downloads the official release (version pinned in `Package.swift`); `build.sh` puts `Sparkle.framework` in `Kanif.app/Contents/Frameworks`, unmodified.

## Website (`site/`)

The website's components come from these MIT-licensed libraries, installed with the shadcn CLI:

- **Fluid Functionalism**, Copyright (c) 2026 Micka Touillaud, MIT License: https://github.com/mickadesign/fluid-functionalism
- **Magic UI**, Copyright (c) Magic UI, MIT License: https://github.com/magicuidesign/magicui

Other dependencies are listed in `site/package.json`, each under its own license.
