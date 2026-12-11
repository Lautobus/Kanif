# Developing Kanif

A macOS menu bar app in Swift and SwiftUI, built with Swift Package Manager (no Xcode project). One click on its icon opens the panel: a **Recent** tab, then one tab per category.

## Build and update

```bash
./build.sh
```

Compiles, signs, installs in `/Applications/Kanif.app` and relaunches the app. The version number is in the `VERSION` file.

## Install on another Mac

```bash
./scripts/make-dmg.sh
```

Creates `dist/Kanif-<version>.dmg`: open it and drag Kanif onto Applications. The .dmg holds a "Read Before Installing" file with the steps. Requires Apple silicon and macOS 14 or later.

When the keychain holds a Developer ID Application certificate, `build.sh` signs with it and `make-dmg.sh` has the app and the .dmg notarized by Apple, then staples the tickets to them: macOS opens Kanif without any warning, even offline. Without that certificate the .dmg isn't notarized, and macOS blocks the app the first time (System Settings › Privacy & Security › "Open Anyway").

### Notarize

Once per Mac:

1. The certificate: Xcode › Settings › Accounts, add the Apple ID of the Apple Developer Program, select the team, Manage Certificates…, then + › Developer ID Application. If Xcode refuses, make it at developer.apple.com › Certificates from a request made in Keychain Access (Certificate Assistant › Request a Certificate from a Certificate Authority, saved to disk), then import the downloaded .cer into the login keychain (`security import developerID_application.cer -k ~/Library/Keychains/login.keychain-db`; a double-click may aim at System Roots and fail). If `security find-identity -v -p codesigning` still lists nothing, Apple's intermediate certificate is missing: import "Developer ID - G2" from apple.com/certificateauthority the same way.
2. A password for the notary service: account.apple.com › Sign-In and Security › App-Specific Passwords.
3. In Terminal, save both in the keychain under the profile `kanif-notary` (the password is asked for, never typed on the command line):

```bash
xcrun notarytool store-credentials kanif-notary --apple-id <Apple ID> --team-id <Team ID>
```

The Team ID is the 10 characters in parentheses in the certificate's name (`security find-identity -v -p codesigning`). Then `./scripts/make-dmg.sh` notarizes on its own: a few minutes per submission, the app first, then the .dmg. `NOTARIZE=0` skips it.

Notarization requires the hardened runtime on every executable. yt-dlp, a packaged Python that loads the libraries it unpacks at run time, needs one exception to it: `Resources/yt-dlp.entitlements`.

## Updates and releases

