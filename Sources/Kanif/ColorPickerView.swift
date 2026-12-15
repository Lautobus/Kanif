import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Color Picker's window, in three tabs of the same height (the window doesn't move from one
/// to the next): Color, the color on show, its values and the colors that go with it; Palette, 2 to
/// 8 colors built together; Contrast, the color as text on a background, and what it reads for.
struct ColorPickerView: View {
    @ObservedObject var model: ColorWindow

    /// Inside the margins.
    static let inner = KanifUI.Width.color - 2 * KanifUI.Space.margin
    /// Each tab's page, as tall as the tallest one.
    static let pageHeight: CGFloat = 396

    var body: some View {
        // The gear (or ⌘,) swaps the picker for its settings, in the window, as in every tool.
        SettingsSwap(showing: model.showingSettings) {
            ColorSettings(model: model)
        } content: {
            picker
        }
        .frame(width: KanifUI.Width.color)
        .kanifInk()
        // An image dropped anywhere on the window: its colors make the palette.
        .onDrop(of: [.fileURL, .image], isTargeted: nil) { model.receive($0) }
    }

    private var picker: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            SegmentTabs(tabs: ColorWindow.Tab.allCases, selection: model.tab, title: \.title) { model.tab = $0 }
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.top, KanifUI.Space.s)
                .padding(.bottom, KanifUI.Space.m)
            SameHeightPages(pages: ColorWindow.Tab.allCases, showing: model.tab) { tab in
                switch tab {
                case .color: ColorPage(model: model)
                case .palette: PalettePage(model: model)
                case .contrast: ContrastPage(model: model)
                }
            }
            .frame(height: Self.pageHeight, alignment: .top)
        }
        // A click beside a field ends the typing.
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) })
    }
}

// MARK: - Color

private struct ColorPage: View {
    @ObservedObject var model: ColorWindow
    static let tile: CGFloat = 128

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: KanifUI.Space.l) {
                ColorTile(model: model).frame(width: Self.tile, height: 6 * KanifUI.Space.row)
                VStack(spacing: 0) {
                    ForEach(ColorNotation.allCases) { ValueRow(notation: $0, model: model) }
                }
            }
            .padding(.horizontal, KanifUI.Space.margin)
            RowDivider(spacing: 0).padding(.top, KanifUI.Space.m)
            VariantsBar(model: model)
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.top, KanifUI.Space.s)
            Spacer(minLength: 0)
            Footer {
                // Only once there is something to restore: nothing to read before that.
                if model.isRestorable { Text("Tried from \(model.hex(model.source))").monospacedDigit() }
            } trailing: {
                if model.isRestorable {
                    Button("Restore") { model.restore() }
                        .buttonStyle(KanifButtonStyle(prominent: false))
                        .help("Back to \(model.hex(model.source))")
                }
                Button("Add to Palette") { model.addToPalette(model.color) }
                    .buttonStyle(KanifButtonStyle())
                    .disabled(!model.canAddSwatch)
                    .help(model.canAddSwatch ? "A new block at the end of the palette" : "8 colors at most: remove one first")
            }
        }
    }
}

/// The color on show: its code to type over, and the eyedropper to pick again (↩).
private struct ColorTile: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        let color = model.color
        let ink = color.prefersDarkText ? Color.black : Color.white
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Color").font(.system(size: KanifUI.Size.caption, weight: .medium))
                Spacer()
                Button { model.pickFromMenu(nil) } label: {
                    Image(systemName: "eyedropper").font(.system(size: KanifUI.Glyph.regular, weight: .light))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Pick a new color on the screen (↩)")
                .accessibilityLabel("Pick a color")
                .padding(.trailing, -6)
            }
            .frame(height: 26)
            Spacer(minLength: 0)
            HexField(name: "Color", color: color, text: model.hex(color), size: 20) { model.type($0) }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, KanifUI.Space.l)
        .padding(.top, KanifUI.Space.s)
        .padding(.bottom, KanifUI.Space.l)
        .background(shape.fill(color.color))
        .overlay(shape.strokeBorder(KanifUI.lineColor, lineWidth: 1))
        .animation(KanifUI.slow, value: color)
    }
}

