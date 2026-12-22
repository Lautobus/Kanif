# Pick Color… : Color / Palette / Contrast — design

Approved by the user on 2026-12-21 from the boards in `Kanif-atelier/pick-et-texte-2026-12-21/` (board 1, option « la plaque en bas »). Extract Text… waits (translation undecided).

## Intent

Pick Color was the last capture-like tool without a value at the end of its row. The value says what the pick is for, in the words of the Color Picker's three tabs: **Color**, **Palette**, **Contrast**. Choosing in its menu picks at once and is kept (as captures, Media, QR Code). Today Palette and Contrast hide inside the window; the row shows them, and each gets a real gesture on the screen.

## Behaviour

- **Color** — as today: one click, copied (per the gear's Copy when picking / Open after each pick), the window on Color.
- **Palette** — the loupe stays: each click takes a color, ⌫ removes the last, ↩ or **Add to Palette** on the plate adds them and opens the window on Palette, Esc cancels everything. Each color goes at the end of the palette; when the palette is full (8 blocks, Kanif's limit), the oldest unlocked block makes room. Locked blocks never move, a color just taken is never pushed out: at most 8 − locked colors per gesture. One ⌘Z takes it all back.
- **Contrast** — two clicks, the text then its background (↩ is a click, ⌫ goes back); after the second the window opens on Contrast with these two colors.
- The value is the window's tab, kept between launches (`colorPicker.tab`): switching tabs in the window changes the row's value, as Media and QR Code.
- The window's own Pick buttons (eyedropper, Pick, the chips) keep their single-pick role.

## One engine (the user's rule)

- Value: `ToolValue` like `qrTab` / `mediaTab`; Kanif's menu.
- Screen: the one `ZoneSelector`, pick mode, now able to take several colors (`pickColors`); its hint pill says the keys.
- Plate: at the bottom of each screen like Open Image…'s, built from `BarButton`, `BarDivider`, `.plate()`, `BarHost`. Palette: the colors taken, then Add to Palette (prominent) and ✕. Contrast: Text → Background slots, the one waiting outlined, then ✕.
- Window: the existing palette, contrast, undo and history; no new window.

## Tests (off screen only)

Pure logic (palette rule, selector gathering), the row's menu lines, a real click on the plate's button in an off-screen window, and `--snapshot-selection` renders of the plate states. Nothing opens on the user's screen; no install without his go.
