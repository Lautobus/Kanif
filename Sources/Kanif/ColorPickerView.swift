import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Studio's measures, for its views and its tests: the palette strip on top (340 pt with the
/// palette alone, 100 pt under a tool or the image), the tool row under it, which never moves
/// between Color, Adjust and Contrast, then the page of the tool. The window's height never changes.
enum StudioLayout {
    static let contentWidth = KanifUI.Width.color
    static let margin = KanifUI.Space.margin
    static let stripWidth = contentWidth - 2 * margin
    static let header: CGFloat = 26
    /// Under the title's hairline: the header.
    static let headerTop = 1 + KanifUI.Space.m
    static let stripTop = headerTop + header + KanifUI.Space.m
    static let stripLarge: CGFloat = 340
    static let stripSmall: CGFloat = 100
    static let toolRow: CGFloat = 30
    /// The strip, the tool row and the page under them, together (prototype B's).
    static let body: CGFloat = 460
    /// A large block is taken by this band at its top, the grip in its middle.
    static let gripZone: CGFloat = 30
    /// Color, Adjust, Contrast: one width each, so that the row never shifts.
    static let modeButton: CGFloat = 96
    static let modeGap = KanifUI.Space.s
    /// A large block's tools, in its middle under the pointer.
    static let tool: CGFloat = 28
    static let toolGap = KanifUI.Space.xs
}

/// The Studio's window: its settings swap in its place (the gear or ⌘,), an image dropped anywhere
/// takes its colors, a short word shows at the top for 2 s.
struct ColorPickerView: View {
    @ObservedObject var model: ColorWindow
    @State private var targeted = false

    var body: some View {
        SettingsSwap(showing: model.showingSettings) {
            ColorSettings(model: model)
        } content: {
            Studio(model: model)
        }
        .frame(width: StudioLayout.contentWidth)
        .overlay(alignment: .top) {
            if let message = model.message {
                Text(message)
                    .font(.system(size: KanifUI.Size.secondary, weight: .medium))
                    .foregroundStyle(KanifUI.inkColor)
                    .padding(.horizontal, KanifUI.Space.m)
                    .frame(height: 30)
                    .background(Capsule().fill(KanifUI.bodyColor).shadow(color: .black.opacity(0.18), radius: 5, y: 2))
                    .overlay(Capsule().strokeBorder(KanifUI.lineColor))
                    .padding(.top, KanifUI.Space.s)
                    .allowsHitTesting(false)
            }
        }
        .kanifInk()
        .dropHighlight(targeted && !model.showingSettings)
        .onDrop(of: [.fileURL, .image], isTargeted: $targeted) { model.receive($0) }
    }
}

/// The strip stays where it is; a tool or the image takes room from its height, never the window's.
private struct Studio: View {
    @ObservedObject var model: ColorWindow
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var imageOpen: Bool { model.page == .palette && model.image != nil && model.showingImage }
    private var large: Bool { model.page == .palette && !imageOpen }

    var body: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            StudioHeader(model: model)
                .frame(height: StudioLayout.header)
                .padding(.top, KanifUI.Space.m)
                .padding(.horizontal, StudioLayout.margin)
            VStack(spacing: KanifUI.Space.m) {
                PaletteStrip(model: model, large: large)
                    .frame(height: large ? StudioLayout.stripLarge : StudioLayout.stripSmall)
                    .animation(reduced ? nil : KanifUI.moderate, value: large)
                ToolRow(model: model, imageOpen: imageOpen)
                    .frame(height: StudioLayout.toolRow)
                page
            }
            .frame(height: StudioLayout.body, alignment: .top)
            .padding(.top, KanifUI.Space.m)
            .padding(.horizontal, StudioLayout.margin)
            StudioFooter(model: model)
                .padding(.top, KanifUI.Space.xs)
        }
        // A click beside a field ends the typing.
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { model.window?.makeFirstResponder(nil) })
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .palette:
            if imageOpen, let image = model.image {
                VStack(alignment: .leading, spacing: KanifUI.Space.s) {
                    ImageBand(model: model, sample: image,
                              height: StudioLayout.body - StudioLayout.stripSmall - StudioLayout.toolRow - 2 * KanifUI.Space.m
                                  - KanifUI.Space.s - 26)
                    Text("Click the image to add the color under the pointer · drag a mark to change its color.")
                        .font(.system(size: KanifUI.Size.secondary))
                        .foregroundStyle(KanifUI.secondaryColor)
                        .frame(height: 26)
                }
            } else {
                GradientPreview(model: model)
            }
        case .color:
            VStack(spacing: KanifUI.Space.s) {
                HStack(alignment: .top, spacing: KanifUI.Space.xl) {
                    ColorEditor(start: model.color, inline: true, set: { model.editColor($0) },
                                pick: { Task { await model.pickInto(.chosen) } }, begin: model.record)
                        .id(model.doc.selected)
                    VStack(spacing: 0) {
                        ForEach(ColorNotation.allCases) { ValueRow(notation: $0, model: model) }
                    }
                }
                VariantsBar(model: model)
            }
        case .adjust:
            Adjustments(model: model)
        case .contrast:
            HStack(alignment: .top, spacing: KanifUI.Space.l) {
                ContrastPage(model: model)
                KanifUI.lineColor.frame(width: 1)
                PairOptions(model: model).frame(width: 193)
            }
        }
    }
}