/// A color as text, to type over: #365AE2, 365ae2 or rgb(54, 90, 226). Anything else comes back
/// to what it was.
private struct HexField: View {
    let name: String
    let color: RGBColor
    let text: String
    let size: CGFloat
    let set: (RGBColor) -> Void
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(name, text: $typed)
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(.system(size: size, weight: .semibold).monospacedDigit())
            .focused($focused)
            .onSubmit { focused = false }
            .onChange(of: focused) { _, now in if !now { commit() } }
            .onChange(of: text, initial: true) { _, new in typed = new }
            .accessibilityLabel("\(name), HEX")
    }

    private func commit() {
        guard typed != text else { return }
        if let parsed = RGBColor(parsing: typed), parsed != color { set(parsed) } else if RGBColor(parsing: typed) == nil { NSSound.beep() }
        typed = text
    }
}

// MARK: - Palette

private struct PalettePage: View {
    @ObservedObject var model: ColorWindow
    /// The blocks and their shades share the room half and half.
    static let half: CGFloat = 124
    /// The + column, beside the blocks.
    static let addColumn: CGFloat = 30

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: KanifUI.Space.s) {
                Button { model.pickFromMenu(nil) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eyedropper").font(.system(size: KanifUI.Glyph.small))
                        Text("Pick")
                    }
                }
                .buttonStyle(KanifButtonStyle(prominent: false))
                .help("Pick a color on the screen for the checked block (↩)")
                Button("Image…") { model.openImage() }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                    .help("Take the main colors of an image (or drop one on the window)")
                Spacer()
                SavedPalettesMenu(model: model)
            }
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.bottom, KanifUI.Space.m)
            if let sample = model.sample {
                ImageBand(model: model, sample: sample)
                    .padding(.horizontal, KanifUI.Space.margin)
                    .padding(.bottom, KanifUI.Space.m)
            }
            HStack(spacing: KanifUI.Space.s) {
                ReorderStrip(ids: model.palette.map(\.id), selection: $model.checked,
                             move: { model.placeSwatches($0, at: $1) }, activate: { model.show($0) }) { id in
                    if let index = model.palette.firstIndex(where: { $0.id == id }) {
                        PaletteBlock(model: model, swatch: model.palette[index],
                                     first: index == 0, last: index == model.palette.count - 1)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(KanifUI.lineColor, lineWidth: 1).allowsHitTesting(false))
                Button { model.addSwatch() } label: {
                    Image(systemName: "plus").font(.system(size: KanifUI.Glyph.regular, weight: .light))
                        .foregroundStyle(model.canAddSwatch ? KanifUI.inkColor : KanifUI.secondaryColor)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(KanifUI.softColor))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: Self.addColumn)
                .disabled(!model.canAddSwatch)
                .help(model.canAddSwatch ? "Add a color that goes with the others" : "8 colors at most")
                .accessibilityLabel("Add a color")
            }
            .frame(height: Self.half)
            .padding(.horizontal, KanifUI.Space.margin)
            // With an image open, the image takes the place of the shades.
            if model.sample == nil {
                Shades(model: model).padding(.top, KanifUI.Space.m)
            }
            HStack(spacing: KanifUI.Space.m) {
                Button { model.generate() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "shuffle").font(.system(size: KanifUI.Glyph.small))
                        Text("Generate")
                    }
                }
                .buttonStyle(KanifButtonStyle(prominent: false))
                .help("New colors for the blocks that aren't locked (space bar)")
                Text("Space bar. The locked colors stay.")
                    .font(.system(size: KanifUI.Size.secondary))
                    .foregroundStyle(KanifUI.secondaryColor)
                Spacer()
            }
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.top, KanifUI.Space.m)
            Spacer(minLength: 0)
            Footer {
                Menu {
                    Picker("Copy as", selection: $model.paletteFormat) {
                        ForEach(PaletteFormat.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    HStack(spacing: KanifUI.Space.xs) {
                        Text("Copy as")
                        Text(model.paletteFormat.title).foregroundStyle(KanifUI.accentColor)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: KanifUI.Glyph.tiny))
                            .foregroundStyle(KanifUI.accentColor)
                    }
                    .contentShape(Rectangle())
                }
                .kanifMenu()
                .accessibilityLabel("Copy as")
                .accessibilityValue(model.paletteFormat.title)
            } trailing: {
                Button("Save…") { model.askToSavePalette() }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                    .help("Keep it in macOS's color lists")
                Button(model.lastCopied == "palette" ? "Copied" : "Copy") { model.copyPalette() }
                    .buttonStyle(KanifButtonStyle(minWidth: 64))
            }
        }
    }
}

