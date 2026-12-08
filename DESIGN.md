# Kanif · window base

A Kanif tool window is an assembly of modules (`KanifUI.swift`, `ToolUI.swift`). A new tool is a new combination, not a new design. The goal: highly functional, modular and pleasant. The menu bar panel follows the same base: title and gear on the gray head, text tabs below (Recent, then one per category; none if "Group tools by category" is off, every tool then on a single page), tiles on the white body, a status line at the bottom, 380 pt.

## Frame

- **380 pt wide** for every window and the panel; **the height follows the content** (a long list scrolls beyond a maximum height, `CappedScroll`).
- **Light gray head** (#F8F8F8, `KanifUI.head`): title on the left, a solid anthracite gear on the right (settings, ⌘,), nothing else. Below it, a single band: tabs, settings or a field. This is where you set things. While the settings show, the band is empty: only its line remains.
- **White body** (`KanifUI.body`): this is where you get things. A single thin line separates the head from the body. No cards, no inner shadows.
- **16 pt margins** on every edge; everything aligns on them (menu text included).
- Corner radii: 6 (thumbnails, swatches), 8 (rows), 10 (color band, drop area).

## Modules

| Module | Use |
|---|---|
| `HeadStrip` + `BandStage` | The head's band: tabs, settings or a field. Empty while the settings show. The window's `PageSwap` drives its `BandStage`, so it empties and fills with the pages |
| `TabStrip` | Text tabs spread across the width (the first on the left margin, the last on the right), the active one in dark semibold, with no pill or underline |
| `SettingMenu` | A setting as text with chevrons ("Format MP4 · H.264") |
| Field + `KanifButtonStyle` | To start from pasted text (a link); anthracite button |
| `GlideList` | Rows with a hover highlight that glides from one row to the next |
| Value list | Label + value, the whole row copies, "Copied ✓" for 2 s in place of the value |
| `JobRowView` | Thumbnail, name, one status line, a 3 pt progress line; the action on hover |
| `EmptyDropState` | An icon, a sentence, a link; the whole window accepts drops |
| `SettingRow` + `RowDivider` | One setting: its name (and what it does) on the left, its native control on the right (switch, menu, button); hairlines between rows |
| `SettingSection` | A discreet subheading (11.5 pt, gray) when a settings page has several groups |
| `PageSwap` | Moving from one page to another in the same place (the panel's categories, the Color Picker's tabs, the settings), in three steps: the page fades out in place, the window takes the new page's height, the new page fades in. Every page stays built, the hidden ones invisible and inert |
| `SettingsSwap` | The gear's `PageSwap`: content ↔ settings |
| `fitsWindow()` + `WindowFit` | The window (or the panel) follows its content's height: SwiftUI measures, AppKit resizes, at once or in a single native animation, the top edge fixed; the only one to size the window |
| `CappedScroll` / `HeightCap` | A scrolling body as tall as its content up to a height, then it scrolls (`CappedScroll` in the tool windows, `HeightCap` under it and under the panel's pages). Its height comes out of SwiftUI's layout in one pass, like the rest of the window: never measured on screen and corrected afterwards, so a window opens at its height and follows its list in step with it |
| `StatusLine` | Only with a list: what is happening, the keyboard tip, the one clean-up action |

## No duplicates

One action, one obvious path. Everywhere the same solid anthracite gear, and everywhere it does the same thing: it replaces the content with the settings, in the same window (never a separate window). The settings take the whole window under the title: the band's tabs, field and menus leave with the content, so nothing on screen does anything but set. The gear brings the content back. In the panel, Kanif's settings; in the Color Picker and in each tool, their own (⌘, does what the gear does). Adding files: drop them, ⌘O, or the empty state's "Choose…" link (no "+" button). Settings: the gear only (no Settings tab).

## Color

Neutral everywhere. The category's color (turquoise for Media) is used only for activity: progress, drops. System green and red only for succeeded / failed.

## Motion

Three springs (Fluid Functionalism): `fast` 0.08 s (hover, presses), `moderate` 0.16 s (state changes), `slow` 0.24 s with 0.12 bounce (what changes size or color). The bigger it is, the slower. Rolling digits for percentages. Changing page (a panel category, a Color Picker tab, the gear) happens in three steps (`PageSwap`): a 0.12 s fade-out without changing size, then the window or the panel takes the new page's height in a single 0.25 s native animation (ease-in-out, the top edge fixed, whatever the two heights), then a 0.18 s fade-in. When the head's band empties or fills (the gear), it follows the same three steps: its tabs or field fade out with the page, the band closes up or opens during the window's move with the same curve, and its content fades in with the next page. Between two tabs it doesn't move. Never a step-by-step resize: the window and its content then drift one frame apart, which shows as small jumps. Never two pages visible on top of each other. Each step starts on the real end of the one before (the end of its animation, never a timer that guesses it). The panel's popover opens at the panel's size, the first time included: just before it opens, the panel is laid out and NSPopover is told that size, the only moment it is told one (told nothing, it opens at AppKit's default 320 × 320; told while it shows, it lays its content out again 13 pt to the side for a moment). While it shows, Kanif moves its window itself. With Reduce Motion, the height changes at once.

## Dock

Each tool app has its own Dock icon, drawn from its tile in the panel (the same pictograms). Dropping on it: see "Tool apps" in [DEVELOPMENT.md](DEVELOPMENT.md).