Kanif updates itself with [Sparkle](https://sparkle-project.org) (`Sources/Kanif/Updates.swift`). Once a day it reads **https://kanif.tools/appcast.xml**, the list of versions that `scripts/release.sh` writes into the site (`site/public/appcast.xml`). A newer version shows as a dot on the menu bar icon and an "Update to …" button left of the gear, never as a window in the middle of work. A click opens Sparkle's window with the release notes, then Install and Relaunch. Whether the daily check or Check Now found it, the dot and the button stay until the version is installed or skipped: Later keeps them. Any check, Check Now included, starts the 24 hours again, so a published version reaches a copy up to a day after that copy's last check. Nothing installs without that click. The settings have the daily check (on by default) and Check Now. Only Kanif checks; the tool apps run the same executable but never start the updater.

### The update key (once)

Every update is signed with a private EdDSA key. Each Kanif carries the public half (`Resources/sparkle-public-key`, which `build.sh` writes into Info.plist) and refuses any file not signed with the private one. Without that file, a build doesn't check for updates.

1. After a first `./build.sh` (Swift Package Manager downloads Sparkle and its tools), create the key:

   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys
   ```

   The private key goes into the login keychain ("Private key for signing Sparkle updates"). The command prints the public key: save it alone in `Resources/sparkle-public-key` and commit that file.
2. **Back up the private key.** `generate_keys -x sparkle-private-key` writes it to a file: keep it in a password manager, then delete the file. Lost, no update can reach the copies already installed: everyone would have to download Kanif again by hand. On another Mac: `generate_keys -f sparkle-private-key`.
3. Never commit the private key.

### Publish a version

1. Put the new number in `VERSION`.
2. Write what's new in `releases/<version>.md`, in Markdown, for the people who use Kanif. That file is the one source: Kanif's update window shows it, the GitHub release reuses it, and later the site.
3. On `main`:

   ```bash
   ./scripts/release.sh
   ```

It works in two steps, with a question between them:

- **Prepare.** It builds and notarizes the .dmg (`make-dmg.sh`), signs it with the update key, and writes the .dmg's size, signature and checksum at the top of the notes. Then it writes the GitHub text (`build/github-notes.md`) and the list of versions (`site/public/appcast.xml`). Nothing leaves the Mac. Notarization takes from a few minutes to about 40.
- **Publish**, after "Publish Kanif x.y.z? [y/N]". It publishes the version and the .dmg on GitHub. Only once the .dmg is online does it push the list of versions. The site rebuilds (GitHub › Actions › Site) and, within a day, every Kanif shows the button.

The two steps also run apart: `./scripts/release.sh --prepare`, look at the notes, the GitHub text and the appcast, then `./scripts/release.sh --publish`. `--publish` publishes exactly what was prepared, without asking. It refuses if the .dmg changed in between. This is the way for a Claude session, which can't answer the question in the terminal (CLAUDE.md). `DRY_RUN=1` prepares without the checks for publishing. `scripts/releases.py` turns the notes into the appcast and the GitHub text.

Someone on 2.0.0 or 2.0.1 installs 2.1.0 or later by hand once: those versions have no updater.

### The address of the list

Every installed Kanif has `https://kanif.tools/appcast.xml` written in it (`SUFeedURL` in `Resources/Info.plist`). Moving the site to another host only means changing the DNS of kanif.tools at OVH: nothing changes in Kanif. To change the address itself, first publish a version that carries the new one, and keep the old address served for a few months, for the copies not yet updated.

### Try an update on this Mac

To see the whole path (the button, the window, the install) without publishing anything:

1. A throwaway key pair (a 32-byte seed, base64, in a file; its public half, base64, apart). Python's `cryptography` makes one in a few lines.
2. An "old" copy: `SPARKLE_PUBLIC_KEY=<test public key> SPARKLE_FEED_URL=http://localhost:8765/appcast.xml INSTALL=0 ./build.sh`, then copy `build/Kanif.app` to a temporary folder. Add `NSAppTransportSecurity › NSAllowsLocalNetworking = YES` to its Info.plist (macOS refuses plain http otherwise) and sign it again (`codesign --force --sign "Developer ID Application: …" --options runtime --timestamp`). Its `CFBundleVersion` must be lower than the new one's: lower it the same way if both are built in the same minute.
3. A "new" version: raise `VERSION`, write its notes, put the test public key in `Resources/sparkle-public-key`, then `DRY_RUN=1 NOTARIZE=0 SPARKLE_KEY_FILE=<test private key> SPARKLE_PUBLIC_KEY=… SPARKLE_FEED_URL=… ./scripts/release.sh`.
4. Serve `site/public/appcast.xml` (its enclosure pointing to `http://localhost:8765/Kanif-<version>.dmg`) and the .dmg from one folder: `python3 -m http.server 8765 --bind localhost`.
5. Make a check due, then open the old copy: `defaults write com.lautobus.kanif SUHasLaunchedBefore -bool true; defaults write com.lautobus.kanif SULastCheckTime -date "2026-01-01 00:00:00 +0000"`. The dot and the button appear within seconds.
6. Afterwards, put everything back: `VERSION`, the test notes, `Resources/sparkle-public-key`, `site/public/appcast.xml`, and the `SU…` preferences of `com.lautobus.kanif` (`defaults delete`).

## Tool apps

The tools that need a window (Download Video, Convert Video, Convert Image) are small apps inside `Kanif.app/Contents/Helpers`: a Dock icon, ⌘Tab, menus, like any app. Their settings are in their window, like the panel's: the gear or Settings… (⌘,) replaces the list with the settings; the gear, ⌘, or a new file brings the list back. They run the same executable as Kanif, which reads the `KanifTool` key of their Info.plist. To add a tool app:

1. its entry in `ToolApps.names` (`ToolApps.swift`) and in `TOOL_APPS` (`build.sh`);
2. its SwiftUI scene (`App`) in `ToolApps.swift`, wired into `Entry` (`App.swift`);
3. its tool in `ToolCatalog`, which calls `ToolApps.launch`. Its Dock icon is drawn from its tile;
4. the file types it accepts in `document_types` (`build.sh`), for drops on its icon.

**Drop on the Dock icon** (keep the tool in the Dock): with the tool closed, it works in the background without a window, shows the progress and the number of files left on its icon ("!" on failure), then quits on its own. With the tool open, the files join its list and you stay in the app you dragged them from. A click on the icon shows the window.

**Drop on the menu bar icon**: the panel setting "Drop Files on the Menu Bar Icon", off by default. Videos go to Convert Video, images to Convert Image, links to Download Video, with the same behavior as a drop on the Dock (`MenuBarDrop.swift`).

**Download Video, per video**: every video starts at once with a choice (the settings, or the last choice made on a row: "Start with"). Every subtitle the video offers comes in its file (fetched while the video downloads); each video's row shows menus for the quality, the audio tracks and the subtitle shown when it opens (English by default, a setting; QuickTime itself follows the Mac's language), before, during or after the download; the videos of a playlist are described one after the other ahead of their turn, so theirs show too. After it, a change writes the file again without downloading it again: ffmpeg copies the picture and sound (no re-encoding), adds or removes audio languages and subtitles; only what is missing comes from the site (the picture for another quality, an added language). Each video keeps its subtitles (every track, fetched after the video) and what its file holds in `~/Library/Application Support/Kanif/Download Video`, with the list, until "Clear finished". Standard, SDH and forced subtitles stay apart even where the site files them under one code (Arte), and so do audio variants: original, audio description, clear dialogue (Arte names them in its format ids, YouTube in its notes). A download that stops (cancel, failure, new quality) removes the pieces it left. The steps are Foundation only (`DownloadOffer.swift`, `DownloadPipeline.swift`, `Shell.swift`), so they can be compiled with a small `main.swift` and run on real videos outside the app. Checked in December 2026 on Arte, YouTube, TED, Dailymotion; Vimeo described fine but its videos came DRM-protected or behind a sign-in for yt-dlp.