/// A block of the palette: the color itself, taken and clicked as in the Finder (ReorderStrip); its
/// lock at the top, its code at the bottom, its check when checked; ⊖ under the pointer removes it.
private struct PaletteBlock: View {
    @ObservedObject var model: ColorWindow
    let swatch: Swatch
    let first: Bool
    let last: Bool
    @State private var hovering = false
    @Environment(\.reorderLifted) private var lifted

    var body: some View {
        let ink = swatch.color.prefersDarkText ? Color.black : Color.white
        let r: CGFloat = 10
        let shape = UnevenRoundedRectangle(topLeadingRadius: first || lifted ? r : 0, bottomLeadingRadius: first || lifted ? r : 0,
                                           bottomTrailingRadius: last || lifted ? r : 0, topTrailingRadius: last || lifted ? r : 0,
                                           style: .continuous)
        ZStack {
            shape.fill(swatch.color.color)
                .reorderHandle(swatch.id)
                .accessibilityLabel(model.hex(swatch.color) + (swatch.locked ? ", locked" : ""))
            // The lock and the code hold the block's height; the check and ⊖ sit over it.
            VStack(spacing: 0) {
                Button { model.toggleLock(swatch.id) } label: {
                    Image(systemName: swatch.locked ? "lock.fill" : "lock.open")
                        .font(.system(size: KanifUI.Glyph.small))
                        .opacity(swatch.locked ? 1 : 0.6)
                        .frame(width: 30, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(swatch.locked ? "Unlock: Generate may change it" : "Lock: Generate keeps it")
                .accessibilityLabel(swatch.locked ? "Unlock \(model.hex(swatch.color))" : "Lock \(model.hex(swatch.color))")
                Spacer(minLength: 0)
                Text(String(model.hex(swatch.color).trimmingCharacters(in: CharacterSet(charactersIn: "#"))))
                    .font(.system(size: model.palette.count > 6 ? KanifUI.Size.small : KanifUI.Size.secondary, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
                    .allowsHitTesting(false)
                    .padding(.bottom, KanifUI.Space.m)
            }
            .padding(.top, KanifUI.Space.xs)
            if model.checked.contains(swatch.id) {
                Image(systemName: "checkmark").font(.system(size: KanifUI.Glyph.small, weight: .semibold)).allowsHitTesting(false)
            }
            if hovering, !lifted, model.palette.count > ColorWindow.paletteSizes.lowerBound {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Button { model.removeSwatches([swatch.id]) } label: {
                        Image(systemName: "minus.circle").font(.system(size: KanifUI.Glyph.small))
                            .frame(width: 26, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Remove this color")
                    .accessibilityLabel("Remove \(model.hex(swatch.color))")
                    .padding(.bottom, 30)
                }
            }
        }
        .foregroundStyle(ink)
        .onHover { hovering = $0 }
        .contextMenu {
            ForEach(ColorNotation.allCases) { notation in
                Button("Copy as \(notation.title)") { model.copy(swatch.color, as: notation, id: "swatch.\(swatch.id)") }
            }
            Divider()
            Button(swatch.locked ? "Unlock" : "Lock") { model.toggleLock(swatch.id) }
            Button("Remove") { model.removeSwatches(model.checked.contains(swatch.id) ? model.checked : [swatch.id]) }
                .disabled(model.palette.count <= ColorWindow.paletteSizes.lowerBound)
        }
    }
}

/// Under each block, two lighter and two darker: a click puts one in the block's place.
private struct Shades: View {
    @ObservedObject var model: ColorWindow
    static let steps: [(toward: RGBColor, amount: Double)] = [(.white, 0.5), (.white, 0.25), (.black, 0.25), (.black, 0.5)]

    var body: some View {
        HStack(spacing: KanifUI.Space.s) {
            HStack(spacing: 0) {
                ForEach(model.palette) { swatch in
                    VStack(spacing: 0) {
                        ForEach(Self.steps.indices, id: \.self) { i in
                            let shade = swatch.color.mixed(with: Self.steps[i].toward, Self.steps[i].amount)
                            Button { model.setSwatch(swatch.id, to: shade) } label: {
                                shade.color.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("\(model.hex(shade)): a click puts it in the block's place")
                            .accessibilityLabel("\(i < 2 ? "Lighter" : "Darker") \(model.hex(shade))")
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(KanifUI.lineColor, lineWidth: 1).allowsHitTesting(false))
            // Beside the first row and the last, under the + column.
            VStack(alignment: .leading, spacing: 0) {
                Text("Lighter").fixedSize().frame(height: PalettePage.half / 4)
                Spacer(minLength: 0)
                Text("Darker").fixedSize().frame(height: PalettePage.half / 4)
            }
            .font(.system(size: KanifUI.Size.small))
            .foregroundStyle(KanifUI.secondaryColor)
            .frame(width: PalettePage.addColumn, alignment: .leading)
            .frame(maxHeight: .infinity)
        }
        .frame(height: PalettePage.half)
        .padding(.horizontal, KanifUI.Space.margin)
    }
}

/// The image the palette came from, whole, a mark where each color was found: a click takes the
/// color under it for the checked block.
private struct ImageBand: View {
    @ObservedObject var model: ColorWindow
    let sample: PaletteImage
    static let height: CGFloat = 120

    var body: some View {
        let box = CGSize(width: ColorPickerView.inner, height: Self.height)
        let scale = min(box.width / CGFloat(sample.width), box.height / CGFloat(sample.height))
        let size = CGSize(width: CGFloat(sample.width) * scale, height: CGFloat(sample.height) * scale)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ZStack {
            shape.fill(KanifUI.softColor)
            ZStack(alignment: .topLeading) {
                Image(nsImage: sample.image)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .onTapGesture(coordinateSpace: .local) { point in
                        model.pickInImage(CGPoint(x: point.x / size.width, y: point.y / size.height))
                    }
                ForEach(model.palette) { swatch in
                    if let point = sample.marks[swatch.id] {
                        let chosen = model.checked.contains(swatch.id)
                        Circle().fill(swatch.color.color)
                            .frame(width: chosen ? 18 : 13, height: chosen ? 18 : 13)
                            .overlay(Circle().strokeBorder(.white, lineWidth: chosen ? 3 : 2))
                            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                            .position(x: min(max(point.x * size.width, 10), size.width - 10),
                                      y: min(max(point.y * size.height, 10), size.height - 10))
                            .allowsHitTesting(false)
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .frame(width: box.width, height: box.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(KanifUI.lineColor, lineWidth: 1).allowsHitTesting(false))
        .overlay(alignment: .topTrailing) {
            Button { model.closeImage() } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: KanifUI.Glyph.regular))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.45))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close the image: the shades come back")
            .accessibilityLabel("Close the image")
            .padding(KanifUI.Space.xs)
        }
        .help("A click takes the color under the pointer for the checked block")
    }
}

/// The palettes kept in macOS's color lists.
private struct SavedPalettesMenu: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        Menu {
            if model.savedPalettes.isEmpty {
                Text("No saved palette yet")
            } else {
                ForEach(model.savedPalettes, id: \.self) { name in
                    Button(name) { model.loadPalette(named: name) }
                }
            }
            Divider()
            Button("Show in Finder") { model.showColorLists() }
        } label: {
            ValueLabel(text: "Saved Palettes")
        }
        .kanifMenu()
        .help("Palettes kept in macOS's color lists, also in the Colors panel of Pages, Keynote, TextEdit…")
    }
}

// MARK: - Contrast

private struct ContrastPage: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        let ratio = model.color.contrast(with: model.background)
        VStack(spacing: 0) {
            Specimen(model: model)
            HStack {
                Text("Readable for").font(.system(size: KanifUI.Size.caption, weight: .medium))
                Spacer()
                Text(String(format: "%.2f:1", ratio)).font(.system(size: KanifUI.Size.caption, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText(value: ratio))
                    .animation(KanifUI.moderate, value: ratio)
            }
            .foregroundStyle(KanifUI.secondaryColor)
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.top, KanifUI.Space.m)
            .padding(.bottom, KanifUI.Space.xxs)
            ForEach(ReadingUse.allCases) { use in
                if use != ReadingUse.allCases.first { RowDivider(spacing: 0) }
                UseRow(model: model, use: use, ratio: ratio)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The background painted, the text written on it in the color, the two colors as chips on it.
private struct Specimen: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: KanifUI.Space.s) {
                ColorChip(model: model, name: "Text", color: model.color, set: { model.type($0) },
                          pick: { model.pickFromMenu(nil) })
                SymbolButton(symbol: "arrow.left.arrow.right", help: "Swap the two colors", size: KanifUI.Glyph.small) { model.swap() }
                ColorChip(model: model, name: "Background", color: model.background, set: { model.setBackground($0) },
                          pick: { Task { await model.pickBackground() } }, choices: true)
            }
            Spacer(minLength: 0)
            TextField("Sample", text: $model.specimen, prompt: Text(""))
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(.system(size: 28, weight: .semibold))
                .overlay(alignment: .leading) {
                    if model.specimen.isEmpty { Text("Type your own text").font(.system(size: 28, weight: .semibold)).allowsHitTesting(false) }
                }
                .help("Type your own text")
            Text("jumps over the lazy dog").font(.system(size: KanifUI.Size.body)).padding(.top, KanifUI.Space.xxs)
        }
        .foregroundStyle(model.color.color)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 156)
        .background(shape.fill(model.background.color))
        .overlay(shape.strokeBorder(KanifUI.lineColor, lineWidth: 1).allowsHitTesting(false))
        .animation(KanifUI.slow, value: model.background)
        .padding(.horizontal, KanifUI.Space.margin)
    }
}

/// A color as a chip: its swatch, its role, its code to type over, its eyedropper. Background opens
/// its choices: white, black, the palette, the colors picked before.
private struct ColorChip: View {
    @ObservedObject var model: ColorWindow
    let name: String
    let color: RGBColor
    let set: (RGBColor) -> Void
    let pick: () -> Void
    var choices = false

    var body: some View {
        HStack(spacing: KanifUI.Space.s) {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color.color).frame(width: 20, height: 20)
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(KanifUI.lineColor, lineWidth: 1))
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if choices {
                        Menu {
                            choice(.white, "White")
                            choice(.black, "Black")
                            Divider()
                            ForEach(model.palette) { choice($0.color, model.hex($0.color)) }
                            if !model.history.isEmpty {
                                Divider()
                                ForEach(model.history.prefix(12), id: \.self) { choice($0, model.hex($0)) }
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(name)
                                Image(systemName: "chevron.down").font(.system(size: KanifUI.Glyph.tiny, weight: .semibold))
                            }
                            .contentShape(Rectangle())
                        }
                        .kanifMenu()
                        .help("White, black, a color of the palette or one picked before")
                    } else {
                        Text(name)
                    }
                }
                .font(.system(size: KanifUI.Size.small, weight: .medium))
                .foregroundStyle(KanifUI.secondaryColor)
                HexField(name: name, color: color, text: model.hex(color), size: KanifUI.Size.secondary, set: set)
            }
            Spacer(minLength: 0)
            Button(action: pick) {
                Image(systemName: "eyedropper").font(.system(size: KanifUI.Glyph.small, weight: .light))
                    .foregroundStyle(KanifUI.secondaryColor)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(choices ? "Pick the background on the screen" : "Pick the text color on the screen")
            .accessibilityLabel("Pick \(name.lowercased())")
        }
        .foregroundStyle(KanifUI.inkColor)
        .padding(.horizontal, 10)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(KanifUI.bodyColor))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(KanifUI.lineColor, lineWidth: 1))
    }

    private func choice(_ color: RGBColor, _ title: String) -> some View {
        Button { set(color) } label: {
            Label { Text(title) } icon: { Image(nsImage: Self.dot(color)) }
        }
    }

    /// A round swatch for a menu item.
    static func dot(_ color: RGBColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            color.nsColor.setFill()
            path.fill()
            NSColor.black.withAlphaComponent(0.15).setStroke()
            path.stroke()
            return true
        }
    }
}

