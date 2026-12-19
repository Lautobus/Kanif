# Kanif · interface base

Kanif is used ten times a day: the interface is calm and quick to read. One list, one blue, small pictograms, hairlines. A window is an assembly of modules (`KanifUI.swift`, `ToolUI.swift`); a new tool is a new combination, not a new design. The reference is the V7 study of December 2026, kept beside the repository in `Kanif-atelier/interface-v7-2026-12-13/` (its decisions are in `conception.md`).

## Panel

- **One list, 274 pt wide, that never moves by itself**: the tools switched on in Settings › Tools, in Kanif's order and groups (a hairline between them), or in the Custom order set there, its separators as hairlines (never one at the top, the bottom or two in a row, whatever is switched off). No tabs, no recent tools (an order that changes by itself makes you look), no icon tiles, no logo. At the top, « Kanif » and the gear, a hairline below. No section titles: the names say it all. The captures are named after what they take (Capture Area…, Capture Window…, Capture Screen…); what to do with it, Copy, Save… or Record, is asked by the bar once it is chosen.
- A row is 34 pt: a monochrome pictogram in the colour of the name, the name (15 pt), and for an on/off tool its switch. The row under the pointer, or reached with the arrow keys, turns blue from edge to edge. None is blue as the panel opens.
- **The panel is as tall as its tools.** A tool switched off is not in it, and dropped files don't go to it; nothing else hides a tool. Only on a screen too short for them does the list scroll: the cut row fades to say there is more, without a scroll bar, and the arrow keys scroll with the highlight, which stays clear of the fade. Each opening starts at the top, on the tools.
- **A value in a row** (`ToolValue`): what a tool is set to, at the end of its row, in blue with its chevrons: what a capture does once its target is chosen (Ask, Copy, Save, Record), always there; Stay Awake's time left (2:00, ∞ until switched off), left of its switch while it is on. A click on it opens its menu, and the setting is there and nowhere else, not also in Settings; anywhere else on the row launches or switches the tool. Choosing acts at once, never a second click to use what was just chosen: a capture starts with the result chosen, which it keeps; Stay Awake counts from the new time. Its target is as tall as the row, from the name to the row's end or halfway to the switch, and under the pointer only the value lights up, not the row, so that one sees which of the two a click will do. From the keyboard, → opens it. Only for what one changes while using the tool, in a word: the rest stays in the settings
- **A Media tool at work says so in its row**, in gray since there is nothing to click: « 3 left », then « 62% » for the last one, « Failed » until its window or its list says why. The same numbers as its Dock icon (`ToolWork`). A tool with nothing to say leaves its row empty.
- No right-click menu: which tools, and in which order, is decided in one place, Settings › Tools.
- A new version shows as « Update to 2.7.0 » left of the gear, and the red dot on the menu bar icon.
- **The panel is drawn by Kanif** (`MenuPanel`), not by an NSPopover: the same look (Kanif's background, 10 pt corners, the arrow on the icon, macOS's shadow for its edge, no line of its own: in dark mode it drew a second outline), so that Kanif moves it itself. It hangs against the menu bar, never a sliver of what is behind between them (the eye carries the arrow on across the menu bar's bottom line and sees a ghost tip in the bar): when the menu bar is taller than its icons (a Mac with a notch, 38 pt for 22), the body touches its bottom and the arrow rises in it to the icon; when it is too thin, the arrow's tip touches its bottom. The arrow is on the icon, along the screen's edge when the icon is near it (the arrow then never in a corner). It always moves the same way, its frame on the panel's spring, its content faded out meanwhile: from the tools to the settings and back; as it opens, born at its arrow (`MenuPanel.seed`), the content fading in as the frame nears its size; as it closes, the same backwards; closed by a tool, quicker (`panelClosing`, 0.15 s, ease-in, gone before a capture is taken), even if it was already closing the slow way: the quick close takes over from where the panel is, else the capture would freeze its white frame. It closes on a click anywhere else (where the click lands decides, `ClicksElsewhere`: macOS sometimes takes the first click on the panel for one in the app that was in front), when something else comes forward, on the icon or with Esc. It takes Kanif's theme (macOS's unless chosen), live, never the menu bar's, which turns dark over a dark wallpaper even in light mode.
- An ellipsis in a name says the tool does several things, as the captures (Copy, Save, Record). It stays whatever the tool is set to: names never change.

