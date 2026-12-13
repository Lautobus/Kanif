# Kanif · interface base

Kanif is used ten times a day: the interface is calm and quick to read. One list, one blue, small pictograms, hairlines. A window is an assembly of modules (`KanifUI.swift`, `ToolUI.swift`); a new tool is a new combination, not a new design. The reference is the V7 study of December 2026, kept beside the repository in `Kanif-atelier/interface-v7-2026-12-13/` (its decisions are in `conception.md`).

## Panel

- **One list, 248 pt wide, that never moves by itself**: the tools switched on in Settings › Tools, in Kanif's order and groups (a hairline between them), or in the Custom order set there, without hairlines. No tabs, no recent tools (an order that changes by itself makes you look), no icon tiles, no logo. At the top, « Kanif » and the gear, a hairline below. No section titles: the names say it all. The captures are named after what they take (Capture Area…, Capture Window…, Capture Screen…); what to do with it, Copy, Save… or Record, is asked by the bar once it is chosen.
- A row is 34 pt: a monochrome pictogram in the colour of the name, the name (15 pt), and for an on/off tool its switch. The row under the pointer, or reached with the arrow keys, turns blue from edge to edge. None is blue as the panel opens.
- **The panel is as tall as its tools.** A tool switched off is not in it, and dropped files don't go to it; nothing else hides a tool. Only on a screen too short for them does the list scroll: the cut row fades to say there is more, without a scroll bar, and the arrow keys scroll with the highlight, which stays clear of the fade. Each opening starts at the top, on the tools.
- No right-click menu: which tools, and in which order, is decided in one place, Settings › Tools.
- A new version shows as « Update to 2.7.0 » left of the gear, and the red dot on the menu bar icon.
- **The panel is drawn by Kanif** (`MenuPanel`), not by an NSPopover: the same look (Kanif's background, 10 pt corners, the arrow on the icon, macOS's shadow for its edge, no line of its own: in dark mode it drew a second outline), so that Kanif moves it itself. It hangs against the menu bar, never a sliver of what is behind between them (the eye carries the arrow on across the menu bar's bottom line and sees a ghost tip in the bar): when the menu bar is taller than its icons (a Mac with a notch, 38 pt for 22), the body touches its bottom and the arrow rises in it to the icon; when it is too thin, the arrow's tip touches its bottom. The arrow is on the icon, along the screen's edge when the icon is near it (the arrow then never in a corner). It always moves the same way, its frame on the panel's spring, its content faded out meanwhile: from the tools to the settings and back; as it opens, born at its arrow (`MenuPanel.seed`), the content fading in as the frame nears its size; as it closes, the same backwards and quicker (`panelClosing`, 0.15 s, ease-in, gone before a capture is taken). It closes on a click anywhere else, when something else comes forward, on the icon or with Esc. It takes Kanif's theme (macOS's unless chosen), live, never the menu bar's, which turns dark over a dark wallpaper even in light mode.
- An ellipsis in a name means there is something to choose next.

## Capture: the target, then the result

Choose an area, a window or the screen, then Copy, Save… or Record in the bar beside it. While the bar shows, only the bar acts (and ⌘C, ⌘S, Esc): a click inside the area does nothing, dragging inside moves it. The bar goes under what is chosen, above it when there is no room, inside it at the bottom as a last resort, and leaves while the area moves. Each target can also go straight to one result (Settings › Capture); a click inside an area or Return then confirms, as for Extract Text and Read QR Code. Every selection uses the one engine, `ZoneSelector`.

## Measures (`KanifUI.Size`, `Glyph`, `Space`)

Every text size, margin, space and line spacing comes from these constants, in the panel, the settings, the windows, the bars and the confirmations; never a number in a view. To tune the look, change a constant: all of Kanif follows. They start from the panel's.