/// A use, in words: what it needs, and if the text doesn't read for it, the nearest color that does.
private struct UseRow: View {
    @ObservedObject var model: ColorWindow
    let use: ReadingUse
    let ratio: Double

    var body: some View {
        let passes = ratio >= use.needs
        let fix = passes ? nil : model.color.nearest(on: model.background, reaching: use.needs)
        HStack(spacing: KanifUI.Space.m) {
            Image(systemName: passes ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: KanifUI.Glyph.regular))
                .foregroundStyle(passes ? KanifUI.blueColor : KanifUI.errorColor)
            VStack(alignment: .leading, spacing: 0) {
                Text(use.name).font(.system(size: KanifUI.Size.body))
                Text("\(use.detail) · needs \(use.needsText)").font(.system(size: KanifUI.Size.small)).foregroundStyle(KanifUI.secondaryColor)
            }
            Spacer(minLength: KanifUI.Space.s)
            if passes {
                Text("Reads").font(.system(size: KanifUI.Size.secondary)).foregroundStyle(KanifUI.secondaryColor)
            } else if let fix {
                Button { model.tryColor(fix) } label: {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(fix.color).frame(width: 12, height: 12)
                            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(KanifUI.lineColor, lineWidth: 1))
                        Text("Use \(model.hex(fix))").monospacedDigit()
                    }
                }
                .buttonStyle(KanifButtonStyle(prominent: use == .body))
                .help("Try it as the text color: Restore, in Color, brings yours back")
            } else {
                Text("Not on this background").font(.system(size: KanifUI.Size.secondary)).foregroundStyle(KanifUI.secondaryColor)
            }
        }
        .frame(height: 46)
        .padding(.horizontal, KanifUI.Space.margin)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(use.name): \(passes ? "reads" : "doesn't read")")
    }
}