## Capture: the target, then the result

Choose an area, a window or the screen, then Copy, Save… or Record in the bar beside it. While the bar shows, only the bar acts (and ⌘C, ⌘S, Esc): a click inside the area does nothing, dragging inside moves it. The bar goes under what is chosen, above it when there is no room, inside it at the bottom as a last resort, and leaves while the area moves. Each target can also go straight to one result, chosen in its row (Ask, Copy, Save, Record); a click inside an area or Return then confirms, as for Extract Text and QR Code…'s Read. While selecting to read (those two), a plate at the bottom of each screen offers Open Image… and a cross (⌘O, Esc): an image file is read instead of an area, the Finder's open dialog on images only. It is the bar's plate and buttons, from the start. Every selection uses the one engine, `ZoneSelector`.

## Measures (`KanifUI.Size`, `Glyph`, `Space`)

Every text size, margin, space and line spacing comes from these constants, in the panel, the settings, the windows, the bars and the confirmations; never a number in a view. To tune the look, change a constant: all of Kanif follows. They start from the panel's.

| Constant | Value | For |
|---|---|---|
| `Size.body` | 15 | What is read first: a tool, a setting, a value, a field, a confirmation |
| `Size.secondary` | 13 | What explains it (the help under a setting, a status, a file's details); buttons, tabs, chips; titles, semibold |
| `Size.caption` | 12 | The title of a section or a field, medium |
| `Size.small` | 11 | Figures under the colour bands, counters, badges |
| `Size.display` | 24 | One big value: the contrast specimen, a QR code's address (a colour's code on its tile is the tile's own size, 20, so that it holds whole) |
| `Glyph.tiny / small / regular / pictogram / medium / large` | 9 / 13 / 15 / 16 / 24 / 34 | Chevrons and ticks / beside secondary text / an action of its own / the panel's tools / an empty zone without, then with, a frame |
| `Space.margin` | 21 | Left and right of everything |
| `Space.row` | 34 | A line of a list: the panel, the settings, a colour's values (`rowGap` 1 between the panel's) |
| `Space.xxs / xs / s / m / l / xl` | 2 / 4 / 8 / 12 / 16 / 24 | Every other space; `s` each side of a hairline between groups |
| `Space.line` | 2 | Between the lines of a text that takes several |

Left as numbers, each for a reason: a component's own size (a thumbnail, a swatch, a bar on the screen, a window's width), the room for a window's shadow, corner radii and line widths, and the Dock and menu bar icons, which never change.

## Windows

- **Each window has its width** (`KanifUI.Width`); **the height follows the content**. A long list scrolls beyond a maximum height (`CappedScroll`), cut through a row so that it shows.
- One background up to the title: white, or #303135 in dark mode. A hairline under the title, hairlines between the zones. No cards, no second gray.
- 21 pt margins (`Space.margin`); everything aligns on them. Never tighten rows to make a page fit: let it scroll, or let the window grow. Widths follow the text: the Color Picker is 480, Kanif's settings 420, so that each line holds whole (a value is never cut by « … »).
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
| Selected line of a list (its text and switch as they are) | #345FE9 at 13 % | #6E8CFF at 24 % |
| Blue text: what can be changed | #3057D9 | #A5BAFF |
| Main button, switches, progress | #345FE9 | #345FE9 |
| Error | #C24021 | #FF8468 |

Secondary text takes `KanifUI.secondaryColor`, not SwiftUI's `.secondary`, which comes out paler. **Nothing to read is ever paler than that**: at least 4.5:1 against its background, in light and in dark, unavailable things included. An unavailable button loses its fill and keeps a line around a gray name; an unavailable setting shows its value as gray text, without its menu or switch; an action with nothing to act on (Restore original) isn't there. Never an opacity on text, never macOS's own placeholders or disabled menus, which come out under 2:1 (`placeholder(_:shown:)`, `UnavailableValue`). The only exceptions: the cut row of the panel, which fades on purpose, and the title of a window that isn't in front, which macOS grays. The red dot is for recording only. Settings › General has the theme: macOS's, light or dark.

## Modules