| Constant | Value | For |
|---|---|---|
| `Size.body` | 15 | What is read first: a tool, a setting, a value, a field, a confirmation |
| `Size.secondary` | 13 | What explains it (the help under a setting, a status, a file's details); buttons, tabs, chips; titles, semibold |
| `Size.caption` | 12 | The title of a section or a field, medium |
| `Size.small` | 11 | Figures under the colour bands, counters, badges |
| `Size.display` | 24 | One big value: a colour's code, the specimen, a QR code's address |
| `Glyph.tiny / small / regular / pictogram / medium / large` | 9 / 13 / 15 / 16 / 24 / 34 | Chevrons and ticks / beside secondary text / an action of its own / the panel's tools / an empty zone without, then with, a frame |
| `Space.margin` | 21 | Left and right of everything |
| `Space.row` | 34 | A line of a list: the panel, the settings, a colour's values (`rowGap` 1 between the panel's) |
| `Space.xxs / xs / s / m / l / xl` | 2 / 4 / 8 / 12 / 16 / 24 | Every other space; `s` each side of a hairline between groups |
| `Space.line` | 2 | Between the lines of a text that takes several |

Left as numbers, each for a reason: a component's own size (a thumbnail, a swatch, a bar on the screen, a window's width), the room for a window's shadow, corner radii and line widths, and the Dock and menu bar icons, which never change.

## Windows

- **Each window has its width** (`KanifUI.Width`); **the height follows the content**. A long list scrolls beyond a maximum height (`CappedScroll`), cut through a row so that it shows.
- One background up to the title: white, or #303135 in dark mode. A hairline under the title, hairlines between the zones. No cards, no second gray.
- 21 pt margins (`Space.margin`); everything aligns on them. Never tighten rows to make a page fit: let it scroll, or let the window grow. Widths follow the text: the Color Picker is 720, Kanif's settings 420, so that each line holds whole (a value is never cut by « … »).
- Corner radii: 4 (thumbnails), 6 (menus, swatches), 7 (buttons, fields), 8 (rows, tab tracks), 10 (drop zones, colour tiles), 13 (the bar, the plates on the screen).

## Colour (`KanifUI`)

| Use | Light | Dark |
|---|---|---|
| Background | #FFFFFF | #303135 |
| Text | #222222 | #F8F8F6 |
| Secondary text | #676767 | #C5C6CB |
| Hairlines | text at 13 % | text at 13 % |
| Behind a control | text at 4.5 % | text at 5.5 % |
| Highlighted row, white text | #315CE8 | #3662ED |
| Blue text: what can be changed | #3057D9 | #A5BAFF |
| Main button, switches, progress | #345FE9 | #345FE9 |
| Error | #C24021 | #FF8468 |

Secondary text takes `KanifUI.secondaryColor`, not SwiftUI's `.secondary`, which comes out paler. **Nothing to read is ever paler than that**: at least 4.5:1 against its background, in light and in dark, unavailable things included. An unavailable button loses its fill and keeps a line around a gray name; an unavailable setting shows its value as gray text, without its menu or switch; an action with nothing to act on (Restore original) isn't there. Never an opacity on text, never macOS's own placeholders or disabled menus, which come out under 2:1 (`placeholder(_:shown:)`, `UnavailableValue`). The only exceptions: the cut row of the panel, which fades on purpose, and the title of a window that isn't in front, which macOS grays. The red dot is for recording only. Settings › General has the theme: macOS's, light or dark; the tool apps follow it.

## Modules

| Module | Use |
|---|---|
| `HeadStrip` + `BandStage` | The zone under the title: a field, or a converter's files and output. Empty while the settings show; the window's `PageSwap` drives it |
| `SegmentTabs` | Tabs on a soft track, the chosen one on its own tile (← → when it has the keyboard) |
| `KanifButtonStyle` | 26 pt. Blue for what the window is for, one per window; soft gray for the others |
| `ValuePicker`, `ValueLabel` | A value that opens its choices: blue text and two chevrons |
| `SymbolButton` | A small pictogram button (folder, cancel, the arrows of Settings › Tools, the panel's gear). `selected`: what it opened is showing, blue on a soft tile |
| `SettingRow`, `SwitchRow` | One setting: its name and its control, what it does below when the name doesn't say it. One row (34 pt) each, in every settings page |
| `SettingSection`, `RowDivider` | A group's title, the hairline between groups |
| `JobList` + `JobRowView` | Files at work: thumbnail, name, one status line with its progress, and the action on the right, always in sight (cancel, Retry, show in the Finder) |
| `DropZone` | Where files are dropped when there is nothing yet. The whole window accepts drops |
| `FolderLine` | The bottom of a file tool: where the results go (a click opens it), and Clear finished |
| `PageSwap`, `SettingsSwap` | Moving from one page to another in the same place, in three steps: the page fades out, the window takes the new page's size (the panel's width too, for its settings), the new page fades in |
| `SameHeightPages` | Tabs of the same height: the window doesn't move between them |
| `fitsWindow()` + `WindowFit` | The window (or the panel) follows its content's height: SwiftUI measures, AppKit resizes, at once or in a single native animation, the top edge fixed; the only one to size the window |
| Colour bands (`Band`, in the Color Picker) | Colours that go together form one unbroken band, only its outer corners round; unrelated ones (the history) stand apart, 8 pt. Under a band, what each step is: a percentage for a mix (white, black or gray), 50 to 950 for a palette with the colour at 500. The HEX code shows under the pointer, and a click copies it |
| `CappedScroll` / `HeightCap` | A scrolling body as tall as its content up to a height. Its height comes out of SwiftUI's layout in one pass: never measured on screen and corrected afterwards |