// MARK: - Values

private struct Values: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Values").fontWeight(.medium)
                Spacer()
                Text("sRGB").fontWeight(.medium)
            }
            .font(.system(size: KanifUI.Size.caption))
            .foregroundStyle(KanifUI.secondaryColor)
            .frame(height: 22)
            .padding(.bottom, KanifUI.Space.xxs)
            ForEach(ColorNotation.allCases) { ValueRow(notation: $0, model: model) }
        }
    }
}

/// Label and value; the whole line copies, « Copied » takes the value's place for 2 s.
private struct ValueRow: View {
    let notation: ColorNotation
    @ObservedObject var model: ColorWindow
    @State private var hovering = false

    var body: some View {
        let copied = model.lastCopied == "code.\(notation.rawValue)"
        Button { model.copy(notation) } label: {
            HStack(spacing: 0) {
                Text(notation.title)
                    .font(.system(size: KanifUI.Size.caption, weight: .medium))
                    .foregroundStyle(KanifUI.secondaryColor)
                    .frame(width: 52, alignment: .leading)
                ZStack(alignment: .leading) {
                    Text(model.text(notation, model.color)).monospacedDigit().opacity(copied ? 0 : 1)
                    Text("Copied").foregroundStyle(KanifUI.accentColor).opacity(copied ? 1 : 0)
                }
                .font(.system(size: KanifUI.Size.body, weight: .medium))
                .lineLimit(1)
                Spacer(minLength: KanifUI.Space.s)
                Image(systemName: copied ? "checkmark" : "square.on.square")
                    .font(.system(size: KanifUI.Glyph.small, weight: copied ? .semibold : .light))
                    .foregroundStyle(copied ? KanifUI.accentColor : hovering ? KanifUI.inkColor : KanifUI.secondaryColor)
                    .frame(width: 18)
            }
            .frame(height: KanifUI.Space.row) // room to read one line from the next
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? KanifUI.softColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -6)
        .help(notation == .cmyk ? "An estimate without a print profile. Click to copy" : "Click to copy")
        .accessibilityLabel("Copy \(notation.title), \(model.text(notation, model.color))")
        .onHover { hovering = $0 }
        .animation(KanifUI.fast, value: copied)
        .animation(KanifUI.fast, value: hovering)
    }
}

