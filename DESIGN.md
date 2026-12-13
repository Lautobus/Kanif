# Kanif · interface base

Kanif is used ten times a day: the interface is calm and quick to read. One list, one blue, small pictograms, hairlines. A window is an assembly of modules (`KanifUI.swift`, `ToolUI.swift`); a new tool is a new combination, not a new design. The reference is the V7 study of December 2026, kept beside the repository in `Kanif-atelier/interface-v7-2026-12-13/` (its decisions are in `conception.md`).

## Panel

- **One list, 248 pt wide, that never moves**: the same tools in the same order, in groups, a hairline between them. No tabs, no recent tools, no icon tiles, no logo. At the top, « Kanif » and the gear, a hairline below. Only the captures have a section title, « Copy, Save & Record »: it says what can be done with each target, which their names don't; it is the title of that section, never of the panel.
- A row is 34 pt: a monochrome pictogram in the colour of the name, the name (15 pt), and for an on/off tool its switch. The row under the pointer, or reached with the arrow keys, turns blue from edge to edge. None is blue as the panel opens.
- **The others come next in the same list, a scroll away**: no click, no second level. The panel is as tall as the tools always visible (Settings › Tools); the next row is cut by the edge and fades, to say there is more, without a scroll bar. A tool is never gone. The arrow keys scroll with the highlight, which stays clear of the fade. Each opening starts at the top.
- A new version shows as « Update to 2.7.0 » left of the gear, and the red dot on the menu bar icon.
- An ellipsis in a name means there is something to choose next.

## Capture: the target, then the result

Choose an area, a window or the screen, then Copy, Save… or Record in the bar beside it. While the bar shows, only the bar acts (and ⌘C, ⌘S, Esc): a click inside the area does nothing, dragging inside moves it. The bar goes under what is chosen, above it when there is no room, inside it at the bottom as a last resort, and leaves while the area moves. Each target can also go straight to one result (Settings › Capture); a click inside an area or Return then confirms, as for Extract Text and Read QR Code. Every selection uses the one engine, `ZoneSelector`.

## Windows

- **Each window has its width** (`KanifUI.Width`); **the height follows the content**. A long list scrolls beyond a maximum height (`CappedScroll`), cut through a row so that it shows.
- One background up to the title: white, or #303135 in dark mode. A hairline under the title, hairlines between the zones. No cards, no second gray.
- 16 pt margins; everything aligns on them. Never tighten rows to make a page fit: let it scroll, or let the window grow.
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
| `SymbolButton` | A small pictogram button (folder, cancel, gear) |
| `SettingRow`, `SwitchRow` | One setting: its name and its control, what it does below when the name doesn't say it. 32 pt apart, in every settings page |
| `SettingSection`, `RowDivider` | A group's title, the hairline between groups |
| `DoneBar` | The bottom of a settings page: the way back |
| `JobList` + `JobRowView` | Files at work: thumbnail, name, one status line with its progress, and the action on the right, always in sight (cancel, Retry, show in the Finder) |
| `DropZone` | Where files are dropped when there is nothing yet. The whole window accepts drops |
| `FolderLine` | The bottom of a file tool: where the results go (a click opens it), and Clear finished |
| `PageSwap`, `SettingsSwap` | Moving from one page to another in the same place, in three steps: the page fades out, the window takes the new page's height, the new page fades in |
| `SameHeightPages` | Tabs of the same height: the window doesn't move between them |
| `fitsWindow()` + `WindowFit` | The window (or the panel) follows its content's height: SwiftUI measures, AppKit resizes, at once or in a single native animation, the top edge fixed; the only one to size the window |
| Colour bands (`Band`, in the Color Picker) | Colours that go together form one unbroken band, only its outer corners round; unrelated ones (the history) stand apart, 8 pt. Under a band, what each step is: a percentage for a mix (white, black or gray), 50 to 950 for a palette with the colour at 500. The HEX code shows under the pointer, and a click copies it |
| `CappedScroll` / `HeightCap` | A scrolling body as tall as its content up to a height. Its height comes out of SwiftUI's layout in one pass: never measured on screen and corrected afterwards |

## Settings

Kanif's are in a window of their own (the panel closes as soon as something else has the focus): General, Capture, Tools. Each tool keeps its own in its window: the gear or ⌘, puts them in the place of everything under the title, the title says so, Done brings the tool back. The Color Picker's come as a sheet. Adding files: drop them, Add files…, or ⌘O.

## Motion

Three springs (Fluid Functionalism): `fast` 0.08 s (hover, presses), `moderate` 0.16 s (state changes), `slow` 0.24 s with 0.12 bounce (what changes size or colour). The bigger it is, the slower. Rolling digits for percentages. Changing page takes three steps (`PageSwap`): a 0.12 s fade-out without changing size, then the window takes the new page's height in a single 0.25 s native animation (ease-in-out, the top edge fixed), then a 0.18 s fade-in. Never a step-by-step resize: the window and its content then drift one frame apart, which shows as small jumps. Each step starts on the real end of the one before, never on a timer that guesses it. The panel's popover opens at the panel's size, the first time included: just before it opens, the panel is laid out and NSPopover is told that size, the only moment it is told one (told nothing, it opens at AppKit's default 320 × 320; told while it shows, it lays its content out again 13 pt to the side for a moment). While it shows, Kanif moves its window itself. With Reduce Motion, the height changes at once.

## Pictograms and icons

Two separate sets. **In the panel and the windows**: one colour, thin strokes, no tile. The capture targets are drawn in `Tools.swift`; the others are SF Symbols, whose licence allows them in an app's interface. **In the Dock**: Kanif's own tiles (`ToolTiles`, `ToolIcon.swift`, `ToolPictogram.swift`), never an SF Symbol, whose licence forbids them in app icons. The menu bar icon and the app icon are the knife (`KanifGlyph.swift`).
