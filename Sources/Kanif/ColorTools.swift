import AppKit
import SwiftUI

// The Studio's tools under the palette strip (from prototype B): Color (the editor, the values,
// the bands), Adjust, Contrast, the gradient, the image; and what every color shares: its editor,
// its code to type over, its right-click.

/// Type a HEX code or RGB triple. Invalid input beeps, says so where the field can (`refused`), and
/// comes back to the color as it was.
struct HexField: View {
    /// What a code typed gives.
    enum Outcome: Equatable {
        case color(RGBColor), same, refused
    }

    static func outcome(of typed: String, for color: RGBColor) -> Outcome {
        guard let parsed = RGBColor(parsing: typed) else { return .refused }
        return parsed == color ? .same : .color(parsed)
    }

    let name: String
    let color: RGBColor
    let text: String
    let size: CGFloat
    /// Beside the beep, for a code that isn't a color.
    var refused: () -> Void = {}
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
            .onExitCommand {
                typed = text
                focused = false
            }
            .onChange(of: focused) { _, now in if !now { commit() } }
            .onChange(of: text, initial: true) { _, new in typed = new }
            .accessibilityLabel("\(name), HEX")
    }

    private func commit() {
        guard typed != text else { return }
        switch Self.outcome(of: typed, for: color) {
        case .color(let parsed): set(parsed)
        case .same: break
        case .refused:
            NSSound.beep()
            refused()
        }
        typed = text
    }
}

/// One color's editor, the same for a palette block, Color's tile and Contrast's two colors: the
/// square (saturation and brightness), the hue, its eyedropper, before and after, its code and its
/// R G B to type. Live; one ⌘Z for the whole edit.
struct ColorEditor: View {
    let start: RGBColor
    var inline = false
    @State private var initial: RGBColor?
    let set: (RGBColor) -> Void
    let pick: () -> Void
    let begin: () -> Void
    @State private var h: Double = 0
    @State private var s: Double = 0
    @State private var b: Double = 0
    @State private var began = false
    static let width: CGFloat = 220

    private var current: RGBColor { RGBColor(hue: h, saturation: s, brightness: b) }

    var body: some View {
        VStack(alignment: .leading, spacing: KanifUI.Space.m) {
            square
            hueBar
            HStack(spacing: KanifUI.Space.s) {
                Button(action: pick) {
                    Image(systemName: "eyedropper").font(.system(size: KanifUI.Glyph.regular, weight: .light))
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Pick it on the screen instead")
                // Before (a click comes back to it) and after.
                HStack(spacing: 0) {
                    Button {
                        load(initial ?? start)
                    } label: {
                        (initial ?? start).color.frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("Back to \((initial ?? start).hex)")
                    current.color.frame(width: 22, height: 22)
                }
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(KanifUI.lineColor, lineWidth: 1))
                HexField(name: "HEX", color: current, text: current.hex, size: KanifUI.Size.body) { load($0) }
                    .padding(.horizontal, KanifUI.Space.s)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(KanifUI.softColor))
            }
            HStack(spacing: KanifUI.Space.s) {
                ForEach(0..<3, id: \.self) { i in
                    ChannelField(name: ["R", "G", "B"][i], value: current.bytes[i]) { v in
                        var bytes = current.bytes
                        bytes[i] = v
                        load(RGBColor(r: Double(bytes[0]) / 255, g: Double(bytes[1]) / 255, b: Double(bytes[2]) / 255))
                    }
                }
            }
        }
        .padding(inline ? 0 : KanifUI.Space.l)
        .frame(width: Self.width + (inline ? 0 : 2 * KanifUI.Space.l))
        .onAppear {
            initial = start
            (h, s, b) = start.hsb
        }
        .onChange(of: start) { _, value in
            if value != current {
                (h, s, b) = value.hsb
                initial = value
                began = false
            }
        }
    }

    private func load(_ color: RGBColor) {
        let v = color.hsb
        if v.s > 0, v.b > 0 { h = v.h }
        s = v.s
        b = v.b
        apply()
        if inline { began = false }
    }

    private func apply() {
        guard current != start else { return }
        if !began {
            begin()
            began = true
        }
        set(current)
    }