// MARK: - Header and footer

/// The palette as a whole: what fills it (Generate and its method, Pick, Image…, +), the history of
/// compositions, undo and redo, and the saved palettes. Pick and Image… are words, as sources: the
/// eyedropper is the chosen color's (Edit Color, Contrast).
private struct StudioHeader: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        HStack(spacing: KanifUI.Space.s) {
            Button {
                model.window?.makeFirstResponder(nil)
                model.generate()
            } label: {
                HStack(spacing: KanifUI.Space.s) {
                    Image(systemName: "shuffle")
                    Text("Generate")
                }
            }
            .buttonStyle(KanifButtonStyle(prominent: true))
            .disabled(!model.canGenerate)
            .help(model.canGenerate ? "New colors for the ones not locked (space bar)" : "Unlock a color first")
            MenuValue(label: "Generate method", text: model.generateMethod.title, size: KanifUI.Size.secondary,
                      help: "How Generate and + place their hues: at random (Auto), or in a harmony") {
                MenuLine.choices(GenerateMethod.allCases, $model.generateMethod, title: \.title)
            }
            .fixedSize()
            Button("Pick") {
                Task { await model.pickForPalette() }
            }
            .disabled(!model.canAddSwatch)
            .help(model.canAddSwatch ? "Take colors on the screen, click after click (↩)" : "Palette full · 8 colors")
            Button("Image…") { model.openImage() }
                .help("Take the main colors of an image (or drop one on the window)")
            SymbolButton(symbol: "plus", help: "Add a color that goes with the others") { model.addSwatch() }
                .disabled(!model.canAddSwatch)
            Spacer(minLength: KanifUI.Space.s)
            Recents(model: model)
            SymbolButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)") { model.undo.undo() }
                .disabled(!model.undo.canUndo)
            SymbolButton(symbol: "arrow.uturn.forward", help: "Redo (⇧⌘Z)") { model.undo.redo() }
                .disabled(!model.undo.canRedo)
            Spacer(minLength: KanifUI.Space.s)
            SavedPalettesMenu(model: model).layoutPriority(-1)
        }
        .buttonStyle(KanifButtonStyle(prominent: false))
    }
}

/// The palettes kept in macOS's color lists: the one on show by its name, the others to open, and
/// what is done to the one on show.
private struct SavedPalettesMenu: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        let name = model.doc.savedName
        MenuValue(label: "Saved Palettes", text: shown(name), symbol: "folder", size: KanifUI.Size.secondary,
                  help: "Palettes kept in macOS's color lists, also in the Colors panel of Pages, Keynote, TextEdit…") {
            var lines: [MenuLine] = [.action("New Palette") { model.newPalette() }]
            if !model.palette.isEmpty { lines.append(.action("Save As…") { model.askToSavePalette() }) }
            if let name {
                lines += [.action("Rename “\(name)”…") { model.renamePalette() }, .action("Delete “\(name)”…") { model.deletePalette() }]
            }
            lines += [.divider, .header(model.savedPalettes.isEmpty ? "No saved palettes" : "Saved Palettes")]
            lines += model.savedPalettes.map { saved in .choice(saved, chosen: saved == name) { model.loadPalette(named: saved) } }
            lines += [.divider, .action("Show in Finder") { model.showColorLists() }]
            return lines
        }
        .fixedSize()
    }

    /// The saved palette on show, by its name when it holds whole.
    private func shown(_ name: String?) -> String {
        guard let name else { return "Palettes" }
        let width = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: KanifUI.Size.secondary, weight: .medium)]).width
        return width > 110 ? "Palettes" : name
    }
}

