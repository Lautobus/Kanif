# QR Code…: one tool, one window, like the Media tools

December 19, 2026. The board and the review behind it are kept beside the repository, in `Kanif-atelier/qr-code-une-ligne-2026-12-19/`.

## Why

Read QR Code and Create QR Code were the last two tools built before the panel's grammar settled (a row says where you start, its value what you get; one window built the same way for the Media tools; one copy button, one menu, one footer; « Link » everywhere). They had two rows in two groups, two windows that looked different, a third verb (« Scan again »), a control of their own for several codes, and reading copied nothing, unlike Pick Color and Extract Text.

## What changes

- **The panel**: one row, **QR Code…**, in the Media group under Download Media… and Convert Media…, its value **Read / Create** (`ToolValue`). The value is the window's tab, as for the Media tools. A click on the row does what the value says: **Read** reads the screen at once (the gesture of today, three gestures), **Create** opens the window on Create. Choosing in the value acts at once. Pick Color and Extract Text stay together in their group. The ids `qr-read` and `qr-create` go; the new one is `qr-code` (working versions: no migration, an unknown id is skipped).
- **Reading an image already made**: while the screen is frozen to read (Read QR Code, Extract Text), a plate at the bottom of each screen offers **Open Image…** and ✕ (also ⌘O). It is the capture bar's plate and buttons, a variant of the one selector, not a new engine. Open Image… leaves the frozen screen and opens the Finder on images only; the image is then read as the area would have been.
- **The window, QR Code**, one of Kanif's own (`KanifWindowOwner`), 416 pt wide like the Media windows, no gear (no settings). Two tabs, `SegmentTabs`, **Read** and **Create**, read from top to bottom the same way: what comes in, the picture, what it says, what to do with it.
  - **Read**: on the left of its head **Read on Screen…** and **Open Image…** (the Color Picker's pair, Pick and Image…, which becomes Open Image… there too). Empty, a drop zone: a click reads the screen; an image dropped or pasted (⌘V) is read. Once read: the picture, « Link » or « Text », the site in large and the whole address, or the whole text; in the footer **Copy Link** or **Copy Text** (the window's blue button) and **Open ↗** for an http(s) link with a site. **One code per reading**: the largest of the area or the image. Reading **copies** what the code says (« Copied » on the button), as Pick Color and Extract Text copy what they find. Nothing opens by itself. Nothing is kept once the window closes (a code may hold a Wi-Fi password).
  - **Create**: « Link or text » and its field at the top; the code under it, or a drop zone « Type, paste or drop a link » (a link dragged from a browser fills the field); in the footer, the format as a blue value, **PNG · 990 px** or **SVG**, beside **Copy** and **Save…**, which follow it (as « Copy as » beside Save… in the Color Picker's palette). Dragging the code gives a file of that format.
- **SVG**: the code's modules written as they are, black on white with the four-module margin scanners need, sharp at any size. Copy puts the SVG and a PNG (for the apps that don't read SVG) on the clipboard.
- **Menus** carry no explanation beside their choices, as every menu of Kanif.

## Not done

- No list of the codes found in one area (no other app offers one; one reads the other by selecting it alone).
- No size choice for the PNG (990 px, as today).

## Approaches considered

1. Keep two rows and align the two windows (words, footer, copy on read): least change, but the two tools stay apart from the Media grammar.
2. Read without a window, like Extract Text (copy and a message): least code, but no Open button and no room for a long text.
3. **One row with Read / Create, one window with two tabs** (chosen): the Media grammar, one row less. Reading stays three gestures because a click with Read reads at once; reading an image takes Open Image… on the frozen screen. Three values (Scan, Read, Create) were set aside: two ways of reading beside one of creating, and « Scan » and « Read » say the same thing.

## Left to the builder

The plate's exact place on screens with the Dock on the side, the drop zone's words, the tests (real clicks on the window off screen and on the selector's plate, a private pasteboard so that the user's clipboard is never touched).
