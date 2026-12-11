<p align="center">
  <img src="site/public/img/icons/kanif.png" width="128" height="128" alt="Kanif's icon: a pocket knife">
</p>

<h1 align="center">Kanif</h1>

<p align="center">A menu bar toolbox for the Mac.</p>

<p align="center"><a href="https://kanif.tools/">Website</a> · <a href="https://github.com/Lautobus/Kanif/releases/latest">Download</a></p>

Capture and record the screen, pick text and colors, download and convert video and images, keep the Mac awake. Seventeen tools in one panel under the menu bar, built on what macOS already does. Free and open source, for Macs with Apple silicon on macOS 14 or later.

## Tools

One click on the knife in the menu bar opens the panel: a **Recent** tab, then one tab per category.

**Capture**

| Tool | What it does |
|---|---|
| Capture Area | Drag across an area, or click one corner then the other (the loupe helps you aim). Adjust it with the handles, then click inside. Click the thumbnail to mark up or crop. |
| Capture Window | Click the window to capture. Esc to cancel. |
| Capture Screen | Captures the screen under the pointer. |
| Scrolling Capture | Click a window where it scrolls: Kanif scrolls it to the end, makes one tall picture and puts it back where it was. Every 5 screens it asks whether to go on. Return stops there, Esc cancels. |
| Copy Area | Select an area, adjust it, then click inside: it goes to the clipboard, without creating a file. |
| Copy Window | Click a window: it goes to the clipboard, without creating a file. Esc to cancel. |
| Copy Screen | The screen under the pointer goes to the clipboard, without creating a file. |
| Record Area | Select an area, adjust it, then click inside: recording starts. Stop it with the floating Stop button. |
| Record Window | Click a window and recording starts on its area (keep the window in place). Stop it with the floating Stop button. |
| Record Screen | Records the screen under the pointer. Stop it with the floating Stop button. |

**Pick**

| Tool | What it does |
|---|---|
| Text from Area | Select an area, adjust it, then click inside: the text it contains is copied to the clipboard (recognized by macOS, offline). |
| Color Picker | Click any pixel on the screen (the loupe helps you aim): its color is copied, and the Color Picker window shows it in every format, with its shades, harmonies and contrast. |

**Media**: small apps of their own, with a Dock icon you can drop files on.

| Tool | What it does |
|---|---|
| Download Video | Downloads the video of a web page from its link (copied, pasted or dropped). Every subtitle comes in the file; quality, audio languages and the subtitle shown can be chosen per video, even after the download. |
| Convert Video | Converts videos to MP4 (H.264 or HEVC) or MOV ProRes, keeping or reducing the size. |
| Convert Image | Converts images (HEIC from the iPhone, PNG, TIFF…) to JPEG, PNG, HEIC or TIFF, keeping or reducing the size. |

**System**

| Tool | What it does |
|---|---|
| Stay Awake | Keeps the Mac and the display awake until you turn it off. |
| Hidden Files | Shows or hides hidden files in the Finder. |
| Sleep Display | Turns the display off right away. |

## Install

1. Download the `.dmg` from the [latest release](https://github.com/Lautobus/Kanif/releases/latest), open it and drag Kanif onto Applications.
2. Open Kanif. It lives in the menu bar (the pocket knife, top right of the screen).
3. On the first capture, allow Kanif in System Settings › Privacy & Security › Screen & System Audio Recording.

Requirements: a Mac with Apple silicon (M1 or later), macOS 14 or later.

## Privacy

- **Two permissions.** Screen Recording, to capture and to freeze the screen under the loupe. Accessibility, for Scrolling Capture only: to scroll a window by itself (without it, you scroll and Kanif follows).
- **Everything inside the app.** yt-dlp and FFmpeg ship inside Kanif, FFmpeg built from source with Apple's frameworks only. No Homebrew, nothing installed elsewhere.
- **Online only when asked.** Kanif connects to download the videos you ask for and to update yt-dlp. Nothing else leaves the Mac.
- **Location removed.** Converted photos lose their GPS position and place names, converted videos their filming location.
- **Notarized.** Signed with a Developer ID and scanned by Apple before each release: macOS opens Kanif without a warning.

## Build it yourself

You need a Mac with Apple silicon and Xcode 26.

```bash
git clone https://github.com/Lautobus/Kanif.git
cd Kanif
./scripts/make-signing-cert.sh   # once: a signing certificate, so macOS keeps the permission across updates
./build.sh                       # builds, signs, installs in /Applications and launches Kanif
```

The first build downloads yt-dlp (checksum verified) and compiles FFmpeg from its official source, which takes a few minutes; later builds reuse them. Without the certificate, `build.sh` signs ad hoc and macOS asks for the permission again after each update. `INSTALL=0 ./build.sh` builds `build/Kanif.app` without installing it, and `./scripts/make-dmg.sh` packs it into `dist/Kanif-<version>.dmg`.

## Documentation

- [DEVELOPMENT.md](DEVELOPMENT.md): how the app is put together, adding a tool, developer aids, security choices.
- [DESIGN.md](DESIGN.md): the shared base of every window and the modules to build a new one.
- [site/](site/README.md): the presentation website.

## License

Kanif is under the [MIT License](LICENSE). The app also carries FFmpeg (LGPL) and yt-dlp (Unlicense): see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