    private var square: some View {
        let size = CGSize(width: Self.width, height: inline ? 104 : 140)
        return ZStack {
            Color(hue: h / 360, saturation: 1, brightness: 1)
            LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
            Circle().strokeBorder(.white, lineWidth: 2)
                .background(Circle().fill(current.color))
                .frame(width: 14, height: 14)
                .shadow(color: .black.opacity(0.4), radius: 1.5)
                .position(x: s * size.width, y: (1 - b) * size.height)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { drag in
                s = min(max(drag.location.x / size.width, 0), 1)
                b = 1 - min(max(drag.location.y / size.height, 0), 1)
                apply()
            }.onEnded { _ in if inline { began = false } }
        )
        .help("Saturation across, brightness down")
    }

    private var hueBar: some View {
        let width = Self.width
        return ZStack(alignment: .leading) {
            LinearGradient(
                colors: stride(from: 0.0, through: 1.0, by: 1.0 / 6).map { Color(hue: $0, saturation: 1, brightness: 1) },
                startPoint: .leading, endPoint: .trailing
            )
            .clipShape(Capsule())
            Circle().strokeBorder(.white, lineWidth: 2)
                .background(Circle().fill(Color(hue: h / 360, saturation: 1, brightness: 1)))
                .frame(width: 16, height: 16)
                .shadow(color: .black.opacity(0.4), radius: 1.5)
                .offset(x: h / 360 * width - 8)
        }
        .frame(width: width, height: 14)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0).onChanged { drag in
                h = min(max(drag.location.x / width, 0), 0.9999) * 360
                apply()
            }.onEnded { _ in if inline { began = false } }
        )
        .help("Hue")
    }
}

/// R, G or B, 0 to 255, to type over.
struct ChannelField: View {
    let name: String
    let value: Int
    let set: (Int) -> Void
    @State private var typed = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: KanifUI.Space.xs) {
            Text(name).font(.system(size: KanifUI.Size.caption, weight: .medium)).foregroundStyle(KanifUI.secondaryColor)
            TextField(name, text: $typed)
                .textFieldStyle(.plain)
                .labelsHidden()
                .font(.system(size: KanifUI.Size.secondary).monospacedDigit())
                .focused($focused)
                .onSubmit { focused = false }
                .onChange(of: focused) { _, now in if !now { commit() } }
                .onChange(of: value, initial: true) { _, new in typed = "\(new)" }
        }
        .padding(.horizontal, KanifUI.Space.s)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(KanifUI.softColor))
    }

    private func commit() {
        if let v = Int(typed.trimmingCharacters(in: .whitespaces)), (0...255).contains(v) {
            if v != value { set(v) }
        } else {
            NSSound.beep()
        }
        typed = "\(value)"
    }
}

/// The right-click of any color, in the three tabs: copied in each notation, the colors shown with
/// it together, then used as Contrast's text or background. Both, or neither.
struct ColorMenu: View {
    @ObservedObject var model: ColorWindow
    let color: RGBColor
    let id: String
    var all: [RGBColor] = []

    var body: some View {
        ForEach(ColorNotation.allCases) { notation in
            Button("Copy as \(notation.title)") { model.copy(color, as: notation, id: id) }
        }
        if all.count > 1 { Button("Copy the \(all.count) Colors") { model.copyList(all, id: id) } }
        Divider()
        if model.canAddSwatch { Button("Add to Palette") { model.append(color) } }
        Button("Use as Text") { model.useAsText(color) }
        Button("Use as Background") { model.useAsBackground(color) }
    }
}

struct ValueRow: View {
    let notation: ColorNotation
    @ObservedObject var model: ColorWindow
    @State private var hovering = false

    var body: some View {
        let copied = model.lastCopied == "code.\(notation.rawValue)"
        Button {
            model.copy(notation)
        } label: {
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
            .frame(height: KanifUI.Space.row)  // room to read one line from the next
            .padding(.horizontal, KanifUI.Space.xs)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? KanifUI.softColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -KanifUI.Space.xs)
        .help(notation == .cmyk ? "An estimate without a print profile. Click to copy" : "Click to copy")
        .accessibilityLabel("Copy \(notation.title), \(model.text(notation, model.color))")
        .onHover { hovering = $0 }
        .animation(KanifUI.fast, value: copied)
        .animation(KanifUI.fast, value: hovering)
    }
}

