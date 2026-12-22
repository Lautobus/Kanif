# Developing Kanif

A macOS menu bar app in Swift and SwiftUI, built with Swift Package Manager (no Xcode project). One click on its icon opens the panel: one list of the tools switched on, in Kanif's order or the user's.

## Build and update

```bash
./build.sh
```

Compiles, signs, installs in `/Applications/Kanif.app` and relaunches the app. The version number is in the `VERSION` file.

## Tests

```bash
swift test
```

Runs Kanif's logic on files made for each test, in a folder of its own in the temporary folder, removed after it (`Tests/KanifTests/Scratch.swift`). A test never shows anything, asks for no permission, never reads the real lists, the browsers or the clipboard, never downloads and never goes through the Trash (what would go there is handed to the test instead). What they hold today: what a change of format may touch in a gallery (only the images Kanif put there), a cancelled conversion (ends cancelled, leaves nothing), what a stopped download removes (only its own pieces), pasted images (Kanif's copies, gone with their row), and Scrolling Capture's engine: Ruban's own checks on its test pages (continuous, slow, fixed bars, stop and back, skipped pictures, low area, panels side by side, text pages, the stream's buffers), each compared byte for byte, the size limit, the way back, the preview and its place, its row's choices (Ask, Copy, Save) and its bar clicked for real, in a window far from every screen. The Studio's (`ColorStudioTests`, `ColorStudioWindowTests`, `ColorStudioReviewTests`, `ReorderTests`, `PickColorTests`, `RowTabTests`): its document and every action, ⌘Z, the saved palettes in a scratch folder, its window clicked and dragged for real (`StudioTestSupport.swift` says where things are), its keys sent to the window; `KANIF_PICTURES=<folder> swift test` also draws a picture of each state there. A bug in that logic gets its test first, failing, then the fix.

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

Notarization requires the hardened runtime on every executable. Nothing in Kanif needs an exception to it: every library Python and ffmpeg load is in the app, signed with the same certificate.

## Updates and releases

Kanif updates itself with [Sparkle](https://sparkle-project.org) (`Sources/Kanif/Updates.swift`). Once a day it reads **https://kanif.tools/appcast.xml**, the list of versions that `scripts/release.sh` writes into the site (`site/public/appcast.xml`). A newer version shows as a dot on the menu bar icon and an "Update to …" button left of the gear, never as a window in the middle of work. A click opens Sparkle's window with the release notes, then Install and Relaunch. Whether the daily check or Check Now found it, the dot and the button stay until the version is installed or skipped: Later keeps them. Any check, Check Now included, starts the 24 hours again, so a published version reaches a copy up to a day after that copy's last check. Nothing installs without that click. The settings have the daily check (on by default) and Check Now.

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

- **Prepare.** It takes the latest yt-dlp (it runs from inside the app, so a new Kanif is how it changes), builds and notarizes the .dmg (`make-dmg.sh`), signs it with the update key, and writes the .dmg's size, signature and checksum at the top of the notes, with the yt-dlp it carries (`ytdlp`). Then it writes the GitHub text (`build/github-notes.md`) and the list of versions (`site/public/appcast.xml`). Nothing leaves the Mac. Notarization takes from a few minutes to about 40.
- **Publish**, after "Publish Kanif x.y.z? [y/N]". It publishes the version and the .dmg on GitHub, with the source tarballs of FFmpeg and LAME as compiled into it (the LGPL asks for them where the program is downloaded; the prepare step copies them into `dist/`). Only once the .dmg is online does it push the list of versions. The site rebuilds (GitHub › Actions › Site) and, within a day, every Kanif shows the button.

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

## Media tools

Convert Media and Download Media are two windows of Kanif (see "Kanif's own windows"), built on one engine and one window, so that a fix reaches both and every tab:

- **The engine** (`MediaWork.swift`): the tabs (`MediaKind`: Video, Sound, Image; a tab says what you get), the results as data (`MediaResult` and its formats and sizes, the sound formats shared by both tools), the one menu of a result (`ResultMenu`, the same in a tab's head and on each row), a piece of work (`MediaJob`, one subclass per kind of work), its queue (`MediaQueue`: order, how many at once, prepare, run, change after the fact, cancel, retry, remove, Clear finished), the list kept between launches (`MediaHistory`, in `~/Library/Application Support/Kanif/<tool>`) and where files go (`MediaFolder`). A tool's own options are variants of these, never an engine of its own.
- **The making of files** (`MediaEncoding.swift`): ffmpeg for videos, GIFs and sounds, ImageIO for images. Convert runs it on the files it is given; Download on what it fetched (a sound in the Sound tab's format, images as JPEG).
- **The window** (`MediaWindow.swift`): the tabs, how things come in (left) and the tab's result (right), the drop zone or the list, where files go. `MediaToolBase` holds what both tools share: the tab, the results of each tab, the kept list, the window (`KanifWindows`, the gear `GearToolbar`), ⌘V and ⌘, while it is in front, and the question before closing while work runs.
- **Convert Media** (`ConvertMedia.swift`): strictly by type. Video takes videos (MP4 H.264 or HEVC, MOV ProRes, GIF, or Sound only), Sound takes sounds and videos (MP3, M4A, WAV), Image takes images (JPEG, PNG, HEIC); a file of another kind is refused on its row, which says where it goes. Add Files…, a click on the empty zone, a drop, or ⌘V (files copied in the Finder; in Image, an image copied).
- **Download Media** (`DownloadMedia.swift`, `GalleryJob.swift`): links pasted (Paste Link, ⌘V, a click on the empty zone, which shows the link copied) or dropped. Video and Sound with yt-dlp, Image with gallery-dl (the images of a post or a board; its videos are left out, and its row says how many).

**Every row changes its result after the fact**, with the menu of its tab's head: before its turn it is simply what will come; while it works it starts over; once done it is made again, from the original (Convert) or with what is missing (Download), and the old file goes to the Trash once the new one is there. A change never touches the head's value. "Sound only" makes the Sound tab's format.

**Download, per video**: every video starts at once with the head's result and the settings (languages, subtitles). Every subtitle the video offers comes in its file (fetched while the video downloads); each video's row shows menus for its result (format and quality), the audio track and the subtitle shown when it opens (English by default, a setting; QuickTime itself follows the Mac's language), before, during or after the download; the videos of a playlist are looked at one after the other ahead of their turn, by the queue. After it, a change of quality or sound writes the file again without downloading it again: ffmpeg copies the picture and sound (no re-encoding), adds or removes audio languages and subtitles; only what is missing comes from the site. Each video keeps its subtitles and what its file holds in `~/Library/Application Support/Kanif/Download Media`, with the list, until "Clear finished". Standard, SDH and forced subtitles stay apart even where the site files them under one code (Arte), and so do audio variants: original, audio description, clear dialogue. A download that stops (cancel, failure, new quality) removes the pieces it left. The steps are Foundation only (`DownloadOffer.swift`, `DownloadPipeline.swift`, `Shell.swift`), so they can be compiled with a small `main.swift` and run on real videos outside the app. Checked in December 2026 on Arte, YouTube, TED, Dailymotion; Vimeo described fine but its videos came DRM-protected or behind a sign-in for yt-dlp.

To check them during or after real work: `.build/release/Kanif --tool download-media --tab sound --history-folder <path> --download <link> --snapshot-window w.png --snapshot-delay 60` (or `--tool convert-media --convert <file>`), and `--change '{"sound":{"_0":"m4a"}}'` changes the first job of the tab, once done, as its row's menu would. The dev build needs the bundled tools next to it: links from `.build/release/Contents/MacOS/` to `vendor/bin/ffmpeg` and `ffprobe`, from `.build/release/Contents/Frameworks` to `vendor/Frameworks` (ffmpeg's libraries), and from `.build/release/Contents/Resources/` to `vendor/python`, `vendor/bin/yt-dlp.zip` and `yt-dlp.version`. `--history-folder <path>` keeps its list out of the installed Kanif's, and `--support-folder <path>` its whole Application Support folder (yt-dlp's copy, the Media tools' work): without it, a development build shares the installed Kanif's.

## Kanif's own windows

Colors (the Studio), QR Code, Convert Media and Download Media belong to Kanif itself, each on one base (`KanifWindowOwner`) that only takes its content, one app with one icon in the Dock (the cube) and a single permission: the loupe and the selection freeze the screen with the Screen Recording permission. While one of them is open, Kanif becomes a regular app (Dock, ⌘Tab, Kanif / Edit / View / Window menus); it goes back to a menu bar app when the last one closes (`KanifWindows`). The cube carries the Media tools' work (`DockProgress`). ⌘Q and the Dock's Quit only close the windows; Kanif quits only from its settings (or at logout). It asks first if a recording is in progress; closing a Media window, quitting, or relaunching for an update while a download or a conversion runs asks too: Cancel, or stop it.

**Colors** (the Studio, `ColorWindow`): one document (`ColorDocument`) holds what one ⌘Z takes back: the palette (0 to 8 colors, lockable), the color chosen in it (✓), the loose color when none is, the background, where each color was found on the image, the saved palette on show. The palette strip is on top, 340 pt with the palette alone, 100 pt under a tool or the image; the tool row under it never moves; under it Color (the editor, the values, Scale … History), Adjust, Contrast (with Try a background), or the gradient. A large block is taken by its grip zone, alone at its top (`ReorderStrip(single:)`, `reorderHandle(_:grip: .zone(shown:))`); its tools (lock, shades, duplicate, trash) show in its middle under the pointer, a shut lock without it. Every action acts on the chosen color, or on the loose one when nothing is chosen; a pick never repaints a color it wasn't aimed at. Generate makes colors in OKLCH (`PaletteMaker`) on Coolors' model, measured on 66 of its palettes (2026-12-22): lightnesses spread over a range drawn for each palette (a fifth narrow, mostly towards the light end), each color as vivid as a share of the most its lightness and hue allow, drawn around the palette's own share, from gray to the most vivid, no new color closer to a color kept than 0.4 in OKLab shared among the colors kept, at most 0.20 (`PaletteMaker.room(keeping:)`; two new ones may be near twins), placed as a walk where each new color tends to resemble the one before it, never sorted dark to light; the hues follow the method beside Generate (`GenerateMethod`: Auto turns a few accents at random whatever is kept, as Coolors; Monochromatic, Analogous, Complementary, Split and Triadic keep to that harmony around the most colorful color kept, a choice of ours since Coolors' methods are Pro; `colorPicker.generateMethod`); + adds one more color by the same rule, everything else kept as if locked; what Generate, an image or a saved palette replaces goes to the history of compositions (`recent`, 12). Saved palettes are macOS's color lists (~/Library/Colors, `NSColorList`); New, a saved palette, an image or a pasted list ask « Replace the palette? » when its colors aren't saved; a list of more than eight opens as an unsaved copy of its first eight, and ⌘Z never brings back a saved palette whose file is gone. Kept between launches: the palette, its locks, the ✓, the saved palette's name and codes, the history of compositions (`colorPicker.*`). Colors…'s value in the panel is a setting of its own (`ColorWindow.row`, `colors.action`, see `RowTab`): Pick takes one color with the loupe and copies it, and that's all; Studio opens the Studio, and that's all. The Studio's Pick takes several colors in a row on the one selector (`ZoneSelector.pickColors`, its plate `PickPlate`), at the end of the palette, refused when it is full. Every eyedropper goes through one loupe (`ColorWindow.loupe`), which asks for the Screen Recording permission (`hasPermission`, set by AppDelegate); the Studio stays on the screen meanwhile, frozen with it, so that its own colors can be picked. The document is written to the settings a moment after it stops changing (`scheduleSave`), never on every frame of a drag. In the window, ↩ picks, the space bar generates, Delete removes the chosen color, ← → choose its neighbour, the keys of the digits row (or the keypad) lock or unlock colors 1 to 8 by their place, so that ⇧ isn't needed on an AZERTY keyboard, Esc closes the shades then goes back to the palette. Its window takes the first click (`KanifWindows.make(firstMouse:)`), so a click on a color acts while another app is in front. Right-click a color for another format, or to use it as Contrast's text or background.

**QR Code**: one tool, one window (`QRCodeWindow`), two tabs (`QRTab`); its row's value in the panel (`ToolValue.qrTab`, `QRCodeWindow.row`) is a setting of its own, which the tab on show never changes: with Read, a click on the row reads the screen at once; with Create, it opens the window on Create. Read: the area chosen on the frozen screen, or an image (Open Image… on the frozen screen's plate or in the window, a drop, ⌘V; `ImageFile`), read by Vision; one code per reading, the largest (`QRCode.read`); what it says is copied at once; nothing found, a message and everything stays as it was. Vision's first reading takes a second or two, so it is readied while the area is being chosen (`QRCode.getReady`). Only an http(s) address with a site gets an Open button, its whole address in sight; nothing opens by itself; nothing read is kept once the window closes. Create: a link or a text (Core Image), as a PNG (990 px) or an SVG (`QRCode.svg`: the modules as one path, four of margin), the format kept (`qrCode.format`) and followed by Copy, Save… and a drag; Copy in SVG puts the drawing, a PNG and its text (`Clipboard.copySVG`).

To check the windows without opening anything, add `--snapshot-window window.png` to one of these: the window draws off screen into the PNG, title bar included, then the app quits (no screenshot, so no permission):

- `.build/release/Kanif [--highlight zone] [--demo-update 2.7.0] --show-panel`
- `--demo-color "#3A7BD5" [palette|color|adjust|contrast|scale|tints|shades|tones|harmony|history|settings]`, with `--demo-image <file>` (an image's colors in the palette), `--demo-background "#FFF4DE"` (Contrast's background) or `--demo-sample "#3C66A4"` (a color tried)
- `--qr create "https://kanif.tools/"` (`--qr-format svg` for the SVG), `--qr read picture.png` (with `--snapshot-delay 4`: the first reading is slow), `--qr read` alone for the empty Read tab
- `--tool convert-media --tab sound --snapshot-window list.png --demo-list` (or `download-media`): `--demo-list` fills each tab with one job in each state, without doing anything; `--tab` opens on a tab without changing the row's value
- Kanif's settings: `--snapshot-window settings.png --settings general` (or `capture`, `tools`); a Media tool's: `--tool download-media --snapshot-window s.png --media-settings`, with `--page-general` just before `--media-settings` for Download's second tab

**The order of the words matters.** macOS reads launch arguments in pairs, `-name value`. A flag without a value (`--demo-list`, `--dark`, `--settings` alone, `--media-settings`, `--page-…`, `--show-panel`) takes the next word as its value, and a word left alone, such as the PNG's path, becomes a file to open, and nothing is drawn. So each value right after its flag, and the flags without a value last, after `--snapshot-window <file>`.

Without `--snapshot-window`, they open on screen.

A picture doesn't prove that a control works: test a button with a real click (`NSWindow.sendEvent`, the release posted first with `NSApp.postEvent`), not by calling its action. A value's menu follows the events as the app gets them: post them with `NSApp.postEvent`, with `KanifMenu.testArea` set (it keeps the menu off the screen and deaf to the user's own clicks). Cut the file choosers out of such a test (`runModal`): a click beside its target opens a real one on the user's screen. A drag the same way: the press, the moves (`leftMouseDragged`, a few milliseconds apart) and the release, posted in that order to the window off screen. In December 2026 the capture bar drew perfectly and ignored every click, because the view holding it swallowed them. Such a test is never the app in front: it can't lose the keyboard, and macOS sends it no click of another app. Say those yourself (`ClicksElsewhere.take`). On a real Mac, Kanif writes why its panel stayed or went against what one would expect: `/usr/bin/log show --last 1h --predicate 'subsystem == "com.lautobus.kanif"'`.

## Kanif's settings

A page of the panel (`PanelSettings.swift`), three tabs, from the panel's gear or Kanif › Settings… (⌘,), which opens the panel on them. The gear again or Esc brings the tools back; each opening starts on the tools. While the folder chooser of Capture is open, the popover is `.applicationDefined` (`keepPanelOpen`), else it would close.

- **General**: open at login, updates, the theme (`theme`), Quit Kanif.
- **Capture**: Where screenshots go and their format are macOS's own settings (`com.apple.screencapture`, `location` and `type`): changing them here changes them for ⇧⌘3 and ⇧⌘4 too.
- **Tools**: which tools are in the panel (`disabledTools`: off, a tool is not in the panel and dropped files don't go to it; Stay Awake stops first), and their order (`toolOrder`: `standard`, Kanif's, in groups, or `custom`; `customToolOrder`: every tool, on or off, so one switched back on finds its place, and the separators, `separator-1`, `separator-2`…, which the panel draws as hairlines; a tool the saved order doesn't know comes last; empty, it is Kanif's order with a separator between two groups, which Reset brings back). The panel's height comes out of it (`PanelMetrics`). The panel has no right-click menu: this is the one place.

**What the Media tools have at work** (`ToolWork.swift`): each tool's queue tells its row when what it would say changes (`MediaQueue.tell`: files left, percentage, failure), and the cube says it for both (`DockProgress`).

**In the panel, the tab a Media tool opens on** (`ToolValue.mediaTab`, `MediaTool.row`): a setting of its own, kept between launches; choosing another opens the tool on it. The tab on show in the window, or a drop that switches it, never changes it. The same `RowTab` holds Colors…'s and QR Code…'s values: one place per decision, the row's menu.

**In the panel, not in the settings** (`ToolValue`): what happens once an area, a window or the screen is chosen (`afterSelecting.area`, `.window`, `.screen`: ask, copy, save, record). Choosing one also takes the capture.

**Stay Awake** has its settings in its own menu, on its row (`ToolboxModel.setAwake`, `awakeLines`): how long it lasts (`stayAwake.minutes`, 0: until switched off, the first time) and whether the display may sleep (`stayAwake.displaySleeps`: a system assertion instead of a display one). Both are kept; whether it is on isn't: it starts off.

Nothing reads the settings of earlier versions: tools switched off or moved down in 2.5 and 2.6 start again switched on, in Kanif's order.

## Window rules

See **[DESIGN.md](DESIGN.md)**: the shared base of the panel and the windows (colors, measures, widths, motion) and the modules to combine for a new tool (`KanifUI.swift`, `ToolUI.swift`).

## Bundled tools

Kanif depends on nothing installed on the Mac. It carries:

- **One Python** (`Contents/Resources/python`), for yt-dlp and gallery-dl: CPython 3.14 from python-build-standalone (github.com/astral-sh/python-build-standalone), Apple Silicon, SHA-256 pinned, with the packages both tools need (`scripts/python-packages.txt`, each wheel's version and SHA-256 pinned: curl_cffi, pycryptodomex, brotli, requests, websockets…). Each tool used to be a standalone program carrying its own Python, which it unpacked at every launch: 71 and 29 MB, 8 and 4 seconds before it did anything. Now yt-dlp starts in 0.4 s and gallery-dl in 0.1 s. Kept small (47 MB): no Tcl/Tk, IDLE, pip, headers or tests, Intel halves removed, every module compiled ahead without its source, the standard library in `lib/python314.zip`. Kanif always runs it with `-I -B` (`BundledTools`): nothing from the environment or the user's folders, and it never writes bytecode, so never into the signed app.
- **yt-dlp** (video downloads): its official zip from github.com/yt-dlp (`Contents/Resources/yt-dlp.zip`, 3 MB, SHA-256 checked; it carries yt-dlp-ejs), run by that Python from inside the app. It runs as Kanif, with its Screen Recording permission, so it is never copied anywhere another program could change it: macOS keeps other programs from changing a signed app. It changes only with Kanif: every version takes the latest yt-dlp (`scripts/release.sh`), and when a newer one is out GitHub opens an issue, which it e-mails (`.github/workflows/yt-dlp.yml`, `scripts/yt-dlp-newer.sh`). Versions up to 2.7.0 copied it to Application Support and updated it from the settings; that copy goes at launch.
- **gallery-dl** (the images of a post or a board: Instagram, Pinterest, X, Reddit, Flickr…): its official wheel from PyPI, pinned (1.32.22), a package of that Python. It changes only with Kanif; Kanif never asks it to update itself. The links it hands to yt-dlp (some posts' videos) go to Kanif's copy of yt-dlp, the one that updates itself. Its safety arguments and environment: `BundledTools.galleryDlSafety` and `galleryDlEnvironment`.
- **ffmpeg / ffprobe** (muxing and conversion): compiled from the official source at ffmpeg.org, with Apple's frameworks only (VideoToolbox hardware encoders). The two programs are small and share one set of libraries (`libavcodec`, `libavformat`…, about 22 MB) in `Contents/Frameworks`, which they find through `@executable_path/../Frameworks`: built as static programs, each carried every codec, 21 MB twice. LAME, the MP3 encoder, is compiled into `libavcodec`: official source from lame.sourceforge.io, SHA-256 checked.

`./scripts/fetch-tools.sh` prepares them: Python in `vendor/python`, yt-dlp's zip, ffmpeg and ffprobe in `vendor/bin`, and ffmpeg's libraries in `vendor/Frameworks`, beside it as in the app, so `vendor/bin/ffmpeg` runs as it is (called by `build.sh`; does nothing if they are already there). To renew them all: `FORCE=1 ./scripts/fetch-tools.sh`; only some: `FORCE="ffmpeg python yt-dlp" ./scripts/fetch-tools.sh`. Versions: `YTDLP_TAG=…`, `FFMPEG_VERSION=…`, and with their SHA-256, `LAME_VERSION=… LAME_SHA256=…` and `PYTHON_VERSION=… PYTHON_RELEASE=… PYTHON_SHA256=…` (in the release's `SHA256SUMS`). The packages, gallery-dl's version included: `scripts/python-packages.txt`; Python is made again whenever it or that list changes (`vendor/python.stamp`), in a staging folder put in place only once it works. When they change, renew the licenses of what Python carries inside its binaries: `python3 -I scripts/python-licenses.py <yt-dlp's THIRD_PARTY_LICENSES.txt at its tag> <gallery-dl's LICENSE> <CPython's Doc/license.rst at its tag> > Resources/python-licenses.txt` (the script lists the components; it fails if one is missing). Their licenses: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Adding a tool

1. Add an entry in `Sources/Kanif/Tools.swift` (`ToolCatalog.all`): id, name (a verb and its object; an ellipsis if it does several things, as Copy, Save or Record for a capture), short name for the settings, pictogram, group, help, action; with something to set while using it, its `ToolValue`. Its place in the catalogue is its place in Kanif's order; in a Custom order saved before it existed, it comes last.
2. Put its code in `Capture.swift`, `SystemTools.swift` or a new file.
3. Pictogram (`PanelSymbol`): an SF Symbol in the light weight, or a drawing with the same stroke.
4. Its tile in `ToolTiles` (`ToolIcon.swift`), for the website's pictures, drawn in code in `ToolPictogram.swift`, never with an SF Symbol: their license forbids them in icons.
5. `./build.sh`

To check the tiles: `.build/release/Kanif --snapshot icons.png`.

To check the selector (area, window, loupe, the bar) without opening it: `.build/release/Kanif --snapshot-selection <folder> [--background picture.png]` draws each of its states into a PNG.

## Files

| File | Role |
|---|---|
| `App.swift` | Startup, menu bar icon, opening the panel |
| `KanifMenu.swift` | The one menu of Kanif (`opensMenu`, `MenuLine`): its lines, its window, pointer and keyboard |
| `ToolWork.swift` | What a Media tool has at work, said in its row of the panel |
| `MenuPanel.swift` | `PanelMotion`, the spring the panel and the menus share, and the panel's window, drawn by Kanif: its shape and arrow, where it hangs, opening and closing like a popover, its spring between two sizes |
| `ToolsPanel.swift` | The panel: its two pages (tools, settings) and their header, the list and its measures, the highlight, the keyboard |
| `PanelSettings.swift` | Kanif's settings in the panel (general, capture, tools: switches and order) |
| `KanifWindows.swift` | Kanif's own windows: in the Dock while one is open, the focus given back, ⌘Q; the one base each of them is built on (`KanifWindowOwner`: built once, its place kept, the gear and ⌘, when it has settings, « Copied » for 2 s); their gear (`GearToolbar`); the theme |
| `ToolboxModel.swift` | State: the tools switched on and their order, the settings showing in the panel, what follows a selection, recording in progress; macOS's screenshot settings |
| `Tools.swift` | The tools, their groups, the panel's pictograms |
| `ToolIcon.swift` | The tiles: pictures of the site |
| `ToolPictogram.swift` | The tiles' pictograms, drawn in code (no SF Symbol) |
| `KanifGlyph.swift` | The menu bar icon (the cube) and its update dot; the old knife |
| `Capture.swift` | Copy, save or record an area (from the frozen screen: its own pixels and colour profile, the same file as ⇧⌘4), a window or the screen (through `screencapture`, with macOS's own thumbnail); text from an area or an image (`pictureToRead`, shared with QR Code) |
| `CaptureBar.swift` | The bars of the frozen screen, one host (`BarHost`) and one button (`BarButton`): Copy, Save…, Record beside what is chosen, and where it goes; Open Image… at the bottom while selecting to read (`ImageBar`) |
| `ZoneSelector.swift` | The one selector for areas, windows, screens and pixels, on the frozen screen: loupe and crosshair, an area to adjust (handles, move), the bar or a click inside; selecting to read offers Open Image… (`selectToRead`, ⌘O); `--snapshot-selection` draws its states |
| `ScrollCapture.swift` | Scrolling Capture: the window chosen with the selector (or the scroll area that lit up), its capsule (`--snapshot-scroll-hud` draws it) and its preview (`PreviewFeed`: the tall picture so far, growing, beside the part filmed or inside it, clear of every point where the wheel acts), the picture copied or saved as the other captures' (`Capture.deliver`: the row's value, Ask, Copy or Save, or the bar without Record), the window and the pointer back where they were. It drives Ruban's capture as Ruban's Studio does |
| `Ruban/` | The capture itself, from Ruban 0.6.1 (a standalone scrolling capture app by Lautobus), taken as it is: `Camera` films the window (ScreenCaptureKit) and joins each picture to the one before (`WindowRibbon`, `Ribbon`), `Glide` scrolls with plain wheel events at the pointer, `NativePane` and `Companion` scroll panels side by side. Its own checks are tests (`Tests/KanifTests/ScrollCaptureTests.swift`, pages drawn the same on every Mac in `ScrollPages.swift`) |
| `ScreenshotUI.swift` | Kanif's own pictures to macOS's floating thumbnail (its undocumented service, as Parallels Toolbox does; Kanif saves the file itself if macOS doesn't take it) |
| `Clipboard.swift` | The one way to copy: a text, a picture as PNG and TIFF at the screen's resolution, or an SVG with its picture; `Clipboard.board` is macOS's clipboard, a private one in checks |
| `ImageFile.swift` | The one way to open an image to read or sample it: Open Image… (a window's, or the frozen screen's), a file or a picture dropped or pasted; upright, at most 4096 px |
| `Files.swift` | What every file Kanif writes shares: its image formats (`ImageFormat`, one quality each, macOS's names for screenshots) and a new file's name, reserved at once, "Name 2.ext" when "Name.ext" is taken (`Files.reserve`) |
| `ColorPicker.swift` | Colors: colors and notations, the document, picking, history, undo; Kanif's menus |
| `ColorPalette.swift` | The palette's actions: Generate (OKLCH), Adjust, an image's main colors, macOS's color lists, Copy as; what a text pair reads for |
| `ColorPickerView.swift` | The Studio's window: the header, the palette strip and its blocks, the tool row, the footer, its settings |
| `ColorTools.swift` | The tools under the strip: Color (editor, values, bands), Adjust, Contrast, the gradient, the image, the history of compositions; a color's right-click |
| `QRCode.swift` | QR Code…: making (a picture or an SVG), reading (one code, the largest), and its window, Read and Create |
| `RecordingHUD.swift` | The floating plate with the Stop button while recording |
| `ToastHUD.swift` | The small confirmation under the menu bar (text copied…), or what didn't work (`failed`) |
| `Plates.swift` | What Kanif puts on the screen outside its windows: one plate (`plate()`, `KanifUI.Plate`) and one kind of window (`Floating`: a notice, a control, an outline) |
| `SystemTools.swift` | Stay awake, hidden files, display sleep |
| `MediaWork.swift` | The Media tools' engine: tabs, results and their menu, jobs and their queue, the kept list, where files go |
| `MediaEncoding.swift` | Making a file from another: ffmpeg (videos, GIF, sounds; the filming location removed), ImageIO (images; GPS position and place names removed) |
| `MediaWindow.swift` | The Media tools' window, its rows, `MediaToolBase` (the tool's window, tab, results and kept list), the folder setting |
| `ConvertMedia.swift` | Convert Media: what each tab takes, ⌘V, a file to convert (`ConvertJob`) |
| `DownloadMedia.swift` | Download Media: links, a video or its sound (`DownloadJob`), the menus of a video's row, the settings |
| `GalleryJob.swift` | Download's Image tab: the images of a post with gallery-dl |
| `DownloadOffer.swift` | What a video offers (qualities, audio languages, subtitles), what goes into its file, the yt-dlp and ffmpeg arguments |
| `DownloadPipeline.swift` | The download steps: describe, download, change the file afterwards; the list kept between launches |
| `SignIns.swift` | Download Media's sign-ins: its window, the default browser's session copied on request, the sessions kept per site |
| `BrowserSessions.swift` | A site's cookies read from a browser's profiles (Chrome's family decrypted with its keychain key, Firefox in clear); Foundation only |
| `Shell.swift` | The one way to run a command-line tool (`Shell.run`): what it prints, line by line if asked; stopped when its work is cancelled (Ctrl-C, then SIGTERM after 5 s and SIGKILL after 10 s for a tool that ignores it; or a key typed for screencapture's recording); why it couldn't start |
| `KanifUI.swift` | The windows' base: colors, measures (every text size and space, see DESIGN.md), springs, modules (buttons, tabs, settings rows, job rows, drop zone…), switching pages and fitting the window's height (`PageSwap`, `WindowFit`), progress in the Dock |
| `ToolUI.swift` | Thumbnails of the Media tools' rows (a file's, a site's) |
| `DemoLists.swift` | Developer aid: sample lists (`--demo-list`) |
| `BundledTools.swift` | Access to the bundled tools (`ToolCommand`: ffmpeg, ffprobe, and Python for yt-dlp and gallery-dl), their safety flags, Kanif's Application Support folder |

## Permissions

**Screen Recording** for "Kanif" (System Settings › Privacy & Security), to capture. macOS asks the first time; after that Kanif says itself what is missing. **Accessibility**, for Scrolling Capture only: to find the part of a window that scrolls and scroll it by itself; macOS asks the first time, and without it you scroll and the pictures follow. For macOS to keep them from one update to the next, the app must be signed with the same certificate every time: the Developer ID certificate, or for a personal build the one `./scripts/make-signing-cert.sh` creates once in the login keychain. After a change of certificate (to Developer ID, for instance), macOS asks for the permissions once more.

**A browser's cookie key**, only if « Sign In with Chrome… » is used (Download Media, a site that wants an account): Chrome, Arc, Brave and Edge encrypt their cookies with a key kept in the login keychain (« Chrome Safe Storage » and the like), and macOS asks once to let Kanif use it (Always Allow). Kanif says so first, in its own alert, the first time with each browser (`SignIns.explain`). Firefox keeps its cookies in clear: nothing to ask. Safari's are out of reach without Full Disk Access, which Kanif doesn't ask for: with Safari, its own sign-in window.

## Security

A security review in December 2026 led to these choices, still in the code:

- **Links**: only http(s) addresses with a host reach yt-dlp or gallery-dl (`DownloadMedia.isWebLink`), wherever they come from (clipboard, drop, .webloc, text file, playlist). The link always comes after `--`. Every call to yt-dlp starts with `--ignore-config --no-plugin-dirs` (`BundledTools.ytDlpSafety`); every call to gallery-dl with `--config-ignore --cache-file :memory:` (`BundledTools.galleryDlSafety`), and `YTDLP_NO_PLUGINS=1` in its environment (the yt-dlp it hands links to loads plugins otherwise): no configuration file, cache or plugin can interfere. Python itself runs with `-I -B`: no `PYTHON…` variable, no user site-packages, no bytecode written. Kanif never asks gallery-dl to update itself.
- **Quitting** with a download or a conversion running (or relaunching for an update): after « Stop and Quit » (« Stop and Relaunch »), Kanif waits for the cancelled works to stop their tools and remove their pieces and cookies files (`MediaQueue.stopAll(within:)`, 10 s at most), then quits; cookies files a crash left in the temporary folder go at the next launch (`SignIns.removeLeftovers`).
- **Sign-ins** (Download Media): a link that needs an account offers two ways in (`SignIns.swift`): « Sign In with <default browser>… », which copies that site's cookies, and only those, from the browser's profile that used the site last (`BrowserSessions.swift`: Chrome, Arc, Brave, Edge, Firefox; read from a copy of its cookie file, removed after; never its passwords), the browser opening the site's page first if nothing was there; or « Sign In Here… », a window of Kanif on the link's page. Either way the session lives in Kanif's own web storage (`WKWebsiteDataStore(forIdentifier:)`), whose cache of pages goes when the window closes (`SignIns.dropCaches`: the cookies stay); nothing is read from a browser until the button is clicked. yt-dlp and gallery-dl get only the cookies of the link's site, in a file only the user can read, written for one call and removed after it. Sites are listed in the settings with « Sign Out ».
- **Developer aids** (`--snapshot-window`, `--snapshot-delay`, `--tool`, `--tab`, `--media-settings`, `--open`, `--show-panel`, `--settings`, `--qr`, `--demo-…`, `--download`, `--change`, `--history-folder`, `--support-folder`, `--convert`, `-key value`): read only when the executable runs outside an app (`.build/release/Kanif`). The installed Kanif ignores them (`DeveloperAids`), so no other program can drive it or borrow its Screen Recording permission.
- **Signing**: hardened runtime (no injected libraries, no `DYLD_` variables), without exception, for Kanif, ffmpeg, ffprobe and Python; every library they load (ffmpeg's, Python's modules and packages) is in the app and signed with the same certificate.
- **QR codes**: a code's content is only text until it is an http(s) address with a host (`QRCode.webLink`); then a button opens it, its whole address in sight. Nothing opens by itself.
- **Output files**: a new file's name is reserved as it is chosen (`Files.reserve`, an empty file created with `O_EXCL`), so two works at once never share it; a name already taken, symbolic link included (even a broken one), moves to the next number. ffmpeg writes beside it (`.<name>.kanif.<ext>`), then the finished file replaces the reserved one; a failure removes only the work's own name. Convert Media refuses files that are only lists of other files (concat, playlists, image sequences), recognized by their content, and ffmpeg reads a file only with the format ffprobe found in it (`-format_whitelist`). Images lose the GPS position and the place names in clear (IPTC city, region, country); videos and sounds the filming location (`location` tags).