// MARK: - The colors that go with it

private struct VariantsBar: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(spacing: KanifUI.Space.s) {
            HStack(spacing: KanifUI.Space.xl) {
                ForEach(ColorWindow.Variants.allCases, id: \.self) { variants in
                    let chosen = model.variants == variants
                    Button { model.variants = variants } label: {
                        Text(variants.title)
                            .font(.system(size: KanifUI.Size.secondary, weight: .semibold)).hidden()
                            .overlay {
                                Text(variants.title)
                                    .font(.system(size: KanifUI.Size.secondary, weight: chosen ? .semibold : .medium))
                                    .foregroundStyle(chosen ? KanifUI.accentColor : KanifUI.secondaryColor)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(variants.help)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
                Spacer()
                if model.variants == .history, !model.history.isEmpty {
                    textButton("Clear history") { model.clearHistory() }
                }
            }
            .frame(height: 24)
            Group {
                switch model.variants {
                case .scale: ramp(scale, Self.scaleNames)
                case .tints: ramp(steps(toward: .white), Self.percents)
                case .shades: ramp(steps(toward: .black), Self.percents)
                case .tones: ramp(steps(toward: .gray), Self.percents)
                case .harmony: harmonies
                case .history: history
                }
            }
            .frame(height: 64, alignment: .top)
        }
    }

    private func textButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: KanifUI.Size.secondary, weight: .medium))
            .foregroundStyle(KanifUI.accentColor)
    }

    /// How interface palettes name their steps (Tailwind, Material): the color itself is 500.
    private static let scaleNames = ["50", "100", "200", "300", "400", "500", "600", "700", "800", "900", "950"]
    /// How much white, black or gray is in it.
    private static let percents = (0...10).map { "\($0 * 10) %" }

    /// Five steps towards white, the starting color, five towards black.
    private var scale: [RGBColor] {
        let lighter = (1...5).reversed().map { model.source.mixed(with: .white, Double($0) * 0.17) }
        let darker = (1...5).map { model.source.mixed(with: .black, Double($0) * 0.17) }
        return lighter + [model.source] + darker
    }

    /// From the starting color to another one, 10 % at a time.
    private func steps(toward target: RGBColor) -> [RGBColor] {
        (0...10).map { model.source.mixed(with: target, Double($0) / 10) }
    }

    /// One band across the whole width, each step with its name under it.
    private func ramp(_ colors: [RGBColor], _ names: [String]) -> some View {
        Band(colors: colors, ids: colors.indices.map { "\(model.variants.rawValue).\($0)" }, names: names, model: model)
    }

    private var harmonies: some View {
        let c = model.source
        let sets: [(String, [RGBColor])] = [
            ("Complementary", [c, c.rotated(by: 180)]),
            ("Analogous", [c.rotated(by: -30), c, c.rotated(by: 30)]),
            ("Split complementary", [c, c.rotated(by: 150), c.rotated(by: 210)]),
            ("Triadic", [c, c.rotated(by: 120), c.rotated(by: 240)]),
            ("Square", [c, c.rotated(by: 90), c.rotated(by: 180), c.rotated(by: 270)]),
        ]
        return HStack(spacing: KanifUI.Space.s) { // the five of them, the same width: the longest name fits
            ForEach(sets, id: \.0) { Strip(title: $0, colors: $1, model: model) }
        }
        .help(c.hsb.s < 0.03 ? "A gray has no hue, so its harmonies are the same gray." : "")
    }

    @ViewBuilder private var history: some View {
        if model.history.isEmpty {
            Text("The colors you pick show up here, kept between launches.")
                .font(.system(size: KanifUI.Size.secondary))
                .lineSpacing(KanifUI.Space.line)
                .foregroundStyle(KanifUI.secondaryColor)
                .frame(maxWidth: .infinity, minHeight: 43)
        } else {
            ScrollView(.horizontal) {
                // Colors that have nothing to do with each other: apart, ten across the width.
                HStack(spacing: KanifUI.Space.s) {
                    ForEach(model.history, id: \.self) { color in
                        Chip(color: color, id: "history.\(color.hex)", name: model.hex(color), isHistory: true, model: model)
                            .frame(width: (ColorPickerView.inner - 9 * KanifUI.Space.s) / 10)
                    }
                }
            }
            .scrollIndicators(model.history.count > 10 ? .visible : .hidden)
        }
    }
}