| Module | Use |
|---|---|
| `HeadStrip` + `BandStage` | The zone under the title: a field, or a converter's files and output. Empty while the settings show; the window's `PageSwap` drives it |
| `SegmentTabs` | Tabs on a soft track, the chosen one on its own tile. A click doesn't take the keyboard (no focus ring); with keyboard navigation on, Tab reaches it and ← → change the tab, as macOS's own. Its `.words` look (words side by side, the chosen one blue, never cut) is the Color Picker's row of bands (Scale … History): the same tabs, the same keys |
| `KanifButtonStyle` | 26 pt. Blue for what the window is for, one per window; soft gray for the others |
| `KanifMenu` (`opensMenu`) | The one menu of Kanif: every value that opens choices opens it, in the panel, the settings and the windows; never a SwiftUI `Menu`, nor another kind of list. The panel's background, corners, 34 pt rows and blue; a blue check at the right of the value chosen, a switch for what is on or off (the menu then stays), a round swatch before a color, gray titles for groups. Out of the value on the panel's spring (`menuSpring`, quicker since it is smaller), its edge against the value never moving, its lines fading in; back into it as it closes, a third quicker. It behaves as macOS's: it opens as the button goes down; a click, or press, drag and release; a click elsewhere only closes it; arrows, Return, Esc, first letters; longer than the room, it scrolls, the cut line fading. Right-clicks alone keep macOS's menus (the colors of the Color Picker, the files of the tools' lists): shortcuts one looks for, not part of the interface |
| `MenuValue` (`ValueLabel`), `ValuePicker` | The one label of what opens a menu, the same everywhere: blue text and two small chevrons; under the pointer, or its menu open, white on a blue tile 26 pt high, which is also its target. Two sizes: 15 pt in a setting, 13 pt in a row or a footer (11 pt over a field). It varies only by what helps to tell values apart, always drawn the same: a light gray pictogram before it (the subtitles and the sound of a video) or its name in gray (« Copy as »). Blue means a click changes it; what can't be changed is the same label in gray, without chevrons. `ValuePicker`: one value among several, in a setting |
| `kanifSwitch` | Kanif's one switch, macOS's mini one drawn by Kanif: it keeps its blue in a window without the keyboard, where macOS grays its own |
| `litRow`, `kanifSwitch(onBlue:)` | A line that lights up blue, the panel's tools and the menus' choices alike: one look (34 pt, its content 12 pt from its edge, white on the highlight, the switch turning light on it). The arrow keys go round at both ends in both, as in macOS's menus (`KanifUI.step`) |
| `plate()`, `Floating` | What Kanif puts on the screen outside its windows (the capture bar, the plate of Open Image…, the recording capsule, the scrolling capture's, the confirmations): one plate (`KanifUI.Plate`: 42 pt, 13 pt corners, a 0.5 pt line) and one kind of window (a notice that clicks go through, a control above everything, an outline) |
| `SymbolButton` | A small pictogram button (folder, cancel, ⊖ on a separator of Settings › Tools, the panel's gear). `selected`: what it opened is showing, blue on a soft tile |
| `SettingRow`, `SwitchRow` | One setting: its name and its control, what it does below when the name doesn't say it. One row (34 pt) each, in every settings page |
| `SettingSection`, `RowDivider` | A group's title, the hairline between groups |
| `JobList` + `JobRowView` | Files at work: thumbnail, name, one status line with its progress, and the action on the right, always in sight (cancel, Retry, show in the Finder) |
| `DropZone` | Where files are dropped when there is nothing yet. The whole window accepts drops |
| `DropFrame`, `dropHighlight` | What says « drop it here » while something is dragged over a window: the drop zone's dashed blue frame and tint, the same over a list (the Media tools), a picture (QR Code's Read tab) or a whole window (the Color Picker) |
| `Footer` | The bottom of a page or a window, the same everywhere (Settings › General and › Tools, QR Code, the file tools, signing in): a hairline inside the margins, what to know on the left in secondary text, buttons on the right; 12 pt above and under its row. It ends the page: a page without one ends 16 pt under its last row |
| `FolderLine` | The footer of a file tool: where the results go (a click opens it), and Clear finished |
| `PageSwap`, `SettingsSwap` | Moving from one page to another in the same place, in three steps: the page fades out, the window takes the new page's size (the panel's width too, for its settings), the new page fades in |
| `SameHeightPages` | Tabs of the same height: the window doesn't move between them |
| `fitsWindow()` + `WindowFit` | The window (or the panel) follows its content's height: SwiftUI measures, AppKit resizes, at once or in a single native animation, the top edge fixed; the only one to size the window |
| Colour bands (`Band`, in the Color Picker) | Colours that go together form one unbroken band, only its outer corners round; unrelated ones (the history) stand apart, 8 pt. Under a band, what each step is: a percentage for a mix (white, black or gray), 50 to 950 for a palette with the colour at 500. The HEX code shows under the pointer, and a click copies it |
| `CappedScroll` / `HeightCap` | A scrolling body as tall as its content up to a height. Its height comes out of SwiftUI's layout in one pass: never measured on screen and corrected afterwards |
| `ReorderList` / `reorderHandle` | A list the pointer reorders, its lines selected as in the Finder (Settings › Tools in Custom). Rows of one height, clicked and taken by their name only, never by their controls. A click selects a line, ⌘-click adds or removes one, ⇧-click extends from the last line clicked (⇧-clicking nearer shrinks it); the press selects at once, a click on a line already selected waits for the release, since it may start a drag of the whole selection. The selected lines keep their text and switch, on a light blue. Taken, the selection lifts as one block (a tile in the window's colour, 1.5 % larger, one soft shadow under it), the lines apart gathered under the one held, and follows the pointer; the others make room with the `slow` spring; within 28 pt of the top or bottom edge, or past it, the list scrolls by itself, faster the closer. Released, the block lands with the same spring, still selected. No arrows on the screen, as in macOS's own lists: VoiceOver moves a line with its actions, Move to Top, Move Up, Move Down, Move to Bottom |
| `ReorderStrip` | The same, across: items side by side sharing the width, without scrolling (the Color Picker's palette). The same clicks and drag; the item held lifts with its own shadow, 3 % larger, its corners all round; an item draws its own checked look (the palette: a check). VoiceOver: Move to Start, Move Left, Move Right, Move to End |

## Settings

**The gear is the way in and the way back, everywhere.** It stays where it is and shows it is on (pressed in a window's title bar, blue on a soft tile in the panel); pressed again, or Esc, or ⌘, in a window, it brings back what was there. No Done bar: it added height for nothing.

- **Kanif's are in the panel**: the gear (or ⌘, from a Kanif window) swaps the tools for them, the panel widening to 420 pt; General, Capture, Tools. While a folder is chosen in Capture, the panel stays open. Each opening of the panel starts on the tools.
- **Settings › Tools**: each tool has its switch; off, it leaves the panel, and its name here turns gray (readable), so the list says at a glance what the panel holds. Order: Default (Kanif's, in groups) or Custom (yours, with separators where you put them: Add Separator in the footer, ⊖ on the separator to remove it). In Custom, every line moves, separators included: dragged by its name (`ReorderList`), never by its switch or its ⊖, alone or with the lines selected (as in the Finder: a click, ⌘, ⇧; ⌘A takes them all, Delete removes the separators among them, Esc lets go of the selection before it closes the settings); no arrows, VoiceOver has the moves as actions. A new separator comes selected. Nothing is selected as the panel opens. A tool switched off keeps its place in the Custom order. The list scrolls past eight lines and a half.
- **Each tool keeps its own in its window**, the Color Picker included: the gear puts them in the place of everything under the title, and the title says so.

## Color Picker

- **Three tabs of the same height** (the window doesn't move from one to the next): Color, Palette, Contrast; View › ⌘1, ⌘2, ⌘3. The title bar holds the gear only. A pick with the window closed copies the color and opens Color; with the window open, it goes where one is looking: the color on show, or the palette's checked block. ⌘Z takes back a palette change, a color tried, a background.
- **One color on show**: the one in Color, the text in Contrast, the palette's block clicked last. Trying a color (a step of a band, or « Use #… » in Contrast) changes it without losing the one it came from: Color's footer says « Tried from #… », with Restore.
- **Color**: the tile (its code to type over, the eyedropper), the six values (a click copies), the bands (Scale, Tints, Shades, Tones, Harmony, History); in the footer Restore and Add to Palette.
- **Palette**: 2 to 8 vertical blocks sharing the width (`ReorderStrip`), each with its lock at the top and its code at the bottom (11 pt past six blocks), a check on the ones checked; ⊖ under the pointer, Delete or Remove takes one away, never below two; + adds a color that goes with the others. Under the blocks, their shades, half and half with them: two lighter, two darker, a click puts one in the block's place. Pick and Open Image… (or an image dropped on the window) above; an image open takes the shades' place, a mark where each color was found, a click in it takes the color under the pointer. Generate (space bar) redraws the blocks not locked. Saved Palettes are macOS's color lists (~/Library/Colors): the Colors panel of other apps shows them too. Footer: Copy as (CSS Variables, HEX List, RGB List), Save…, Copy. 12 pt between every zone of the page.
- **Contrast**: one card painted in the background color, the text written on it in the color, the two colors as chips on it (Background opens white, black, the palette, the history). Under it, « Readable for » and the ratio, then one line per use, in words: Large titles (3:1), Body text (4.5:1), Small print (7:1). A use that reads says so; one that doesn't offers « Use #… », the nearest color in the text's own hue that does (Body text's button blue).

## QR Code

- **One row, QR Code…, its value Read or Create**: what a click does, and the tab its window shows (as the Media tools' value). Read reads the screen at once; Create opens the window on Create. Choosing in the value does it at once.
- **Two tabs read the same way**, in the Media tools' width: what comes in at the top, the picture (186 pt, the same in both), what it says, what to do with it in the footer.
- **Read**: Read on Screen… and Open Image… (as Pick and Open Image… in the palette). Empty, a drop zone whose click reads the screen; a picture dropped or pasted is read. One code per reading, the largest; what it says is copied at once (« Copied » on its button), as Pick Color and Extract Text copy what they find. « Link » for an http(s) address with a site, the site in large, the whole address, Copy Link and Open ↗; « Text » and Copy Text otherwise. Nothing opens by itself, and nothing is kept once the window closes.
- **Create**: « Link or text » and its field at the top, room for two lines from the start (the window doesn't move while typing); the code, or the drop zone (a link dragged from a browser fills the field); in the footer the format, PNG · 990 px or SVG, beside Copy and Save…, which follow it (as Copy as in the palette).

Adding files: drop them, Add files…, or ⌘O.

## Motion

Three springs (Fluid Functionalism): `fast` 0.08 s (hover, presses), `moderate` 0.16 s (state changes), `slow` 0.24 s with 0.12 bounce (what changes size or colour). The bigger it is, the slower. Rolling digits for percentages. The menu bar panel's size, between the tools and the wider settings, changes in one spring, soft and slightly elastic (`KanifUI.panelSpring`: 0.42 s, bounce 0.25, about 3 % past the end, settled in half a second), width and height together, frame by frame, its content faded out meanwhile; AppKit's own animations stop dead on their target, they can't do that. Two rules keep its edges still while it moves: one background only, drawn by AppKit with the frame (never a second one in SwiftUI, which follows a frame later and flickers on the edges), and every frame on whole points, the width two at a time, so that its centre never moves. The menus of the values move on the same engine (`PanelMotion`), from the value rather than the arrow. Changing page takes three steps (`PageSwap`): a 0.12 s fade-out without changing size, then the window takes the new page's height in a single 0.25 s native animation (ease-in-out, the top edge fixed), then a 0.18 s fade-in. Never a step-by-step resize: the window and its content then drift one frame apart, which shows as small jumps. Each step starts on the real end of the one before, never on a timer that guesses it. The panel opens at its size, the first time included: just before it opens, its content is laid out and the panel takes that size. With Reduce Motion, the size changes at once.

## Pictograms and icons

Two separate sets. **In the panel and the windows**: one colour, thin strokes, no tile. The capture targets are drawn in `Tools.swift`; the others are SF Symbols, whose licence allows them in an app's interface. **In the Dock**: Kanif's own tiles (`ToolTiles`, `ToolIcon.swift`, `ToolPictogram.swift`), never an SF Symbol, whose licence forbids them in app icons. The app icon is the cube drawn clean, « Coussin » with white eyes, the felt cube's face (chosen on December 18, 2026; its SVG source and the study in `Kanif-atelier/icone-app-2026-12-18/3-retenue/`): `Resources/AppIcon-1024.png`, made into `AppIcon.icns` by `scripts/make-icon.sh`. The menu bar icon is that cube drawn small in outline (`KanifGlyph.drawCube`, from the Kanif-MenuBar study, direction B): filled, it read as a white square. The cube is 16 pt in a box of 18, as tall as the apps beside it; its edges, its line (1.5 pt) and its eyes fall on whole Retina pixels. A template, which macOS tints as its own icons (black, white, highlighted, dimmed). The update dot sits on its top right corner, its outline stopping 1 pt short of it, clear of the eye.
