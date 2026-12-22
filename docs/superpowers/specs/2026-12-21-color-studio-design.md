# Color Studio: the Color Picker rebuilt from prototype B

2026-12-21. This design replaces two pieces built earlier the same day: the Palette-tab trial (Essai Palette) and the Color / Palette / Contrast row value.

## Why

Each of the Color Picker's three tabs had its own idea of « the color », and its own gestures. Every fix in one tab made another one incoherent.

The user finds Coolors clear, instinctive and ergonomic. He wants Kanif's current capabilities with the same visual and technical efficiency, and more of Coolors' features are welcome.

Prototype B (`~/Documents/Codex/2026-12-21/no/outputs`, « Kanif B - Color Studio ») has the right structure:
- the palette always on top;
- one color chosen in it;
- the tools below working on that color.

B was built as a separate program. It is rebuilt here inside Kanif's own code.

## Decisions (the user's)

### The panel row

- The row is renamed **« Colors… »** (from « Pick Color… »). Its short name is « Colors ». The ellipsis follows DESIGN.md: the tool does several things, like « QR Code… ».
- It has two values, nothing in between:
  - **Pick**: Kanif's loupe, one click. The code is copied, and that's all: nothing opens.
  - **Studio**: opens the Studio, and that's all. No loupe.

### Picking

- **Kanif's own loupe** (the frozen screen) everywhere. Its sRGB fix comes with it: the screen's bytes were read as Generic RGB, which made every color lighter.
- **The Studio's Pick** builds a palette in several clicks, with the plate at the bottom of the screen (built 2026-12-21):
  - each click takes a color;
  - ⌫ removes the last one;
  - ↩ or « Add to Palette » puts them at the end of the palette, and the Studio comes back;
  - Esc cancels.
  - Even a single color takes two gestures (the click, then ↩). That is accepted.

### The strip of colors

- **Its height**: 340 pt on Palette, 100 pt on Color, Adjust and Contrast. B gave Adjust 202 pt, so the tool buttons went up and down.
- **One chosen color**, marked ✓. It is the reference for the tools below. There is no multi-select (no ⌘-click, ⇧-click or ⌘A), and no moving several blocks.
- **In the 340 pt view**:
  - a block's icons show on hover only, as in Coolors, except a closed lock, which stays visible;
  - a block is dragged by its grip zone, never by its body, with the shared reorder engine of Settings › Tools;
  - a block's lights and darks show no codes, only a dot on the reference shade, and they don't close when the pointer leaves the block.
- **In the 100 pt strip**, a block shows what B shows there, and nothing more:
  - its lock;
  - the ✓ of the chosen color;
  - its code, which copies the color when clicked.
  - Edit, shades, eyedropper and trash exist only in the 340 pt view.

### Color's bands

- Scale, Tints, Shades, Tones, Harmony and History show no code on hover. A click tries the color, and its ✓ shows.
- History's swatches are a third closer together: 12 → 8 pt.

### Saved palettes

- They stay Kanif's: macOS color lists, one `.clr` file each in `~/Library/Colors`.
  - macOS's own Colors panel (⇧⌘C in Pages, Keynote, TextEdit, Mail…) shows them.
  - Kanif's Saved Palettes menu reopens them.
- B's private library, with Import and Export Color List…, is not taken.

### Fixes from Codex's review

- The CSS copied is always written with #.
- A contrast ratio is never rounded up to a threshold it misses.
- The palette's name is part of ⌘Z.
- An edited color removes its stale mark on the image.
- A full palette never replaces a color.

## Kept from B (his free brief allowed them)

- Generate (space bar), the locks, and « + » between two colors.
- The image band: its marks can be dragged, and a click adds a color.
- With the image open, the strip is 100 pt high, as in B.
- Adjust: hue, saturation, brightness, warmth.
- The gradient.
- The history of compositions, with undo and redo.
- Contrast's « Try a background ».
- Copy as, and the settings.

## My calls (to correct if wrong)

- **Where each eyedropper's color goes:**
  - the Studio's Pick adds at the end; at 8 colors it refuses, with Color's wording;
  - a block's eyedropper replaces that block;
  - the eyedroppers of Color and of Contrast's text change the chosen color, the one with the ✓;
  - the background's eyedropper changes the background.
- **Pick and Studio replace two settings**, « Open after each pick » and « Copy when picking », so the decision lives in one place. Pick copies in the « Copy format » setting (HEX by default).
- **Closing a block's lights and darks**: a click on a shade, their icon again, or Esc.
- **The window is 632 pt wide** (`KanifUI.Width.color`), as in B, so that the editor and the values fit side by side. It keeps B's height.

## Later, to discuss

- Coolors' other features: color names, color-blindness preview, export to files (ASE, image, SVG).
- Extract Text….

## How

- B's views and model are rebuilt into Kanif's ColorWindow, on Kanif's engines:
  - ToolValue and RowTab for the row;
  - ZoneSelector and PickPlate for the loupe;
  - KanifWindowOwner, KanifUI, KanifMenu, ReorderStrip with its grip, SettingsSwap, Footer, ImageFile.
- B's code is reused only where it already sits on those engines.
- Checks run off screen, with real clicks and drags, and a picture of every state.
- The work is on branch `pick-color`. It is installed in the user's Kanif only when he asks.