/// Copy as, how many colors, Save, Copy Palette.
private struct StudioFooter: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        Footer {
            MenuValue(label: "Copy as", text: model.paletteFormat.title, lead: "Copy as", size: KanifUI.Size.secondary, edge: .leading) {
                MenuLine.choices(PaletteFormat.allCases, $model.paletteFormat, title: \.title)
            }
            .fixedSize()
        } trailing: {
            Text("\(model.palette.count) / \(ColorWindow.paletteSizes.upperBound)")
                .monospacedDigit()
                .font(.system(size: KanifUI.Size.caption))
                .foregroundStyle(KanifUI.secondaryColor)
                .padding(.trailing, KanifUI.Space.s)
            if let name = model.doc.savedName {
                Button("Save") { model.save() }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                    .disabled(!model.isUnsaved)
                    .help(model.isUnsaved ? "Update “\(name)” with these colors" : "“\(name)” is saved as it is")
            } else {
                Button("Save…") { model.askToSavePalette() }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                    .disabled(model.palette.isEmpty)
                    .help("Keep it in macOS's color lists")
            }
            CopyButton(title: "Copy Palette", copied: model.lastCopied == "palette", prominent: false) { model.copyPalette() }
                .disabled(model.palette.isEmpty)
        }
    }
}

// MARK: - The tool row

/// The chosen color and its code (to type over on the palette's page); Restore after a try; the
/// image; Edit Color, Adjust and Contrast, always in the same place. What is done to a color
/// (duplicate, remove…) is on its block, and in its right-click.
private struct ToolRow: View {
    @ObservedObject var model: ColorWindow
    let imageOpen: Bool

    var body: some View {
        HStack(spacing: KanifUI.Space.m) {
            if let item = model.active {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(item.color.color).frame(width: 22, height: 22)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(KanifUI.lineColor))
                if model.page == .palette {
                    HexField(name: "Chosen color", color: item.color, text: model.hex(item.color), size: KanifUI.Size.body,
                             refused: { model.notify("Enter HEX or RGB") }) {
                        model.setColor($0)
                        model.remember($0)
                    }
                    .frame(width: 80)
                    .id(item.id)
                } else {
                    Text("Color \((model.palette.firstIndex(of: item) ?? 0) + 1)")
                        .font(.system(size: KanifUI.Size.secondary, weight: .medium))
                }
            } else {
                Button("Add Current Color") { model.append(model.color) }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                    .disabled(!model.canAddSwatch)
            }
            Spacer(minLength: 0)
            if model.isRestorable, model.page == .color {
                Button("Restore") { model.restore() }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                    .help("Back to \(model.hex(model.source))")
            } else if model.image != nil {
                SymbolButton(symbol: "photo", help: "Show or hide the image", selected: imageOpen) {
                    let opening = !imageOpen
                    model.open(.palette)
                    model.showingImage = opening
                }
            }
            HStack(spacing: StudioLayout.modeGap) {
                mode("Edit Color", "slider.horizontal.3", .color)
                mode("Adjust", "sun.max", .adjust)
                mode("Contrast", "circle.lefthalf.filled", .contrast)
            }
        }
    }

    /// A tool: open, it is lit; clicked again (or Esc), back to the palette.
    private func mode(_ title: String, _ symbol: String, _ page: ColorWindow.Page) -> some View {
        let on = model.page == page
        return Button {
            model.showingImage = false
            model.open(on ? .palette : page)
        } label: {
            HStack(spacing: KanifUI.Space.s) {
                Image(systemName: symbol).font(.system(size: KanifUI.Glyph.small))
                Text(title)
            }
        }
        .buttonStyle(ModeStyle(on: on))
        .disabled(!model.canOpen(page))
        .help(on ? "Back to the palette (Esc)" : title)
    }
}

/// Color, Adjust, Contrast: one width each; open, lit blue; unavailable, as every button of Kanif
/// (no fill, a line around a gray name, never dimmed).
private struct ModeStyle: ButtonStyle {
    let on: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        configuration.label
            .font(.system(size: KanifUI.Size.secondary, weight: .medium))
            .foregroundStyle(!enabled ? KanifUI.secondaryColor : on ? KanifUI.accentColor : KanifUI.inkColor)
            .frame(width: StudioLayout.modeButton, height: 26)
            .background(shape.fill(!enabled ? .clear : on ? KanifUI.rowSelectionColor : KanifUI.softColor))
            .overlay { if !enabled { shape.strokeBorder(KanifUI.lineColor, lineWidth: 1) } }
            .overlay(shape.fill(Color.black.opacity(configuration.isPressed ? 0.12 : 0)))
            .contentShape(shape)
    }
}

// MARK: - The strip

/// The palette's colors side by side, one chosen (✓). Empty: what brings colors. Under the pointer,
/// « + » between two colors inserts their mix.
private struct PaletteStrip: View {
    @ObservedObject var model: ColorWindow
    let large: Bool
    @State private var hoverGap: Int?