To check the window during or after real work: `.build/release/Kanif --tool download-video --download <link> --snapshot-window w.png --snapshot-delay 60`, then `--change '{"height":720,"audios":["en"],"subtitles":["fr"]}'` changes the first video of the list as its menus would. The dev build needs the bundled tools next to it: links from `.build/release/Contents/MacOS/` to `vendor/bin/yt-dlp`, `ffmpeg`, `ffprobe`. Add `--history-folder <path>` so its list and subtitles stay out of the installed tool's (Application Support).

## Color Picker window

The eyedropper opens a window that belongs to Kanif itself (not a tool app), to keep a single permission: Kanif's loupe freezes the screen with the Screen Recording permission. Same base as the other tools (see DESIGN.md): Codes, Harmonies, Tones, Contrast and History tabs (View menu, ⌘1…⌘5), settings through the gear (⌘,), ↩ or a click on the color band to pick again. A click on a row or a swatch copies; right-click for another format. While the window is open, Kanif becomes a regular app (Dock, ⌘Tab, Kanif / Edit / View / Window menus); it goes back to a menu bar app when the window closes. ⌘Q and the Dock's Quit only close the window; Kanif quits only from the panel (or at logout).

To check the window without copying anything or touching the history: `.build/release/Kanif --demo-color "#3A7BD5" tones [dark]` (views: codes, harmonies, tones, contrast, history, settings).

