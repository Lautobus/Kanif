import AppKit
import SwiftUI

/// The Color Picker's window: the color and its background side by side, what it is written as,
/// how well one reads on the other, and at the bottom the colors that go with it. Trying one of
/// those keeps the background and the starting color (see ColorWindow.source).
struct ColorPickerView: View {
    @ObservedObject var model: ColorWindow

    /// Inside the margins.
    static let inner = KanifUI.Width.color - 2 * KanifUI.Space.margin
    /// The swap button between the two colours.
    static let swapWidth: CGFloat = 54
    /// Each colour, and the values under the first one.
    static let column = (inner - swapWidth) / 2

    var body: some View {
        // The gear (or ⌘,) swaps the picker for its settings, in the window, as in every tool.
        SettingsSwap(showing: model.showingSettings) {
            ColorSettings(model: model)
        } content: {
            picker
        }
        .frame(width: KanifUI.Width.color)
        .kanifInk()
    }

    private var picker: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            HStack(spacing: 0) {
                ColorTile(name: "Foreground", color: model.color, model: model,
                          set: { model.type($0) }, pick: { model.pickFromMenu(nil) })
                SymbolButton(symbol: "arrow.left.arrow.right", help: "Swap the two colors", size: KanifUI.Glyph.regular) { model.swap() }
                    .frame(width: Self.swapWidth)
                ColorTile(name: "Background", color: model.background, model: model,
                          set: { model.setBackground($0) }, pick: { Task { await model.pickBackground() } },
                          choices: true)
            }
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.top, KanifUI.Space.l)

            HStack(alignment: .top, spacing: KanifUI.Space.xl) {
                Values(model: model).frame(width: Self.column)
                // As tall as the values beside it.
                KanifUI.lineColor.frame(width: 1).frame(maxHeight: .infinity)
                Contrast(model: model).frame(maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.top, KanifUI.Space.l)

            RowDivider(spacing: 0).padding(.top, KanifUI.Space.s)
            VariantsBar(model: model)
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.top, KanifUI.Space.s)
                .padding(.bottom, KanifUI.Space.l)
        }
        // A click beside a field ends the typing.
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) })
    }
}

// MARK: - The two colors

private struct ColorTile: View {
    let name: String
    let color: RGBColor
    @ObservedObject var model: ColorWindow
    let set: (RGBColor) -> Void
    let pick: () -> Void
    /// White, black and the history, for the background.
    var choices = false

    var body: some View {
        let ink = color.prefersDarkText ? Color.black : Color.white
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if choices {
                    Menu {
                        choice(.white, "White")
                        choice(.black, "Black")
                        if !model.history.isEmpty {
                            Divider()
                            ForEach(model.history, id: \.self) { choice($0, model.hex($0)) }
                        }
                    } label: {
                        HStack(spacing: KanifUI.Space.xs) {
                            Text(name)
                            Image(systemName: "chevron.down").font(.system(size: KanifUI.Glyph.tiny, weight: .semibold))
                        }
                        .font(.system(size: KanifUI.Size.caption, weight: .medium))
                        .foregroundStyle(ink)
                        .contentShape(Rectangle())
                    }
                    .kanifMenu()
                    .help("White, black, or a color picked before")
                } else {
                    Text(name).font(.system(size: KanifUI.Size.caption, weight: .medium))
                }
                Spacer()
                Button(action: pick) {
                    Image(systemName: "eyedropper").font(.system(size: KanifUI.Glyph.regular, weight: .light))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(choices ? "Pick the background on the screen" : "Pick a new color on the screen (↩)")
                .accessibilityLabel("Pick \(name.lowercased())")
                .padding(.trailing, -6)
            }
            .frame(height: 26)
            Spacer(minLength: 0)
            HexField(name: name, color: color, text: model.hex(color), set: set)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, KanifUI.Space.l)
        .padding(.top, KanifUI.Space.s)
        .padding(.bottom, KanifUI.Space.l)
        .frame(width: ColorPickerView.column, height: 96)
        .background(shape.fill(color.color))
        .overlay(shape.strokeBorder(KanifUI.lineColor, lineWidth: 1))
        .animation(KanifUI.slow, value: color)
    }

    private func choice(_ color: RGBColor, _ title: String) -> some View {
        Button { set(color) } label: {
            Label { Text(title) } icon: { Image(nsImage: Self.dot(color)) }
        }
    }

    /// A round swatch for a menu item.
    private static func dot(_ color: RGBColor) -> NSImage {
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

/// A color as text, to type over: #365AE2, 365ae2 or rgb(54, 90, 226). Anything else comes back
/// to what it was.
private struct HexField: View {
    let name: String
    let color: RGBColor
    let text: String
    let set: (RGBColor) -> Void
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(name, text: $typed)
            .textFieldStyle(.plain)
            .labelsHidden()
            .font(.system(size: KanifUI.Size.display, weight: .semibold).monospacedDigit())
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
                    .frame(width: 56, alignment: .leading)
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

// MARK: - Contrast

private struct Contrast: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        let ratio = model.color.contrast(with: model.background)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        VStack(spacing: 0) {
            HStack {
                Text("Contrast").font(.system(size: KanifUI.Size.caption, weight: .medium)).foregroundStyle(KanifUI.secondaryColor)
                Spacer()
                Text(String(format: "%.2f:1", ratio))
                    .font(.system(size: KanifUI.Size.body, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText(value: ratio))
                    .animation(KanifUI.moderate, value: ratio)
            }
            .frame(height: 22)
            VStack(alignment: .leading, spacing: KanifUI.Space.xs) {
                TextField("Sample", text: $model.specimen, prompt: Text(""))
                    .textFieldStyle(.plain)
                    .overlay(alignment: .leading) {
                        if model.specimen.isEmpty { Text("Type your own text").allowsHitTesting(false) } // in the color tried
                    }
                    .labelsHidden()
                    .font(.system(size: KanifUI.Size.display, weight: .semibold))
                    .help("Type your own text")
                Text("jumps over the lazy dog").font(.system(size: KanifUI.Size.body))
            }
            .foregroundStyle(model.color.color)
            .padding(.horizontal, KanifUI.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 108)
            .background(shape.fill(model.background.color))
            .overlay(shape.strokeBorder(KanifUI.lineColor, lineWidth: 1))
            .padding(.top, KanifUI.Space.xxs)
            .padding(.bottom, KanifUI.Space.s)
            grade("Normal text", "Under 24 px, or 19 px bold", aa: ratio >= 4.5, aaa: ratio >= 7)
            grade("Large text", "From 24 px, or 19 px bold", aa: ratio >= 3, aaa: ratio >= 4.5)
        }
    }

    private func grade(_ title: String, _ help: String, aa: Bool, aaa: Bool) -> some View {
        HStack(spacing: KanifUI.Space.xl) {
            Text(title).font(.system(size: KanifUI.Size.body))
            Spacer(minLength: 0)
            result("AA", aa)
            result("AAA", aaa)
        }
        .frame(height: KanifUI.Space.row)
        .help(help)
    }

    private func result(_ level: String, _ passes: Bool) -> some View {
        HStack(spacing: KanifUI.Space.s) {
            Text(level)
            Text(passes ? "Pass" : "Fail").foregroundStyle(passes ? KanifUI.inkColor : KanifUI.errorColor)
        }
        .font(.system(size: KanifUI.Size.secondary, weight: .medium))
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
                // Only once there is something to restore: nothing to read before that.
                if model.isRestorable {
                    textButton("Restore original") { model.restore() }
                        .help("Back to \(model.hex(model.source))")
                }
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
