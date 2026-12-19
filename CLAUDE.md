# Kanif: notes for Claude sessions

Kanif is a menu bar toolbox for macOS, in Swift with Swift Package Manager (no Xcode project). README.md says what it is. DEVELOPMENT.md says how it's built, signed, notarized and published, and how its parts fit together. The website (kanif.tools) has its own site/README.md and site/DESIGN.md. Read the section you need before changing how Kanif is built or released.

## Publishing a version

Kanif updates itself (Sparkle). A published version reaches every installed copy within a day, so:

- Publish only when the user has asked for it in this conversation, for this version. Committing, pushing to `main` and publishing are separate decisions.
- Follow DEVELOPMENT.md, "Updates and releases". In short: the number in `VERSION` and what's new in `releases/<version>.md`, written for the people who use Kanif. Then, from `main` (the main checkout, not a worktree):
  1. `./scripts/release.sh --prepare`. It builds, notarizes, signs the update and prepares the notes, `build/github-notes.md` and `site/public/appcast.xml`. Nothing leaves the Mac. Notarization can take 40 minutes, so run it in the background.
  2. Show the user what will go out: what's new, the version, the .dmg's size, that the appcast's signature is the one in the notes, the FFmpeg and LAME source tarballs attached beside the .dmg, and the yt-dlp inside (the latest, taken by the prepare step).
  3. Once the user agrees: `./scripts/release.sh --publish`. It publishes exactly what was prepared, GitHub first, then kanif.tools.
  4. Check that the release is on GitHub and that https://kanif.tools/appcast.xml offers the version.
- yt-dlp runs from inside the app and changes only with Kanif. When GitHub opens an issue « yt-dlp x is out » (`.github/workflows/yt-dlp.yml`), tell the user: publishing a version is how Kanif's downloads get it.
- Never run plain `./scripts/release.sh` from a session: its "Publish? [y/N]" question needs a real terminal.
- The update key's private half lives only in the login keychain, plus a backup the user keeps. Never export it to the repository or print it. Its public half is `Resources/sparkle-public-key`.
- Never move or rename https://kanif.tools/appcast.xml: every installed Kanif reads that address.