## Settings

**The gear is the way in and the way back, everywhere.** It stays where it is and shows it is on (pressed in a window's title bar, blue on a soft tile in the panel); pressed again, or Esc, or ⌘, in a window, it brings back what was there. No Done bar: it added height for nothing.

- **Kanif's are in the panel**: the gear (or ⌘, from a Kanif window) swaps the tools for them, the panel widening to 420 pt; General, Capture, Tools. While a folder is chosen in Capture, the panel stays open. Each opening of the panel starts on the tools.
- **Settings › Tools**: each tool has its switch; off, it leaves the panel, and its name here turns gray (readable), so the list says at a glance what the panel holds. Order: Default (Kanif's, in groups) or Custom (yours, without groups), set with four arrows on each line: ⤒ ↑ ↓ ⤓, nothing where there is nowhere to go. A tool switched off keeps its place in the Custom order. A moved line slides to its place and stays tinted a moment, since the pointer stays where it was. The list scrolls past eight lines and a half.
- **Each tool keeps its own in its window**, the Color Picker included: the gear puts them in the place of everything under the title, and the title says so.

Adding files: drop them, Add files…, or ⌘O.

## Motion

Three springs (Fluid Functionalism): `fast` 0.08 s (hover, presses), `moderate` 0.16 s (state changes), `slow` 0.24 s with 0.12 bounce (what changes size or colour). The bigger it is, the slower. Rolling digits for percentages. The menu bar panel's size, between the tools and the wider settings, changes in one spring, soft and slightly elastic (`KanifUI.panelSpring`: 0.42 s, bounce 0.25, about 3 % past the end, settled in half a second), width and height together, frame by frame, its content faded out meanwhile; AppKit's own animations stop dead on their target, they can't do that. Two rules keep its edges still while it moves: one background only, drawn by AppKit with the frame (never a second one in SwiftUI, which follows a frame later and flickers on the edges), and every frame on whole points, the width two at a time, so that its centre never moves. Changing page takes three steps (`PageSwap`): a 0.12 s fade-out without changing size, then the window takes the new page's height in a single 0.25 s native animation (ease-in-out, the top edge fixed), then a 0.18 s fade-in. Never a step-by-step resize: the window and its content then drift one frame apart, which shows as small jumps. Each step starts on the real end of the one before, never on a timer that guesses it. The panel opens at its size, the first time included: just before it opens, its content is laid out and the panel takes that size. With Reduce Motion, the size changes at once.

## Pictograms and icons

Two separate sets. **In the panel and the windows**: one colour, thin strokes, no tile. The capture targets are drawn in `Tools.swift`; the others are SF Symbols, whose licence allows them in an app's interface. **In the Dock**: Kanif's own tiles (`ToolTiles`, `ToolIcon.swift`, `ToolPictogram.swift`), never an SF Symbol, whose licence forbids them in app icons. The app icon is the felt cube (`Resources/AppIcon-1024.png`, made into `AppIcon.icns` by `scripts/make-icon.sh`). The menu bar icon is that cube drawn small (`KanifGlyph.cubePath`, from the Kanif-MenuBar study, direction A): 16 pt on the pixel grid, a squircle filled, its eyes and smile cut out, no line around it. A template, which macOS tints as its own icons (black, white, highlighted, dimmed). The update dot sits on its top right corner, in a thin notch cut in the cube, clear of the eye.