To check a window without a screenshot (so without permission), add `--snapshot-window window.png [--dark]`. The window draws off screen into the PNG, title bar included, then the app quits. This works for the tool apps too: `.build/release/Kanif --tool convert-image --snapshot-window convert.png`; their settings with `--settings` at the end (earlier, macOS would take the PNG's path for a file to open).

## Kanif's settings

In the panel itself, like the Color Picker: the gear (or Kanif › Settings…, ⌘,) replaces the tiles with a settings page, and the tabs leave with them; the gear brings the tiles back. General settings first: open at login, clicks in recordings, drop on the menu bar icon, the Screen Recording permission. Then "Group tools by category" (`onePage` preference, off: every tool on a single page, no tabs). Then "Tools in the panel" ("Show All"): a switch per category (all its tools at once), then one per tool. "Quit Kanif" is in the status line. A category with no visible tool loses its tab in the panel. Right-click on a tile: "Hide" or "Choose Tools…". Hidden tool ids are in the `hiddenTools` preference.

To check: `.build/release/Kanif --settings [tools]` opens the panel on its settings (`--snapshot-window settings.png` for a picture); the panel itself: `--show-panel --snapshot-window panel.png`. To watch the gear's transition, `--demo-gear` presses the gear every 2 s (with `--show-panel`, `--demo-color` or `--tool <id>`).

## Window rules

See **[DESIGN.md](DESIGN.md)**: the shared base of the windows (width, gray head, white body, margins, colors, motion) and the modules to combine for a new tool (`KanifUI.swift`, `ToolUI.swift`).

## Bundled tools

Kanif depends on nothing installed on the Mac. It carries in `Contents/MacOS`:

- **yt-dlp** (video downloads): the official build from github.com/yt-dlp, SHA-256 checked. Kanif runs it from `~/Library/Application Support/Kanif`, so it can be updated from the settings without touching the app.
- **ffmpeg / ffprobe** (muxing and conversion): compiled from the official source at ffmpeg.org, with Apple's frameworks only (VideoToolbox hardware encoders).

`./scripts/fetch-tools.sh` prepares them in `vendor/bin` (called by `build.sh`; does nothing if they are already there). To renew them: `FORCE=1 ./scripts/fetch-tools.sh`, optionally with `YTDLP_TAG=…` or `FFMPEG_VERSION=…`. Their licenses: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Adding a tool

1. Add an entry in `Sources/Kanif/Tools.swift` (`ToolCatalog.all`): id, name (which says what the tool does: no subgroups inside the tabs), icon, category, help, action.
2. Put its code in `Capture.swift`, `SystemTools.swift` or a new file.
3. Icon (`IconSpec`, in `ToolIcon.swift`): always the same dark tile, a steel pictogram in the center and a small touch of the category's color, only where it means something (paperclip, steam, zzz, the eyedropper's drop…). The dot in the corner says what happens, always the same size: plain for video, with an arrow for what is done to a video. Pictograms are drawn in code in `ToolPictogram.swift`, never with an SF Symbol: their license forbids them in app icons, and the tool apps take their Dock icon from these tiles.
4. A new category (a new tab): add a case to `ToolCategory`, with its color. Red (Capture), yellow (Pick), turquoise (Media) and green (System) are taken; orange, blue and magenta are kept in `KanifColor`. This color also gives the tile's anthracite a slight cast (the same dose for every color).
5. `./build.sh`

To check the icons without opening the panel: `.build/release/Kanif --snapshot icons.png` (light and dark side by side).

To check the selector (area, window, loupe) without opening it: `.build/release/Kanif --snapshot-selection <folder> [--background picture.png]` draws each of its states into a PNG.

## Files

