# Color Studio Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild Kanif's Color Picker as the Color Studio of prototype B, inside Kanif's own code, with the user's decisions of 2026-12-21.

**Architecture:**
- One document (`ColorDocument`) holds everything ⌘Z takes back: the palette, the chosen color, the loose color, the background, the image and its marks, and the saved palette's name.
- `ColorWindow` acts on it.
- One window shows it:
  - the palette strip on top (340 pt on Palette, 100 pt otherwise);
  - one row of tools under the strip;
  - below that, the page of the tool that is open: gradient, Color, Adjust, Contrast or image.
- Everything sits on Kanif's engines: ToolValue/RowTab, ZoneSelector/PickPlate, KanifWindowOwner, KanifUI, KanifMenu, ReorderStrip, SettingsSwap, Footer, ImageFile.

**Tech Stack:** Swift 5.9, SwiftUI + AppKit, SwiftPM, Swift Testing (`swift test`).

**Spec:** `docs/superpowers/specs/2026-12-21-color-studio-design.md`.

**Prototype B, read while porting:** `~/Documents/Codex/2026-12-21/no/outputs/Sources/`. Its files are named below as `B/<File>.swift`, with line ranges. Port B's views; never take its program structure:
- `Edition` flags;
- `NSColorSampler`;
- its own session file and library;
- its copies of Kanif's engines.

## Global Constraints

- English interface. Every size, space and margin comes from `KanifUI.Size` / `Glyph` / `Space`; never a number in a view, except a component's own size (DESIGN.md, « Measures »).
- `KanifMenu` for every menu (never a SwiftUI `Menu`). Right-clicks keep macOS's menus.
- Exactly one blue button: Generate, as in B.
- Nothing to read is ever paler than `KanifUI.secondaryColor`, and there is never an opacity on text.
- Panel row: name `Colors…`, short name `Colors`, pictogram unchanged (eyedropper).
  - Values `Pick` / `Studio`, a `RowTab` with key `colors.action`.
  - Fallback `Pick` (my call: the everyday use).