// MARK: - The colors that go with it

struct VariantsBar: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(spacing: KanifUI.Space.s) {
            HStack(spacing: 0) {
                SegmentTabs(
                    tabs: ColorWindow.Variants.allCases, selection: model.variants, title: \.title, style: .words,
                    help: \.help
                ) { model.variants = $0 }
                Spacer(minLength: KanifUI.Space.l)
                if model.variants == .history, !model.history.isEmpty {
                    // « Clear » beside History: « Clear history » cut the tabs' names short.
                    textButton("Clear") { model.clearHistory() }.help("Clear history").fixedSize()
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

    /// A history color: as high as it is wide, its code fitting under it.
    static let historyChip: CGFloat = 46

    /// How interface palettes name their steps (Tailwind, Material): the color itself is 500.
    private static let scaleNames = ColorScale.names
    /// How much white, black or gray is in it.
    private static let percents = (0...10).map { "\($0 * 10) %" }

    /// Five steps towards white, the starting color, five towards black.
    private var scale: [RGBColor] {
        ColorScale.colors(model.source)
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
            ("Split", [c, c.rotated(by: 150), c.rotated(by: 210)]),
            ("Triadic", [c, c.rotated(by: 120), c.rotated(by: 240)]),
            ("Square", [c, c.rotated(by: 90), c.rotated(by: 180), c.rotated(by: 270)]),
        ]
        return HStack(spacing: KanifUI.Space.s) {  // the five of them, the same width: the longest name fits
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
            // Colors that have nothing to do with each other: square, 8 pt apart, the last ones
            // picked first; the band scrolls, and the one cut at its edge says so. No code under them.
            ScrollView(.horizontal) {
                HStack(spacing: KanifUI.Space.s) {
                    ForEach(model.history, id: \.self) { color in
                        Chip(color: color, id: "history.\(color.hex)", isHistory: true, side: Self.historyChip, model: model)
                            .frame(width: Self.historyChip)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// Colors that go together, in one unbroken band: only its outer corners are round.
struct Band: View {
    let colors: [RGBColor]
    let ids: [String]
    /// Under each color, when they have a name of their own.
    var names: [String]? = nil
    @ObservedObject var model: ColorWindow

    var body: some View {
        HStack(spacing: 0) {
            ForEach(colors.indices, id: \.self) { i in
                Chip(
                    color: colors[i], id: ids[i], name: names?[i], all: colors,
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
struct Strip: View {
    let title: String
    let colors: [RGBColor]
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(alignment: .leading, spacing: KanifUI.Space.xs) {
            Band(colors: colors, ids: colors.indices.map { "\(title).\($0)" }, model: model)
            Text(title).font(.system(size: KanifUI.Size.small, weight: .medium)).lineLimit(1).frame(
                maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One color: a click tries it on the chosen color and copies it; a right-click copies it in
/// another format. The one on show carries a check. Its name stays under it, whatever the pointer
/// does (the code under the pointer made the band move and said nothing more).
struct Chip: View {
    static let height: CGFloat = 43
    let color: RGBColor
    let id: String
    var name: String? = nil
    var isHistory = false
    /// A history color's height, the same as its width; the bands' colors are `height` high.
    var side: CGFloat? = nil
    /// The colors shown with it, to copy them together.
    var all: [RGBColor] = []
    /// Whether it ends its band on that side (a color of its own ends on both).
    var leading = true
    var trailing = true
    @ObservedObject var model: ColorWindow

    /// What shows under a color: its name, or « Copied » for a moment; never its code.
    static func label(name: String?, copied: Bool) -> String? {
        copied ? "Copied" : name
    }

    var body: some View {
        let current = color == model.color
        let copied = model.lastCopied == id
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: leading ? 6 : 0, bottomLeadingRadius: leading ? 6 : 0,
            bottomTrailingRadius: trailing ? 6 : 0, topTrailingRadius: trailing ? 6 : 0, style: .continuous)
        Button {
            model.sample(color, id: id)
        } label: {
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
                    .frame(height: side ?? Self.height)
                if name != nil || isHistory {
                    // History: no name, only « Copied » for a moment; its place stays, so nothing moves.
                    let label = Self.label(name: name, copied: copied)
                    Text(label ?? " ")
                        .font(.system(size: KanifUI.Size.small).monospacedDigit())
                        .foregroundStyle(copied ? KanifUI.accentColor : current ? KanifUI.inkColor : KanifUI.secondaryColor)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Try \(model.text(model.preferred, color)), and copy it")
        .accessibilityLabel(model.hex(color))
        .contextMenu {
            ColorMenu(model: model, color: color, id: id, all: all)
            if isHistory {
                Divider()
                Button("Remove from History") { model.removeFromHistory(color) }
            }
        }
    }
}

// MARK: - Contrast

/// The text (the chosen color) on its background: the two colors, a sample, the ratio and what it
/// reads for.
struct ContrastPage: View {
    @ObservedObject var model: ColorWindow
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: KanifUI.Space.s) {
                Role(model: model, background: false)
                SymbolButton(symbol: "arrow.left.arrow.right", help: "Swap text and background", action: model.swap)
                Role(model: model, background: true)
            }
            .padding(.bottom, KanifUI.Space.m)
            Preview(model: model).frame(height: 90)
            HStack {
                Text("WCAG 2.2").font(.system(size: KanifUI.Size.caption, weight: .medium)).foregroundStyle(
                    KanifUI.secondaryColor)
                Spacer(minLength: 0)
                if model.isRestorable {
                    Button("Restore \(model.hex(model.source))") { model.restore() }
                        .buttonStyle(.plain).foregroundStyle(KanifUI.accentColor).font(
                            .system(size: KanifUI.Size.secondary, weight: .medium))
                }
                Text(model.color.ratioText(on: model.background)).font(
                    .system(size: KanifUI.Size.body, weight: .semibold).monospacedDigit())
            }.frame(height: KanifUI.Space.row).padding(.top, KanifUI.Space.xs)
            ForEach(ReadingUse.allCases, id: \.self) { use in
                KanifUI.lineColor.frame(height: 1)
                ReadingRow(model: model, use: use)
            }
        }
    }
}

private struct Preview: View {
    @ObservedObject var model: ColorWindow
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: KanifUI.Space.xs) {
            TextField("Sample text", text: $model.specimen, prompt: Text("Type a sample"))
                .textFieldStyle(.plain).labelsHidden().font(.system(size: KanifUI.Size.display, weight: .semibold))
                .help("Type your own sample")
            Text(
                model.specimen == "The quick brown fox"
                    ? "jumps over the lazy dog" : model.specimen.isEmpty ? "Sample body text" : model.specimen
            )
            .font(.system(size: KanifUI.Size.body)).lineLimit(1)
        }
        .foregroundStyle(model.color.color)
        .padding(.horizontal, KanifUI.Space.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(shape.fill(model.background.color))
        .overlay(shape.strokeBorder(KanifUI.lineColor).allowsHitTesting(false))
    }
}

private struct Role: View {
    @ObservedObject var model: ColorWindow
    let background: Bool
    @State private var editing = false
    var body: some View {
        let c = background ? model.background : model.color
        let name = background ? "Background" : "Text"
        HStack(spacing: KanifUI.Space.s) {
            Button {
                editing = true
            } label: {
                RoundedRectangle(cornerRadius: 6).fill(c.color).frame(width: 34, height: 34)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(KanifUI.lineColor))
            }.buttonStyle(.plain).help("Edit \(name.lowercased()) color")
                .popover(isPresented: $editing) {
                    ColorEditor(
                        start: c, set: { background ? model.editBackground($0) : model.editColor($0) },
                        pick: {
                            editing = false
                            pick()
                        }, begin: model.record)
                }
            VStack(alignment: .leading, spacing: KanifUI.Space.xs) {
                MenuValue(
                    label: name, text: name, size: KanifUI.Size.caption, edge: .leading, help: "Choose from palette or history"
                ) {
                    @MainActor func choice(_ value: RGBColor) -> MenuLine {
                        .choice(model.hex(value), chosen: c == value, swatch: value.nsColor) { set(value) }
                    }
                    var lines = [choice(.white), choice(.black)]
                    if !model.palette.isEmpty {
                        lines += [.divider, .header("Palette")] + model.palette.map { choice($0.color) }
                    }
                    if !model.history.isEmpty { lines += [.divider, .header("History")] + model.history.map(choice) }
                    return lines
                }.fixedSize()
                HexField(name: name, color: c, text: model.hex(c), size: KanifUI.Size.body, refused: { model.notify("Enter HEX or RGB") }) {
                    set($0)
                    model.remember($0)
                }
            }
            SymbolButton(symbol: "eyedropper", help: "Pick the \(name.lowercased()) color on the screen", action: pick)
        }.frame(height: 42)
    }

    private func set(_ value: RGBColor) {
        if background { model.setBackground(value) } else { model.setColor(value) }
    }

    private func pick() {
        Task { await model.pickInto(background ? .background : .chosen) }
    }
}

private struct ReadingRow: View {
    @ObservedObject var model: ColorWindow
    let use: ReadingUse
    var body: some View {
        let pass = model.color.contrast(with: model.background) >= use.threshold
        HStack(spacing: KanifUI.Space.m) {
            Image(systemName: pass ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(pass ? KanifUI.blueColor : KanifUI.errorColor)
                .font(.system(size: KanifUI.Glyph.regular)).accessibilityLabel(pass ? "Pass" : "Fail")
            VStack(alignment: .leading, spacing: KanifUI.Space.xxs) {
                Text(use.rawValue).font(.system(size: KanifUI.Size.body))
                Text(use.detail).font(.system(size: KanifUI.Size.small)).foregroundStyle(KanifUI.secondaryColor)
            }
            Spacer(minLength: KanifUI.Space.xs)
            if pass {
                Text("Pass").font(.system(size: KanifUI.Size.secondary, weight: .medium)).foregroundStyle(KanifUI.secondaryColor)
            } else if let fix = model.color.nearest(on: model.background, reaching: use.threshold) {
                Button {
                    model.tryColor(fix)
                } label: {
                    HStack(spacing: KanifUI.Space.s) {
                        RoundedRectangle(cornerRadius: 3).fill(fix.color).frame(width: 12, height: 12).overlay(
                            RoundedRectangle(cornerRadius: 3).strokeBorder(KanifUI.lineColor))
                        Text("Use \(model.hex(fix))").monospacedDigit()
                    }
                }.buttonStyle(KanifButtonStyle(prominent: false))
                    .help("Try it as the text color · \(fix.ratioText(on: model.background))")
            } else {
                Text("Change background").font(.system(size: KanifUI.Size.secondary)).foregroundStyle(KanifUI.secondaryColor)
            }
        }.frame(height: 42)
    }
}

struct PairOptions: View {
    @ObservedObject var model: ColorWindow
    var body: some View {
        VStack(alignment: .leading, spacing: KanifUI.Space.m) {
            Text("Try a background").font(.system(size: KanifUI.Size.secondary, weight: .semibold))
            let colors = Array(
                ([RGBColor.white, .black] + model.palette.map(\.color)).reduce(into: [RGBColor]()) {
                    if !$0.contains($1) { $0.append($1) }
                })
            let sorted = colors.sorted { model.color.contrast(with: $0) > model.color.contrast(with: $1) }
            VStack(spacing: KanifUI.Space.xs) {
                ForEach(sorted.prefix(6), id: \.self) { c in
                    Button {
                        model.setBackground(c)
                    } label: {
                        HStack(spacing: KanifUI.Space.s) {
                            Text("Aa").font(.system(size: KanifUI.Size.body, weight: .semibold)).foregroundStyle(
                                model.color.color
                            )
                            .frame(width: 34, height: 30).background(RoundedRectangle(cornerRadius: 6).fill(c.color))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(KanifUI.lineColor))
                            Text(model.hex(c)).monospacedDigit().fixedSize()
                            Spacer(minLength: 0)
                            Text(model.color.ratioText(on: c)).monospacedDigit().fixedSize()
                            Image(systemName: c == model.background ? "checkmark" : "chevron.right")
                                .font(.system(size: KanifUI.Glyph.tiny, weight: .medium))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).font(.system(size: KanifUI.Size.secondary, weight: .medium))
                }
            }
            Spacer(minLength: 0)
            CopyButton(title: "Copy CSS", copied: model.lastCopied == "pair", prominent: false, action: model.copyPair)
        }
    }
}

// MARK: - The palette's page

/// The image the palette came from, whole, a mark where each color was found: a mark dragged
/// changes its block's color as it goes; a click beside them adds the color under it.
struct ImageBand: View {
    @ObservedObject var model: ColorWindow
    let sample: PaletteImage
    var width = StudioLayout.stripWidth
    var height: CGFloat = 304
    @State private var dragging: String?
    @State private var crosshair = false

    var body: some View {
        let box = CGSize(width: width, height: height)
        let scale = min(box.width / CGFloat(sample.width), box.height / CGFloat(sample.height))
        let size = CGSize(width: CGFloat(sample.width) * scale, height: CGFloat(sample.height) * scale)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ZStack {
            shape.fill(KanifUI.softColor)
            ZStack(alignment: .topLeading) {
                Image(nsImage: sample.image)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .background(Color.white)
                    .onTapGesture(coordinateSpace: .local) { point in
                        model.addFromImage(CGPoint(x: point.x / size.width, y: point.y / size.height))
                    }
                    .onHover { inside in
                        // The crosshair: a click takes the color under it.
                        if inside, !crosshair { NSCursor.crosshair.push() } else if !inside, crosshair { NSCursor.pop() }
                        crosshair = inside
                    }
                ForEach(model.palette) { swatch in
                    if let point = model.doc.marks[swatch.id] {
                        let held = dragging == swatch.id
                        Circle().fill(swatch.color.color)
                            .frame(width: held ? 20 : 15, height: held ? 20 : 15)
                            .overlay(Circle().strokeBorder(.white, lineWidth: held ? 3 : 2))
                            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                            .contentShape(Circle().inset(by: -6))
                            // Whole, even when the color was found at the image's edge.
                            .position(x: min(max(point.x * size.width, 10), size.width - 10),
                                      y: min(max(point.y * size.height, 10), size.height - 10))
                            .gesture(
                                DragGesture(minimumDistance: 1, coordinateSpace: .named("image"))
                                    .onChanged { drag in
                                        let starting = dragging != swatch.id
                                        dragging = swatch.id
                                        model.moveMark(
                                            swatch.id,
                                            to: CGPoint(x: drag.location.x / size.width, y: drag.location.y / size.height),
                                            starting: starting)
                                    }
                                    .onEnded { _ in dragging = nil }
                            )
                            .help("Drag: this block takes the color under it")
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(.named("image"))
            .clipped()
        }
        .frame(width: box.width, height: box.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(KanifUI.lineColor, lineWidth: 1).allowsHitTesting(false))
        .overlay(alignment: .topTrailing) {
            Button {
                model.closeImage()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: KanifUI.Glyph.regular))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .black.opacity(0.45))
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close the image (the colors stay)")
            .accessibilityLabel("Close the image")
            .padding(KanifUI.Space.xs)
        }
        .help("A click adds the color under the pointer; a mark dragged changes its block")
    }
}

/// The palette as a gradient, to copy as CSS.
struct GradientPreview: View {
    @ObservedObject var model: ColorWindow
    var body: some View {
        if model.palette.count >= 2 {
            VStack(spacing: KanifUI.Space.s) {
                LinearGradient(colors: model.palette.map(\.color.color), startPoint: .leading, endPoint: .trailing)
                    .frame(height: 30).clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(KanifUI.lineColor))
                HStack {
                    Text(
                        model.canAddSwatch
                            ? "Hover between colors to insert a shade." : "Palette full · remove a color to add another."
                    )
                    .font(.system(size: KanifUI.Size.secondary)).foregroundStyle(KanifUI.secondaryColor)
                    Spacer()
                    Button {
                        model.copyGradient()
                    } label: {
                        Label(
                            model.lastCopied == "gradient" ? "Copied" : "Copy CSS Gradient", systemImage: "square.on.square"
                        )
                        .font(.system(size: KanifUI.Size.secondary, weight: .medium)).foregroundStyle(KanifUI.accentColor)
                    }.buttonStyle(.plain)
                }.frame(height: 26)
            }
        } else {
            Text("Pick a color or press + to start a gradient.").font(.system(size: KanifUI.Size.secondary)).foregroundStyle(
                KanifUI.secondaryColor)
        }
    }
}

// MARK: - Adjust

/// Hue, saturation, brightness and warmth moved together on the colors not locked: a preview
/// under the strip, then Apply.
struct Adjustments: View {
    @ObservedObject var model: ColorWindow
    @State private var tuning = Adjustment()
    var body: some View {
        let preview = model.palette.map { swatch in
            var tuned = swatch
            if !swatch.locked { tuned.color = tuning.applied(to: swatch.color) }
            return tuned
        }
        VStack(spacing: KanifUI.Space.m) {
            HStack(spacing: 0) {
                ForEach(preview) { item in item.color.color }
            }.frame(height: StudioLayout.stripSmall).clipShape(RoundedRectangle(cornerRadius: 8))
            HStack(spacing: KanifUI.Space.xl) {
                VStack(spacing: KanifUI.Space.s) {
                    slider("Hue", $tuning.hue, 180)
                    slider("Saturation", $tuning.saturation)
                }
                VStack(spacing: KanifUI.Space.s) {
                    slider("Brightness", $tuning.brightness)
                    slider("Warmth", $tuning.warmth)
                }
            }
            HStack(spacing: KanifUI.Space.s) {
                Text(model.canGenerate ? "Preview · Locked colors stay unchanged." : "Unlock a color to adjust it.")
                    .foregroundStyle(KanifUI.secondaryColor).font(.system(size: KanifUI.Size.secondary))
                Spacer()
                Button("Reset") { tuning = Adjustment() }
                Button("Apply") {
                    model.apply(tuning)
                    tuning = Adjustment()
                    model.open(.palette)
                }.disabled(tuning == Adjustment() || !model.palette.contains { !$0.locked })
            }.buttonStyle(KanifButtonStyle(prominent: false))
        }
    }
    private func slider(_ label: String, _ value: Binding<Double>, _ range: Double = 100) -> some View {
        VStack(spacing: KanifUI.Space.xxs) {
            HStack {
                Text(label)
                Spacer()
                Text(String(format: "%+.0f", value.wrappedValue)).monospacedDigit()
            }.font(.system(size: KanifUI.Size.secondary, weight: .medium))
            Slider(value: value, in: (-range)...range).tint(KanifUI.blueColor).accessibilityLabel(label)
        }
    }
}

// MARK: - The history of compositions

/// The palettes replaced by Generate, an image or a saved palette, to bring one back.
struct Recents: View {
    @ObservedObject var model: ColorWindow
    @State private var open = false
    var body: some View {
        SymbolButton(symbol: "clock", help: "Recent palettes", selected: open) { open.toggle() }
            .popover(isPresented: $open) {
                VStack(alignment: .leading, spacing: KanifUI.Space.s) {
                    Text("Recent palettes").font(.system(size: KanifUI.Size.secondary, weight: .semibold))
                    if model.recent.isEmpty {
                        Text("Generate or open a palette to keep the previous one here.").font(
                            .system(size: KanifUI.Size.secondary)
                        )
                        .fixedSize(horizontal: false, vertical: true).foregroundStyle(KanifUI.secondaryColor)
                    } else {
                        CappedScroll(maxHeight: 268) {
                            VStack(spacing: KanifUI.Space.s) {
                                ForEach(Array(model.recent.enumerated()), id: \.offset) { index, colors in
                                    Button {
                                        open = false
                                        model.restoreRecent(index)
                                    } label: {
                                        HStack(spacing: 0) {
                                            ForEach(colors) { item in item.color.color }
                                        }.frame(height: KanifUI.Space.row).clipShape(RoundedRectangle(cornerRadius: 6))
                                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(KanifUI.lineColor))
                                    }.buttonStyle(.plain).accessibilityLabel(colors.map(\.color.hex).joined(separator: ", "))
                                }
                            }
                        }
                        Button("Clear History") {
                            model.recent = []
                            open = false
                        }.buttonStyle(KanifButtonStyle(prominent: false))
                    }
                }.frame(width: 250).padding(KanifUI.Space.l).kanifInk()
            }
    }
}