/// Colors that go together, in one unbroken band: only its outer corners are round.
private struct Band: View {
    let colors: [RGBColor]
    let ids: [String]
    /// Under each color, when they have a name of their own.
    var names: [String]? = nil
    @ObservedObject var model: ColorWindow

    var body: some View {
        HStack(spacing: 0) {
            ForEach(colors.indices, id: \.self) { i in
                Chip(color: colors[i], id: ids[i], name: names?[i], all: colors,
                     leading: i == 0, trailing: i == colors.count - 1, model: model)
            }
        }
        .overlay(alignment: .top) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(KanifUI.lineColor, lineWidth: 1)
                .frame(height: Chip.height)
                .allowsHitTesting(false)
        }
    }
}

/// A harmony: its band, and its name under it.
private struct Strip: View {
    let title: String
    let colors: [RGBColor]
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(alignment: .leading, spacing: KanifUI.Space.xs) {
            Band(colors: colors, ids: colors.indices.map { "\(title).\($0)" }, model: model)
            Text(title).font(.system(size: KanifUI.Size.small, weight: .medium)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One color: a click tries it on the background and copies it; a right-click copies it in
/// another format. The one on show carries a check. Under the pointer, its name gives way to its code.
private struct Chip: View {
    static let height: CGFloat = 43
    let color: RGBColor
    let id: String
    var name: String? = nil
    var isHistory = false
    /// The colors shown with it, to copy them together.
    var all: [RGBColor] = []
    /// Whether it ends its band on that side (a color of its own ends on both).
    var leading = true
    var trailing = true
    @ObservedObject var model: ColorWindow
    @State private var hovering = false

    var body: some View {
        let current = color == model.color
        let copied = model.lastCopied == id
        let shape = UnevenRoundedRectangle(topLeadingRadius: leading ? 6 : 0, bottomLeadingRadius: leading ? 6 : 0,
                                           bottomTrailingRadius: trailing ? 6 : 0, topTrailingRadius: trailing ? 6 : 0, style: .continuous)
        Button { isHistory ? model.use(color) : model.sample(color, id: id) } label: {
            VStack(spacing: KanifUI.Space.xs) {
                shape.fill(color.color)
                    .overlay { if isHistory { shape.strokeBorder(KanifUI.lineColor, lineWidth: 1) } }
                    .overlay {
                        if current || copied {
                            Image(systemName: "checkmark")
                                .font(.system(size: KanifUI.Glyph.small, weight: .regular))
                                .foregroundStyle(color.prefersDarkText ? Color.black.opacity(0.75) : Color.white)
                        }
                    }
                    .frame(height: Self.height)
                if let name {
                    Text(copied ? "Copied" : hovering ? model.hex(color) : name)
                        .font(.system(size: KanifUI.Size.small).monospacedDigit())
                        .foregroundStyle(copied ? KanifUI.accentColor : current || hovering ? KanifUI.inkColor : KanifUI.secondaryColor)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Try \(model.text(model.preferred, color)), and copy it")
        .accessibilityLabel(model.hex(color))
        .contextMenu {
            ForEach(ColorNotation.allCases) { notation in
                Button("Copy as \(notation.title)") { model.copy(color, as: notation, id: id) }
            }
            if all.count > 1 { Button("Copy the \(all.count) Colors") { model.copyList(all, id: id) } }
            Divider()
            Button("Use as Background") { model.setBackground(color) }
            if isHistory {
                Button("Remove from History") { model.removeFromHistory(color) }
            } else {
                Button("Start from This Color") { model.use(color) }
            }
        }
    }
}

// MARK: - Settings

/// In the place of the picker (the gear or ⌘,; the gear again or Esc to go back).
private struct ColorSettings: View {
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
            SwitchRow("Copy when picking", isOn: $model.copyWhenPicking)
                .disabled(!model.openAfterPick)
            SwitchRow("Open after each pick", detail: "Off: the color is only copied, with a short confirmation.",
                      isOn: $model.openAfterPick)
            SettingRow("History limit") {
                ValuePicker("History limit", selection: $model.historyLimit, options: ColorWindow.historyLimits) { "\($0) colors" }
            }
        }
        .padding(.bottom, KanifUI.Space.l)
        .onExitCommand { model.showingSettings = false }
    }
}