- Window title `Colors`, settings title `Colors Settings`. Kanif's windows are named after their row, as `QR Code`.
- `KanifUI.Width.color = 632`. Strip heights: `340` on Palette, `100` on Color, Adjust, Contrast and with the image open.
- Palette: 0 to 8 colors. Empty at first launch (no starting palette). Nothing ever pushes a color out.
- Saved palettes stay macOS color lists (`ColorWindow.colorLists`, `~/Library/Colors`, `NSColorList`).
- Kanif's loupe only (`ZoneSelector.pickColors`). Never `NSColorSampler`.
- Persistence keys:
  - kept: `colorPicker.palette`, `colorPicker.paletteLocks`, `colorPicker.history`, `colorPicker.historyLimit`, `colorPicker.notation`, `colorPicker.hexStyle`, `colorPicker.variants`, `colorPicker.paletteFormat`, `colorPicker.topLeft`;
  - removed (no migration: Kanif's versions are working ones): `colorPicker.copyWhenPicking`, `colorPicker.openAfterPick`, `colorPicker.tab`.
- Tests follow DEVELOPMENT.md « Tests »:
  - windows far off screen and transparent;
  - real clicks and drags sent to the window (`sendEvent`), never an action called in place of a click;
  - `KanifMenu.testArea` for menus;
  - never the clipboard, the real color lists, a file chooser, a sound, or the user's screen.
- No commit, push or install unless the user asks in the conversation (Kanif's CLAUDE.md). « Checkpoint » below means: the whole suite passes.

## Review Focus

1. **Empty palette.**
   - Color and Contrast still work on the loose color.
   - Space and Generate make 5 colors.
   - ⌫ does nothing.
   - Copy Palette and Save… are unavailable, drawn as DESIGN.md says.
2. **Full palette (8).**
   - Pick refuses before the loupe opens.
   - + and « + » between two colors are unavailable.
   - A pasted code, or a click in the image, refuses with « Palette full · 8 colors ».
   - Nothing is replaced.
3. **Removing the chosen color.**
   - The ✓ goes to its neighbour, or to nothing when the palette is empty.
   - Color and Contrast follow.
   - ⌘Z brings back the color and its ✓.
4. **⌘Z after Generate, an image or loading a saved palette.**
   - It brings back the colors, locks, ✓, image marks and saved name together.
   - The composition history keeps the palette that was replaced.
5. **The tool row never moves.**
   - Between Color, Adjust and Contrast, the tool buttons keep the same frame, and so does the strip.
   - An invalid code typed anywhere beeps and comes back unchanged.

---

### Task 1: The reorder engine — single choice, grip, reach

**Files:**
- Modify: `Sources/Kanif/KanifUI.swift` — `ReorderStrip`, `ReorderHandle`, `ReorderState`, around lines 1461-1720.
- Test: `Tests/KanifTests/ReorderTests.swift` (new).

**Interfaces:**
- Produces:
  - `ReorderStrip(ids:selection:single:move:activate:raised:item:)`. With `single: true`:
    - a press selects only the item pressed;
    - ⌘ and ⇧ are ignored;
    - a drag moves the held item alone.
  - `View.reorderHandle(_ id: String?, grip: GripPlace = .whole)`, with `enum GripPlace { case whole, zone }`.
    - `.zone`: the view it is put on is the only place that takes the item. It draws `ReorderGrip()` centered in it.
    - `.whole` keeps today's behaviour for Settings › Tools.
  - `ReorderGrip`: three bars across the direction of the move, in the item's own ink. Taken from the drag trial of 2026-12-19, `Kanif-atelier/reglages-outils-glisser-2026-12-19/essai/moteur-KanifUI.diff`, without its transitions.
  - `ReorderState.reach: CGFloat = 28`. The next place is reached after `min(0.5, 28 / pitch)` of a pitch.

- [ ] **Step 1: Write `ReorderTests`**
  - `wideItemsMoveAfterReach`:
    - a `ReorderState` with `pitch: 200` and two ids;
    - `changed(id, at: 20, from: 0)` leaves `target == 0`;
    - `changed(id, at: 40, from: 0)` gives `target == 1`.
  - `listRowsStillMoveAtHalf`:
    - `pitch: 34`;
    - a move of 16 leaves `target` unchanged;
    - a move of 18 changes it.
  - `singleChoiceIgnoresCommand`:
    - with `single: true`, a press with ⌘ held on a second id leaves the selection `== [second]`.
- [ ] **Step 2:** `swift test --filter ReorderTests`: FAIL (no `reach`, no `single`).
- [ ] **Step 3:** Implement. The reach rule is the trial's code, already proven: `Kanif-atelier/pick-et-texte-2026-12-21/essai-palette/sources/KanifUI.diff`. Add `single` to `configure` and `pressed`.
- [ ] **Step 4:** `swift test --filter ReorderTests` PASS. Settings › Tools tests still pass. Checkpoint.

### Task 2: The document and its actions

**Files:**
- Modify:
  - `Sources/Kanif/ColorPicker.swift`: `ColorWindow`'s stored state, init, undo, picking, copying, keys.
  - `Sources/Kanif/ColorPalette.swift`: palette actions, `PaletteMaker`, `PaletteImage`, compositions.
- Test: `Tests/KanifTests/ColorStudioTests.swift` (new). It replaces the palette part of `PickColorTests.swift`.

**Interfaces:**
- Produces, in `ColorPicker.swift`:
  ```swift
  struct ColorDocument: Equatable {
      var palette: [Swatch]
      var selected: String?            // the ✓; nil only when the palette is empty or nothing was chosen
      var color: RGBColor              // the chosen color, or the loose color when nothing is chosen
      var source: RGBColor             // what « Tried from » and Restore come back to
      var background: RGBColor
      var marks: [String: CGPoint]     // the image's marks, by swatch id
      var savedName: String?           // the saved palette on show
      var savedColors: [String]?       // its codes as last saved or loaded
  }
  ```
  - On `ColorWindow`:
    - `@Published var doc: ColorDocument`;
    - `@Published var page: Page` (`enum Page { case palette, color, adjust, contrast }`);
    - `@Published var image: PaletteImage?`;
    - `@Published var showingImage: Bool`;
    - `@Published var shadesOf: String?`;
    - `@Published var recent: [[Swatch]]`, at most 12.
  - Every change goes through `record()`, which snapshots `doc` and `image` together.
- Produces, actions (`ColorWindow`):
  - `open(_ page: Page)` (B's `page(_:)`), `select(_ id:)`, `selectOffset(_:)`;
  - `setColor(_:)`, which paints the selected swatch, or sets the loose color when nothing is chosen;
  - `tryColor(_:)`, `restore()`, `setBackground(_:)`, `swap()`;
  - `append(_:) -> Bool`, `insert(between index: Int)`, `remove(_ id:)`, `move(_ ids:, to:)`, `toggleLock(_:)`;
  - `paint(_ id:, _ color:)`, which also removes that swatch's mark;
  - `generate()`, `addSwatch()`, `apply(_ adjustment: Adjustment)`, `restoreRecent(_ index:)`;
  - `take(_ image: NSImage)`, `moveMark(_:to:starting:)`, `addFromImage(_:)`;
  - `paste()`, which takes a code (append), a list of 2 to 8 codes (replace) or an image;
  - `isUnsaved: Bool`.
- Generation: B's `PaletteMaker.make(_:adding:)` (OKLCH) and `RGBColor.mapped`, from `B/ColorMath.swift:276-328`, replace Kanif's `PaletteMaker.colors`.

- [ ] **Step 1: Write `ColorStudioTests`**, one test per Review Focus line 1-4, plus:
  - `selectMovesCheck`: select b, then `doc.selected == b`. There is no multi-check type anymore.
  - `setColorPaintsChosen`: with a palette of 3 and b chosen, `setColor(#FF0000)` makes `palette[1].color == #FF0000` and `color == #FF0000`.
  - `setColorLooseWhenEmpty`: on an empty palette, `setColor(x)` leaves the palette empty and makes `color == x`.
  - `pasteListReplaces`: `"#111111 #222222 #333333"` replaces the palette; ⌘Z brings the old one back.
  - `insertBetweenMixes`: between #000000 and #FFFFFF it inserts the 50 % mix, chosen.
  - `fullNeverReplaces`: with 8 colors, `append` returns false and the palette is unchanged.
- [ ] **Step 2:** `swift test --filter ColorStudioTests`: FAIL.
- [ ] **Step 3:** Implement on B's `Model.swift:12-41, 144-317` and `PaletteImage.swift:109-143`, with these changes:
  - no `checked`, no `Edition`;
  - persistence through Kanif's keys (Global Constraints), not B's session file;
  - no starting palette;
  - `record()` also takes `image`.
- [ ] **Step 4:** PASS. The old palette tests in `PickColorTests` (`paletteTakesThePickedColors`) are removed with the code they test. Checkpoint.

### Task 3: Picking and the panel row

**Files:**
- Modify:
  - `Sources/Kanif/Tools.swift`: the color tool, `colorTab` becomes `colorsAction`.
  - `Sources/Kanif/Capture.swift`: `pickColor`.
  - `Sources/Kanif/ColorPicker.swift`: `pickFromPanel`, `loupe`, the settings.
  - `Sources/Kanif/ZoneSelector.swift` and `Sources/Kanif/CaptureBar.swift`: remove `Gathering.contrast` and its plate states.
  - `SelectionSnapshot`: its states 18-19 go.
- Test: `Tests/KanifTests/PickColorTests.swift`, `Tests/KanifTests/RowTabTests.swift`.

**Interfaces:**
- Consumes: Task 2's `append`, `setColor`, `paint`, `setBackground`.
- Produces:
  - `enum ColorsAction: String, CaseIterable { case pick, studio }` (titles `Pick`, `Studio`);
  - `ColorWindow.row = RowTab<ColorsAction>(key: "colors.action", fallback: .pick)`.
  - The Studio's eyedroppers:
    - `ColorWindow.pickForPalette()`: the loupe with the plate, `room = 8 - count`, refused before the loupe when 0;
    - `pickInto(_ target: PickTarget)` with `enum PickTarget { case swatch(String), chosen, background }`.

- [ ] **Step 1: Tests.**
  - `rowOffersPickAndStudio`: the tool is `Colors…` / `Colors`, and its lines' titles are `["Pick", "Studio"]`.
  - `RowTabTests.theWindowsTabNeverChangesTheRow`: rewritten for `ColorsAction`. Opening the window on any page leaves `ColorWindow.row.current` unchanged.
  - `gatheringOnTheScreen`, `plateSize`, `plateAddClicked`: kept for `.palette` only.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3:** Implement.
  - Pick: `loupe(nil)` takes one color. It is copied in `preferred`, `ToastHUD.shared.show("Copied …", swatch:)` shows it, `remember` keeps it, and nothing opens.
  - Studio: `show()`.
  - Remove the « Copy when picking » and « Open after each pick » settings and their keys.
- [ ] **Step 4:** PASS. `--snapshot-selection` still renders states 14-17. Checkpoint.

### Task 4: Saved palettes and the review's fixes

**Files:**
- Modify: `Sources/Kanif/ColorPalette.swift` (saved palettes, `paletteText`), and the contrast ratio's text (Task 6's file).
- Test: `ColorStudioTests`.

**Interfaces:**
- Produces:
  - `savePalette(named:)`, `save()`, `askToSavePalette()` (Save As…), `renamePalette()`, `deletePalette()`, `newPalette()`, `loadPalette(named:)`;
  - `replacing(_ what: String, then:)`. It asks « Replace the palette? » when `isUnsaved`. The user asked for this warning on 2026-12-21 morning; B relies on ⌘Z and the composition history instead. Keep the warning unless he strikes it.
  - `RGBColor.ratioText(on:) -> String`, truncated to two decimals, never rounded up.
- The working copy of the earlier trial (`essai-palette/sources/ColorPalette.diff`) already has the saved-palette flow. Port it onto `ColorDocument` (name and codes in the document, so ⌘Z takes them back).

- [ ] **Step 1: Tests.**
  - `savedPalettesRoundTrip`: the trial's test `palettes_enregistrees`, pointed at a scratch `colorLists`.
  - `cssAlwaysHasHash`: with `hexStyle = .bare`, `paletteText(.css)` contains `--color-1: #`.
  - `ratioNeverRoundsUp`: a pair measuring 4.496 reads `4.49:1`, and Body text fails.
  - `undoBringsBackName`: load « A », Generate, ⌘Z gives `savedName == "A"` and `isUnsaved == false`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. Checkpoint.

### Task 5: The window, the strip and its blocks

**Files:**
- Modify:
  - `Sources/Kanif/ColorPickerView.swift`: rewritten as the Studio's frame (header, strip, blocks, tool row, footer, settings);
  - `Sources/Kanif/KanifUI.swift`: `Width.color = 632`;
  - `Sources/Kanif/KanifWindows.swift`: `make(…, firstMouse: Bool = false)`. The Studio's window takes a first click, as B's does, so that a click on a color acts while another app is in front.
- Test: `Tests/KanifTests/ColorStudioWindowTests.swift` (new). Off screen, real clicks; a PNG of each state into the test's scratch folder.

**Interfaces:**
- Consumes: Tasks 1-4.
- Produces:
  - `PaletteStrip(model:large:)`, `PaletteBlock(model:swatch:first:last:large:)`;
  - `StudioHeader`, `ToolRow`, `StudioFooter`;
  - the constants `ColorPickerView.stripLarge = 340`, `stripSmall = 100`, `contentHeight = 460` (B's).

Port from:
- `B/Studio.swift:5-114` (layout, tool row);
- `B/PalettePage.swift:4-104` (header, footer), `:210-349` (strip, block), `:351-359` (insert).

With these changes:
- **Strip height:** `large ? 340 : 100` only. B's 202 for Adjust goes.
- **Block, large:**
  - its icons show on hover only: edit, shades, eyedropper, trash;
  - a closed lock stays visible, an open one only on hover;
  - the ✓ shows on the chosen color only;
  - it is taken by a 30 pt grip zone at its top (`reorderHandle(id, grip: .zone)`), never by its body;
  - a click on its body chooses it.
- **Block, small (100 pt):** its lock, the ✓, its code (a click copies). Nothing else, as B.
- **Shades in the block** (large only):
  - `ColorScale.colors`, no codes, a dot on the reference (index 5);
  - a click on a shade paints it and closes;
  - the icon again or Esc closes;
  - leaving the block does **not** close.
- **The strip:** `ReorderStrip(single: true)`.
- **The hint lines:** B's « Hover between colors to insert a shade. » and « Palette full · remove a color to add another. » are kept, as in B.

- [ ] **Step 1: Tests**, each with real clicks:
  - `emptyGenerateClick`: on an empty palette, a click on Generate makes 5 colors.
  - `clickChoosesOne`: a click on block 2 gives `doc.selected == id2`. A ⌘-click on block 3 then gives `doc.selected == id3`, and only block 3 draws ✓.
  - `gripMovesBodyDoesNot`: two blocks. A 60 pt drag on the body keeps the order; a 40 pt drag on the grip swaps them.
  - `toolRowStill`: the frame of the Color button is the same on Color, Adjust and Contrast. The strip is 100 pt on those three and 340 pt on Palette.
  - `smallStripHasNoTools`: on Color, a block shown as hovered (`PaletteBlock.testHover: String?`, a static that only tests set) shows no eyedropper or trash.
  - `shadesStayOpen`: open the shades. A pointer leaving the block leaves `shadesOf` set. A click on shade 300 paints it and clears `shadesOf`.
  - Pictures: empty, 2, 5, 8, hover on 8, shades, image, dark.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. Look at every PNG before going on. Checkpoint.

### Task 6: The tools under the strip

**Files:**
- Create: `Sources/Kanif/ColorTools.swift`. It holds:
  - the Color inspector (editor, values, bands);
  - Adjust;
  - Contrast and Try a background;
  - the gradient;
  - the image band;
  - the right-click `ColorMenu`.
- Modify: `Sources/Kanif/ColorPickerView.swift`, to remove the old Color/Palette/Contrast pages.
- Test: `ColorStudioWindowTests`.

Port from:
- `B/ColorPage.swift:69-432` (inspector, values, bands);
- `B/Editor.swift` (editor, `HexField`, `ChannelField`, `ColorMenu`);
- `B/Studio.swift:116-208` (gradient, Adjust);
- `B/Contrast.swift` (Contrast, Try a background);
- `B/ImageBand.swift`.

With these changes:
- **Bands:**
  - the label under a step never changes on hover (no HEX). DESIGN.md's line « The HEX code shows under the pointer, and a click copies it » changes in Task 7;
  - a click tries the step and its ✓ shows;
  - History's swatches are `Space.s` apart (8 pt).
- **Contrast:** ratios through `ratioText(on:)` (Task 4).
- **Eyedroppers:**
  - the editor's eyedropper → `pickInto(.chosen)`;
  - Contrast's text → `.chosen`;
  - Contrast's background → `.background`.

- [ ] **Step 1: Tests.**
  - `bandLabelIgnoresHover`: the step's label for hovering and not hovering is the same string.
  - `tryShowsCheck`: a click on Scale's 300 gives `color == scale[3]`, and `isRestorable` is true.
  - Pictures: Color, Adjust, Contrast, light and dark.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS, and the PNGs checked. Checkpoint.

### Task 7: The written rules, then the whole suite

**Files:**
- Modify:
  - `README.md`: the `Colors…` row;
  - `DESIGN.md`: the « Color Picker » section becomes « Colors »; also the bands' line, the `ReorderStrip` line (single choice, grip zone), and « the Color Picker is 480 » → 632;
  - `DEVELOPMENT.md`: the Color Picker paragraph, the Files table (`ColorTools.swift`), and `--demo-color`'s views.
- Modify: `ColorWindow.demo(…)`, so that `--demo-color` opens on a page (`palette|color|adjust|contrast|settings`).

- [ ] **Step 1:** Write the docs in the same plain, short style, saying only what the code does.
- [ ] **Step 2:** `swift test`: the whole suite passes. Report the number.
- [ ] **Step 3:** Off-screen renders of every state, light and dark, are put in `Kanif-atelier/pick-et-texte-2026-12-21/studio/`, to show the user.
- [ ] **Step 4:** Stop. Install (`./build.sh`) only when the user asks.
