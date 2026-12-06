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

## Tool apps

The tools that need a window (Download Video, Convert Video, Convert Image) are small apps inside `Kanif.app/Contents/Helpers`: a Dock icon, ⌘Tab, menus, like any app. Their settings are in their window, like the panel's: the gear or Settings… (⌘,) replaces the list with the settings; the gear, ⌘, or a new file brings the list back. They run the same executable as Kanif, which reads the `KanifTool` key of their Info.plist. To add a tool app:

1. its entry in `ToolApps.names` (`ToolApps.swift`) and in `TOOL_APPS` (`build.sh`);
2. its SwiftUI scene (`App`) in `ToolApps.swift`, wired into `Entry` (`App.swift`);
3. its tool in `ToolCatalog`, which calls `ToolApps.launch`. Its Dock icon is drawn from its tile;
4. the file types it accepts in `document_types` (`build.sh`), for drops on its icon.

**Drop on the Dock icon** (keep the tool in the Dock): with the tool closed, it works in the background without a window, shows the progress and the number of files left on its icon ("!" on failure), then quits on its own. With the tool open, the files join its list and you stay in the app you dragged them from. A click on the icon shows the window.

**Drop on the menu bar icon**: the panel setting "Drop Files on the Menu Bar Icon", off by default. Videos go to Convert Video, images to Convert Image, links to Download Video, with the same behavior as a drop on the Dock (`MenuBarDrop.swift`).

## Color Picker window

The eyedropper opens a window that belongs to Kanif itself (not a tool app), to keep a single permission: Kanif's loupe freezes the screen with the Screen Recording permission. Same base as the other tools (see DESIGN.md): Codes, Harmonies, Tones, Contrast and History tabs (View menu, ⌘1…⌘5), settings through the gear (⌘,), ↩ or a click on the color band to pick again. A click on a row or a swatch copies; right-click for another format. While the window is open, Kanif becomes a regular app (Dock, ⌘Tab, Kanif / Edit / View / Window menus); it goes back to a menu bar app when the window closes. ⌘Q and the Dock's Quit only close the window; Kanif quits only from the panel (or at logout).

To check the window without copying anything or touching the history: `.build/release/Kanif --demo-color "#3A7BD5" tones [dark]` (views: codes, harmonies, tones, contrast, history, settings).

To check a window without a screenshot (so without permission), add `--snapshot-window window.png [--dark]`. The window draws off screen into the PNG, title bar included, then the app quits. This works for the tool apps too: `.build/release/Kanif --tool convert-image --snapshot-window convert.png`; their settings with `--settings` at the end (earlier, macOS would take the PNG's path for a file to open).

## Kanif's settings

In the panel itself, like the Color Picker: the gear (or Kanif › Settings…, ⌘,) replaces the tiles with a settings page; a tab or the gear brings the tiles back. General settings first: open at login, clicks in recordings, drop on the menu bar icon, the Screen Recording permission. Then "Tools in the panel" ("Show All"): a switch per category (all its tools at once), then one per tool. "Quit Kanif" is in the status line. A category with no visible tool loses its tab in the panel. Right-click on a tile: "Hide" or "Choose Tools…". Hidden tool ids are in the `hiddenTools` preference.

To check: `.build/release/Kanif --settings [tools]` opens the panel on its settings (`--snapshot-window settings.png` for a picture); the panel itself: `--show-panel --snapshot-window panel.png`.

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
| `Capture.swift` | Pictures and videos through `screencapture`, with macOS's own thumbnail |
| `ZoneSelector.swift` | Two-click area selection, with loupe and crosshair; eyedropper |
| `ColorPicker.swift` | The Color Picker window: codes, harmonies, tones, contrast, history, settings; Kanif's menus |
| `RecordingHUD.swift` | The floating capsule with the Stop button while recording |
| `ToastHUD.swift` | The small confirmation under the menu bar (text copied…) |
| `SystemTools.swift` | Stay awake, hidden files, display sleep |
| `VideoDownloader.swift` | Video downloads (yt-dlp): window, settings in the window |
| `VideoConverter.swift` | Video conversion (ffmpeg): window; the filming location is removed |
| `ImageConverter.swift` | Image conversion (macOS's ImageIO: HEIC, JPEG, PNG, TIFF): window; GPS position and place names (IPTC) are removed |
| `ToolApps.swift` | Tool apps (Dock): launching, drops on the icon, background work |
| `KanifUI.swift` | The windows' base: colors, springs, modules (head band, lists, job rows, empty state…), switching pages and fitting the window's height (`PageSwap`, `WindowFit`), progress in the Dock |
| `ToolUI.swift` | Modules of the file tools: body with drop, output folder, settings in the window (gear, ⌘,) |
| `MenuBarDrop.swift` | Dropping files on the menu bar icon (a setting, off by default) |
| `BundledTools.swift` | Access to the bundled tools, reading their output line by line |

## Permissions

Only one: **Screen Recording** for "Kanif" (System Settings › Privacy & Security). For macOS to keep it from one update to the next, the app must be signed with the same certificate every time: the Developer ID certificate, or for a personal build the one `./scripts/make-signing-cert.sh` creates once in the login keychain. After a change of certificate (to Developer ID, for instance), macOS asks for the permission once more.

## Security

A security review in December 2026 led to these choices, still in the code:

- **Links**: only http(s) addresses with a host reach yt-dlp (`VideoDownloader.isWebLink`), wherever they come from (field, clipboard, .webloc, text file, playlist). The link always comes after `--`, and every call to yt-dlp starts with `--ignore-config --no-plugin-dirs` (`BundledTools.ytDlpSafety`): no configuration file or plugin can interfere.
- **Developer aids** (`--snapshot-window`, `--tool`, `--open`, `--settings`, `--demo-…`, `--download`, `--convert`, `-key value`): read only when the executable runs outside an app (`.build/release/Kanif`). The installed Kanif and its tool apps ignore them (`DeveloperAids`), so no other program can drive them or borrow their Screen Recording permission.
- **Signing**: hardened runtime (no injected libraries, no `DYLD_` variables) for Kanif, its tool apps, ffmpeg and ffprobe. Not for yt-dlp, a packaged Python that loads the libraries it unpacks.
- **Output files**: a name already taken, symbolic link included (even a broken one), moves to the next number. Convert Video refuses files that are only lists of other files (concat, playlists, image sequences), recognized by their content, and ffmpeg reads a file only with the format ffprobe found in it (`-format_whitelist`). Convert Image removes the GPS position and the place names in clear (IPTC city, region, country); Convert Video removes the filming location (`location` tags).