    var body: some View {
        let items = model.palette
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        if items.isEmpty {
            VStack(spacing: KanifUI.Space.m) {
                Image(systemName: "paintpalette").font(.system(size: KanifUI.Glyph.medium, weight: .light))
                Text("Press Space to generate a palette").font(.system(size: KanifUI.Size.body, weight: .medium))
                Text("Pick a color, paste a code (⌘V) or drop an image here.").font(.system(size: KanifUI.Size.secondary))
                    .foregroundStyle(KanifUI.secondaryColor)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(shape.fill(KanifUI.softColor))
            .contentShape(shape)
            .onTapGesture { model.generate() }
        } else {
            ReorderStrip(ids: items.map(\.id),
                         selection: Binding(get: { Set([model.doc.selected].compactMap { $0 }) },
                                            set: { chosen in if let id = chosen.first { model.select(id) } }),
                         single: true, move: { model.move($0, to: $1) }) { id in
                if let index = items.firstIndex(where: { $0.id == id }) {
                    PaletteBlock(model: model, swatch: items[index], first: index == 0, last: index == items.count - 1, large: large)
                }
            }
            .overlay(shape.strokeBorder(KanifUI.lineColor).allowsHitTesting(false))
            .overlay {
                if model.canAddSwatch, items.count > 1 {
                    GeometryReader { proxy in
                        ForEach(1..<items.count, id: \.self) { gap in
                            Button {
                                model.insert(between: gap)
                                hoverGap = nil
                            } label: {
                                Image(systemName: "plus").font(.system(size: KanifUI.Glyph.small, weight: .medium))
                                    .foregroundStyle(KanifUI.inkColor)
                                    .frame(width: 24, height: 24)
                                    .background(Circle().fill(KanifUI.bodyColor).shadow(color: .black.opacity(0.18), radius: 3))
                                    .opacity(hoverGap == gap ? 1 : 0)
                                    .frame(width: 24, height: proxy.size.height * 0.68)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Insert the mix of these two colors")
                            .onHover { if $0 { hoverGap = gap } else if hoverGap == gap { hoverGap = nil } }
                            .position(x: proxy.size.width * CGFloat(gap) / CGFloat(items.count), y: proxy.size.height / 2)
                        }
                    }
                }
            }
        }
    }
}

/// A block of the palette. A click chooses it (✓). Large (340 pt): taken by the band at its top,
/// alone there, its grip under the pointer; under the pointer too, in its middle, its tools: lock,
/// shades, duplicate, trash (a shut lock shows without the pointer, in its place).
/// Small (100 pt): its lock, the ✓, its code, as in prototype B. Its code at the bottom copies it.
struct PaletteBlock: View {
    /// Tests only: the block drawn as if under the pointer.
    nonisolated(unsafe) static var testHover: String?

    @ObservedObject var model: ColorWindow
    let swatch: Swatch
    let first: Bool
    let last: Bool
    let large: Bool
    @Environment(\.reorderLifted) private var lifted
    @State private var pointerOver = false

    private var hovering: Bool { pointerOver || Self.testHover == swatch.id }

    var body: some View {
        let id = swatch.id
        let chosen = model.doc.selected == id
        let ink = swatch.color.prefersDarkText ? Color.black : Color.white
        let r: CGFloat = 10
        let shape = UnevenRoundedRectangle(topLeadingRadius: first || lifted ? r : 0, bottomLeadingRadius: first || lifted ? r : 0,
                                           bottomTrailingRadius: last || lifted ? r : 0, topTrailingRadius: last || lifted ? r : 0,
                                           style: .continuous)
        let showsTools = large && hovering && !lifted && model.shadesOf != id
        ZStack {
            shape.fill(swatch.color.color)
                .contentShape(shape)
                .onTapGesture { model.select(id) }
                .accessibilityLabel(model.hex(swatch.color) + (swatch.locked ? ", locked" : "") + (chosen ? ", chosen" : ""))
                .accessibilityAddTraits(.isButton)
            VStack(spacing: 0) {
                if large {
                    Color.clear
                        .frame(height: StudioLayout.gripZone)
                        .contentShape(Rectangle())
                        .reorderHandle(model.palette.count > 1 ? id : nil, grip: .zone(shown: hovering || lifted))
                        .help("Drag to move this color")
                } else {
                    lock
                }
                Spacer(minLength: 0)
                code
            }
            .padding(.bottom, KanifUI.Space.xs)
            if large, !lifted, model.shadesOf != id {
                // The tools under the pointer; without it, only a shut lock, in its own place.
                VStack(spacing: StudioLayout.toolGap) {
                    lock.opacity(showsTools || swatch.locked ? 1 : 0).allowsHitTesting(showsTools || swatch.locked)
                    Group {
                        tool("rectangle.split.3x1", "Its shades, from 50 to 950") { model.shadesOf = id }
                        tool("plus.square.on.square", "Duplicate: a copy beside it, to start a variant") { model.duplicate(id) }
                        tool("trash", "Remove this color") { model.remove(id) }
                    }
                    .opacity(showsTools ? 1 : 0)
                    .allowsHitTesting(showsTools)
                }
            }
            if chosen, !showsTools, model.shadesOf != id {
                Image(systemName: "checkmark").font(.system(size: KanifUI.Glyph.regular, weight: .semibold)).allowsHitTesting(false)
            }
            if large, model.shadesOf == id {
                Shades(model: model, swatch: swatch).clipShape(shape)
            }
        }
        .foregroundStyle(ink)
        .onHover { pointerOver = $0 }
        .contextMenu {
            ColorMenu(model: model, color: swatch.color, id: id, all: model.palette.map(\.color))
            Divider()
            Button(swatch.locked ? "Unlock" : "Lock") { model.toggleLock(id) }
            Button("Duplicate") { model.duplicate(id) }
            Button("Remove") { model.remove(id) }
        }
    }

    private var lock: some View {
        tool(swatch.locked ? "lock.fill" : "lock.open", swatch.locked ? "Unlock: Generate may change it" : "Lock: Generate keeps it") {
            model.toggleLock(swatch.id)
        }
    }

    /// Its code: a click copies it.
    private var code: some View {
        let copied = model.lastCopied == swatch.id
        return Button { model.copy(swatch.color, id: swatch.id) } label: {
            Text(copied ? "Copied" : model.hex(swatch.color))
                .font(.system(size: model.palette.count > 6 ? KanifUI.Size.secondary : KanifUI.Size.body,
                              weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Copy \(model.text(model.preferred, swatch.color))")
    }

    private func tool(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: large ? KanifUI.Glyph.regular : KanifUI.Glyph.small))
                .frame(width: StudioLayout.tool, height: StudioLayout.tool)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel("\(help), \(swatch.color.hex)")
    }
}

/// A block's lights and darks in its place: Color's Scale, no codes, a dot on the color itself and
/// a second one, at 60 %, on the shade under the pointer (the one a click would take). A click
/// paints the block and closes them; the color itself, or Esc, closes them; the pointer leaving the
/// block doesn't.
struct Shades: View {
    /// Tests only: the step drawn as if under the pointer.
    nonisolated(unsafe) static var testHoverStep: Int?

    @ObservedObject var model: ColorWindow
    let swatch: Swatch
    @State private var hovered: Int?

    var body: some View {
        let colors = ColorScale.colors(swatch.color)
        let pointed = hovered ?? Self.testHoverStep
        VStack(spacing: 0) {
            ForEach(colors.indices, id: \.self) { i in
                Button {
                    if i != ColorScale.reference { model.paint(swatch.id, colors[i]) }
                    model.shadesOf = nil
                } label: {
                    let dot = colors[i].prefersDarkText ? Color.black.opacity(0.75) : Color.white
                    colors[i].color
                        .overlay {
                            if i == ColorScale.reference {
                                Circle().fill(dot).frame(width: 6, height: 6)
                            } else if i == pointed {
                                Circle().fill(dot).frame(width: 6, height: 6).opacity(0.6)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside { hovered = i } else if hovered == i { hovered = nil }
                }
                .help(i == ColorScale.reference ? "The color itself: close" : "\(ColorScale.names[i]): a click puts it in the block's place")
                .accessibilityLabel("\(ColorScale.names[i]), \(model.hex(colors[i]))")
            }
        }
    }
}

// MARK: - Settings

/// In the place of the Studio (the gear or ⌘,; the gear again or Esc to go back).
struct ColorSettings: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1).padding(.bottom, KanifUI.Space.s)
            SettingRow("Copy format") {
                ValuePicker("Copy format", selection: $model.preferred, options: ColorNotation.allCases, title: \.title)
            }
            SettingRow("HEX style") {
                ValuePicker("HEX style", selection: $model.hexStyle, options: HexStyle.allCases, title: \.title)
            }
            SettingRow("History limit") {
                ValuePicker("History limit", selection: $model.historyLimit, options: ColorWindow.historyLimits) { "\($0) colors" }
            }
        }
        .padding(.bottom, KanifUI.Space.l)
        .onExitCommand { model.showingSettings = false }
    }
}
