<p align="center">
  <img src="site/public/img/icons/kanif.png" width="128" height="128" alt="Kanif's icon: a pocket knife">
</p>

<h1 align="center">Kanif</h1>

<p align="center">A menu bar toolbox for the Mac.</p>

<p align="center"><a href="https://kanif.tools/">Website</a> · <a href="https://github.com/Lautobus/Kanif/releases/latest">Download</a></p>

Capture and record the screen, pick text and colors, download and convert videos, sounds and images, make and read QR codes, keep the Mac awake. One short list under the menu bar, built on what macOS already does. Free and open source, for Macs with Apple silicon on macOS 14 or later.

## Tools

One click on the knife in the menu bar opens the list. Kanif is a toolbox to make your own: the gear, then Tools, switches each tool on or off, and sets their order, Kanif's or yours. The gear again brings the list back.

**Capture**: choose what to take, then what to do with it: Copy (to the clipboard, without a file), Save… (macOS's thumbnail, to mark up or crop, then a file) or Record (a video, until you press Stop). At the end of its row, Ask opens these choices: pick one and the capture starts, straight to it, then and every time after.

| Tool | What it does |
|---|---|
| Capture Area | Drag across an area, or click one corner then the other (the loupe helps you aim), and adjust it with the handles. |
| Capture Window | Click a window. Recorded, it has to stay in place. |
| Capture Screen | The whole screen under the pointer. |
| Scrolling Capture | Click a window where it scrolls, then copy or save it: Kanif scrolls it in one continuous move to the end, filming it, makes one tall picture and puts it back where it was. Keep the pointer still meanwhile. Return stops there, Esc cancels. |

**Pick**

| Tool | What it does |
|---|---|
| Colors… | The value at the end of its row says what a click does. **Pick**: click any pixel on the screen (the loupe helps you aim), its code is copied, and that's all. **Studio**: the Studio opens, a palette on top, and under it the chosen color's values, shades and harmonies, a global Adjust, and how it reads as text on a background. Build the palette by picking several colors, click after click, with Generate (space bar), from an image, or by hand; save it in macOS's color lists. |
| Extract Text | Select an area, adjust it, then click inside: the text it contains is copied to the clipboard (recognized by macOS, offline). Or Open Image… at the bottom of the screen, to read an image file instead. |

**Media**: two windows built the same way: three tabs that say what you get (Video, Sound, Image), what each tab makes at the top, then the list, where each row can be made again in another way, even once it's done. The value at the end of their row in the panel opens them on a tab. While one works, its row and Kanif's icon in the Dock say how far along it is.

| Tool | What it does |
|---|---|
| Download Media… | From a link (copied, pasted or dropped): a video (MP4, or the best the site has; every subtitle in the file, the quality, the sound and the subtitle shown chosen per video, even after the download), its sound alone (MP3, M4A or WAV), or the images of a post or a board (Instagram, Pinterest, X, Reddit, Flickr…). |
| Convert Media… | Videos to MP4 (H.264 or HEVC), MOV ProRes or GIF, or their sound alone; sounds to MP3, M4A or WAV; images (HEIC from the iPhone, PNG…) to JPEG, PNG or HEIC. Keeps or reduces the size. Files come by Add Files…, a drop, or ⌘V. |
| QR Code… | Reads a code on the screen (select the area around it) or in an image (Open Image…): what it says is copied, and a link shows its whole address and opens only if you click Open. Or makes the code of a link or a text, to copy or save as a PNG or an SVG (sharp at any size). The value at the end of its row says what a click does: Read or Create. |

**System**

| Tool | What it does |
|---|---|
| Stay Awake | Keeps the Mac awake until you turn it off, or for a time: 30 minutes to 4 hours, counted down in the panel; click it to change it. The display can be left to sleep meanwhile. |
| Hidden Files | Shows or hides hidden files in the Finder. |
| Sleep Display | Turns the display off right away. |

## Install

1. Download the `.dmg` from the [latest release](https://github.com/Lautobus/Kanif/releases/latest), open it and drag Kanif onto Applications.
2. Open Kanif. It lives in the menu bar (a small cube with a face, top right of the screen).
3. On the first capture, allow Kanif in System Settings › Privacy & Security › Screen & System Audio Recording.

Requirements: a Mac with Apple silicon (M1 or later), macOS 14 or later.

## Privacy

- **Two permissions.** Screen Recording, to capture and to freeze the screen under the loupe. Accessibility, for Scrolling Capture only: to scroll a window by itself (without it, you scroll and Kanif follows).
- **Your browser's session, only when asked.** To download from a site that wants an account (Instagram), « Sign In with Chrome… » on the row copies that site's cookies from your default browser (Chrome, Arc, Brave, Edge or Firefox) into Kanif, and nothing else: never your passwords, never another site's. With Chrome and its family, macOS asks once to let Kanif use the key they lock their cookies with (« Chrome Safe Storage »): choose Always Allow. With Safari, Kanif signs you in in its own window instead.
- **Everything inside the app.** yt-dlp, gallery-dl and FFmpeg ship inside Kanif, FFmpeg built from source with Apple's frameworks and LAME (for MP3) only. No Homebrew, nothing installed elsewhere.
- **Online only when asked.** Kanif connects to download the videos, sounds and images you ask for. Nothing else leaves the Mac.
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

The first build downloads Python, yt-dlp and gallery-dl with their packages (checksums verified) and compiles FFmpeg and LAME from their official sources, which takes a few minutes; later builds reuse them. Without the certificate, `build.sh` signs ad hoc and macOS asks for the permission again after each update. `INSTALL=0 ./build.sh` builds `build/Kanif.app` without installing it, and `./scripts/make-dmg.sh` packs it into `dist/Kanif-<version>.dmg`.

## Documentation

- [DEVELOPMENT.md](DEVELOPMENT.md): how the app is put together, adding a tool, developer aids, security choices.
- [DESIGN.md](DESIGN.md): the shared base of every window and the modules to build a new one.
- [site/](site/README.md): the presentation website.

## License

Kanif is under the [MIT License](LICENSE). The app also carries FFmpeg (LGPL), Python (PSF) with its packages, yt-dlp (Unlicense) and gallery-dl (GPL-2.0): see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