| File | Role |
|---|---|
| `App.swift` | Startup, menu bar icon, panel |
| `ToolsPanel.swift` | The panel's interface (head, tabs, tiles, status line) |
| `Settings.swift` | Kanif's settings in the panel: general, tools shown |
| `ToolboxModel.swift` | State: recent tools, settings, hidden tools, recording in progress |
| `Tools.swift` | The tools and their categories |
| `ToolIcon.swift` | The tools' tile (colors, corner dot), Dock icons of the tool apps |
| `ToolPictogram.swift` | The tools' pictograms, drawn in code (no SF Symbol) |
| `KanifGlyph.swift` | Kanif's knife: menu bar icon and app icon |
| `Capture.swift` | The capture tools: areas from the frozen screen (the screen's own pixels and colour profile, the same file as ⇧⌘4); windows, screens and videos through `screencapture`, with macOS's own thumbnail |
| `ZoneSelector.swift` | The one selector for areas, windows and pixels, on the frozen screen: loupe and crosshair, an area to adjust (handles, move, click inside); `--snapshot-selection` draws its states |
| `ScrollCapture.swift` | Scrolling Capture: scrolls the chosen window (its scroll bar through Accessibility, or the wheel), takes its pictures (ScreenCaptureKit), asks every few screens (a macOS alert that doesn't block), puts the window back where it was; its capsule and preview, which `--snapshot-scroll-hud` draws. Its rules are written in `Kanif-atelier/capture-defilante/conception.md`, beside the repository |
| `ScrollStitcher.swift` | Joins a scrolling capture's pictures into one: where each picture goes (fingerprinted cells that vote), fixed bars, pinned boxes (cookie banners), side panels, columns that move their own way (a minimap) |
| `ScreenshotUI.swift` | Kanif's own pictures to macOS's floating thumbnail (its undocumented service, as Parallels Toolbox does; Kanif saves the file itself if macOS doesn't take it), or to the clipboard |
| `ColorPicker.swift` | The Color Picker window: codes, harmonies, tones, contrast, history, settings; Kanif's menus |
| `RecordingHUD.swift` | The floating capsule with the Stop button while recording |
| `ToastHUD.swift` | The small confirmation under the menu bar (text copied…) |
| `SystemTools.swift` | Stay awake, hidden files, display sleep |
| `VideoDownloader.swift` | Video downloads (yt-dlp): window, menus per video, settings in the window, the list kept |
| `DownloadOffer.swift` | What a video offers (qualities, audio languages, subtitles), what goes into its file, the yt-dlp and ffmpeg arguments |
| `DownloadPipeline.swift` | The download steps: describe, download, change the file afterwards; the list kept between launches |
| `SignIns.swift` | Download Video's sign-in window and the sessions it keeps, per site |
| `Shell.swift` | Running command-line tools, line by line if needed |
| `VideoConverter.swift` | Video conversion (ffmpeg): window; the filming location is removed |
| `ImageConverter.swift` | Image conversion (macOS's ImageIO: HEIC, JPEG, PNG, TIFF): window; GPS position and place names (IPTC) are removed |
| `ToolApps.swift` | Tool apps (Dock): launching, drops on the icon, background work |
| `KanifUI.swift` | The windows' base: colors, springs, modules (head band, lists, job rows, empty state…), switching pages and fitting the window's height (`PageSwap`, `WindowFit`), progress in the Dock |
| `ToolUI.swift` | Modules of the file tools: body with drop, output folder, settings in the window (gear, ⌘,) |
| `MenuBarDrop.swift` | Dropping files on the menu bar icon (a setting, off by default) |
| `BundledTools.swift` | Access to the bundled tools, reading their output line by line |

## Permissions

**Screen Recording** for "Kanif" (System Settings › Privacy & Security), to capture. **Accessibility**, for Scrolling Capture only: to find the part of a window that scrolls and scroll it by itself; macOS asks the first time, and without it you scroll and the pictures follow. For macOS to keep them from one update to the next, the app must be signed with the same certificate every time: the Developer ID certificate, or for a personal build the one `./scripts/make-signing-cert.sh` creates once in the login keychain. After a change of certificate (to Developer ID, for instance), macOS asks for the permissions once more.

## Security

A security review in December 2026 led to these choices, still in the code:

- **Links**: only http(s) addresses with a host reach yt-dlp (`VideoDownloader.isWebLink`), wherever they come from (field, clipboard, .webloc, text file, playlist). The link always comes after `--`, and every call to yt-dlp starts with `--ignore-config --no-plugin-dirs` (`BundledTools.ytDlpSafety`): no configuration file or plugin can interfere.
- **Sign-ins** (Download Video): a video that needs an account offers « Sign In to <site>… », a window of Download Video on the video's page (`SignIns.swift`). Its sessions live in Download Video's own web storage (`WKWebsiteDataStore(forIdentifier:)`), never a browser's. yt-dlp gets only the cookies of the video's site, in a file only the user can read, written for one call and removed after it. Sites are listed in the settings with « Sign Out ».
- **Developer aids** (`--snapshot-window`, `--snapshot-delay`, `--tool`, `--open`, `--settings`, `--demo-…`, `--download`, `--change`, `--history-folder`, `--convert`, `-key value`): read only when the executable runs outside an app (`.build/release/Kanif`). The installed Kanif and its tool apps ignore them (`DeveloperAids`), so no other program can drive them or borrow their Screen Recording permission.
- **Signing**: hardened runtime (no injected libraries, no `DYLD_` variables) for Kanif, its tool apps, ffmpeg and ffprobe. Not for yt-dlp, a packaged Python that loads the libraries it unpacks.
- **Output files**: a name already taken, symbolic link included (even a broken one), moves to the next number. Convert Video refuses files that are only lists of other files (concat, playlists, image sequences), recognized by their content, and ffmpeg reads a file only with the format ffprobe found in it (`-format_whitelist`). Convert Image removes the GPS position and the place names in clear (IPTC city, region, country); Convert Video removes the filming location (`location` tags).
