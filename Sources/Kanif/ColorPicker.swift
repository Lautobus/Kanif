import AppKit
import Combine
import SwiftUI

// Colors…: Pick (one color with Kanif's loupe, copied) and the Studio, a palette on top and, under
// it, the chosen color in every notation with its tints, shades, harmonies and the colors picked
// before (Color), the palette moved together (Adjust) and the color as text on a background
// (Contrast); see ColorPalette.swift and ColorTools.swift. It belongs to Kanif (no other app, no
// other permission): while it is open, Kanif shows in the Dock and in ⌘Tab like any app, and goes
// back to the menu bar only when the window is closed.

// MARK: - Color

/// An sRGB color, rounded to whole bytes (what a screen pixel holds), so every notation agrees.
struct RGBColor: Hashable {
    let r: Double
    let g: Double
    let b: Double

    init(r: Double, g: Double, b: Double) {
        func byte(_ v: Double) -> Double { (min(max(v, 0), 1) * 255).rounded() / 255 }
        self.r = byte(r)
        self.g = byte(g)
        self.b = byte(b)
    }

    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? color
        self.init(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent))
    }

    /// "#3A7BD5", "3a7bd5", "#3AD", "rgb(58, 123, 213)" or "58, 123, 213".
    init?(parsing text: String) {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var hex = s.hasPrefix("#") ? String(s.dropFirst()) : s
        if hex.count == 3, hex.allSatisfy(\.isHexDigit) { hex = hex.map { "\($0)\($0)" }.joined() }
        if hex.count == 6, hex.allSatisfy(\.isHexDigit), let v = Int(hex, radix: 16) {
            self.init(r: Double((v >> 16) & 0xFF) / 255, g: Double((v >> 8) & 0xFF) / 255, b: Double(v & 0xFF) / 255)
            return
        }
        guard !s.contains("-") else { return nil } // a channel is never negative
        let isFunction = s.hasPrefix("rgb(") || s.hasPrefix("rgba(")
        let isList = !s.isEmpty && s.allSatisfy { $0.isNumber || $0 == "," || $0 == " " }
        guard isFunction || isList else { return nil }
        let numbers = s.split(whereSeparator: { !($0.isNumber || $0 == ".") }).compactMap { Double($0) }
        guard numbers.count == 3 || (isFunction && numbers.count == 4),
              numbers.prefix(3).allSatisfy({ $0 <= 255 }) else { return nil }
        self.init(r: numbers[0] / 255, g: numbers[1] / 255, b: numbers[2] / 255)
    }

    /// From a hue in degrees, saturation and brightness (0…1).
    init(hue: Double, saturation s: Double, brightness v: Double) {
        let h = ((hue.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360) / 60
        let c = v * s
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let rgb: (Double, Double, Double)
        switch Int(h) {
        case 0: rgb = (c, x, 0)
        case 1: rgb = (x, c, 0)
        case 2: rgb = (0, c, x)
        case 3: rgb = (0, x, c)
        case 4: rgb = (x, 0, c)
        default: rgb = (c, 0, x)
        }
        self.init(r: rgb.0 + m, g: rgb.1 + m, b: rgb.2 + m)
    }

    static let white = RGBColor(r: 1, g: 1, b: 1)
    static let black = RGBColor(r: 0, g: 0, b: 0)
    static let gray = RGBColor(r: 0.5, g: 0.5, b: 0.5)

    var bytes: [Int] { [r, g, b].map { Int(($0 * 255).rounded()) } }
    var hex: String { String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2]) }
    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }

    /// Hue in degrees, with the strongest and weakest channels.
    private var hueAndRange: (hue: Double, high: Double, low: Double) {
        let high = max(r, g, b), low = min(r, g, b), d = high - low
        var h = 0.0
        if d > 0 {
            if high == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if high == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h *= 60
            if h < 0 { h += 360 }
        }
        return (h, high, low)
    }

    var hsb: (h: Double, s: Double, b: Double) {
        let (h, high, low) = hueAndRange
        return (h, high == 0 ? 0 : (high - low) / high, high)
    }

    var hsl: (h: Double, s: Double, l: Double) {
        let (h, high, low) = hueAndRange
        let l = (high + low) / 2
        let d = high - low
        return (h, d == 0 ? 0 : d / (1 - abs(2 * l - 1)), l)
    }

    /// OKLCH (lightness 0…1, chroma, hue in degrees), as written in CSS.
    var oklch: (l: Double, c: Double, h: Double) {
        let lr = Self.linear(r), lg = Self.linear(g), lb = Self.linear(b)
        let l = cbrt(0.4122214708 * lr + 0.5363325363 * lg + 0.0514459929 * lb)
        let m = cbrt(0.2119034982 * lr + 0.6806995451 * lg + 0.1073969566 * lb)
        let s = cbrt(0.0883024619 * lr + 0.2817188376 * lg + 0.6299787005 * lb)
        let L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let chroma = (A * A + B * B).squareRoot()
        var hue = atan2(B, A) * 180 / .pi
        if hue < 0 { hue += 360 }
        return (L, chroma, chroma < 0.0005 ? 0 : hue)
    }

    /// The same saturation and brightness, another hue (the color wheel).
    func rotated(by degrees: Double) -> RGBColor {
        let (h, s, v) = hsb
        return RGBColor(hue: h + degrees, saturation: s, brightness: v)
    }

    func mixed(with other: RGBColor, _ amount: Double) -> RGBColor {
        RGBColor(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }

    private static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

    /// WCAG relative luminance.
    var luminance: Double { 0.2126 * Self.linear(r) + 0.7152 * Self.linear(g) + 0.0722 * Self.linear(b) }

    /// WCAG contrast ratio, 1 to 21.
    func contrast(with other: RGBColor) -> Double {
        let la = luminance, lb = other.luminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// Black text only when white would be hard to read (under 3:1, the large-text minimum):
    /// white reads better on mid tones even when black measures a little higher.
    var prefersDarkText: Bool { contrast(with: .white) < 3 }
}

extension RGBColor {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}

enum ColorNotation: String, CaseIterable, Identifiable {
    case hex, rgb, hsl, hsb, cmyk, oklch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .hsb: "HSB"
        case .cmyk: "CMYK"
        case .oklch: "OKLCH"
        }
    }

    func string(for c: RGBColor, hexStyle: HexStyle = .upper) -> String {
        func percent(_ v: Double) -> Int { Int((v * 100).rounded()) }
        func degrees(_ v: Double) -> Int { Int(v.rounded()) % 360 }
        switch self {
        case .hex:
            return hexStyle.format(c)
        case .rgb:
            let b = c.bytes
            return "rgb(\(b[0]), \(b[1]), \(b[2]))"
        case .hsl:
            let v = c.hsl
            return "hsl(\(degrees(v.h)), \(percent(v.s))%, \(percent(v.l))%)"
        case .hsb:
            let v = c.hsb
            return "hsb(\(degrees(v.h)), \(percent(v.s))%, \(percent(v.b))%)"
        case .cmyk:
            // The naive conversion (no print profile): fine to start from, not for press.
            let k = 1 - max(c.r, c.g, c.b)
            guard k < 1 else { return "cmyk(0%, 0%, 0%, 100%)" }
            let cyan = (1 - c.r - k) / (1 - k), magenta = (1 - c.g - k) / (1 - k), yellow = (1 - c.b - k) / (1 - k)
            return "cmyk(\(percent(cyan))%, \(percent(magenta))%, \(percent(yellow))%, \(percent(k))%)"
        case .oklch:
            let v = c.oklch
            return String(format: "oklch(%.1f%% %.3f %.1f)", v.l * 100, v.c, v.h)
        }
    }
}

/// How HEX codes are written, everywhere in the window and in the clipboard.
enum HexStyle: String, CaseIterable, Identifiable {
    case upper, lower, bare

    var id: String { rawValue }
    var title: String { format(RGBColor(r: 58 / 255, g: 123 / 255, b: 213 / 255)) }

    func format(_ c: RGBColor) -> String {
        switch self {
        case .upper: c.hex
        case .lower: c.hex.lowercased()
        case .bare: String(c.hex.dropFirst())
        }
    }
}

// MARK: - Window

/// Everything one ⌘Z takes back at once: the palette, the color chosen in it (✓), the loose color
/// when none is chosen, the background, where each color was found on the image, the saved palette
/// on show.
struct ColorDocument: Equatable {
    static let start = RGBColor(r: 0.23, g: 0.48, b: 0.84)

    var palette: [Swatch] = []
    /// The ✓: the color the tools under the strip work on. nil when nothing is chosen.
    var selected: String?
    /// The chosen color, or the loose color when nothing is chosen (Color, and Contrast's text).
    var color: RGBColor = start
    /// What « Tried from » and Restore come back to.
    var source: RGBColor = start
    var background: RGBColor = .white
    /// Where each color was found on the image, 0…1 from its top left, by swatch.
    var marks: [String: CGPoint] = [:]
    /// The saved palette on show, and its codes as last saved or loaded.
    var savedName: String?
    var savedColors: [String]?

    var active: Swatch? { palette.first { $0.id == selected } }

    /// Choosing a block: it becomes the color on show.
    mutating func select(_ id: String?) {
        selected = palette.contains { $0.id == id } ? id : nil
        if let active {
            color = active.color
            source = active.color
        }
    }

    /// A block's new color; on the chosen one, the color on show follows. Its mark goes: it no
    /// longer says where the color came from.
    mutating func paint(_ value: RGBColor, id: String) {
        guard let index = palette.firstIndex(where: { $0.id == id }) else { return }
        palette[index].color = value
        marks[id] = nil
        if selected == id {
            color = value
            source = value
        }
    }
}

/// What Colors…'s row does (see RowTab): Pick copies a color taken on the screen, and that's all;
/// Studio opens the Studio, and that's all.
enum ColorsAction: String, CaseIterable {
    case pick, studio
    var title: String { rawValue.capitalized }
}

@MainActor
final class ColorWindow: KanifWindowOwner {
    static let shared = ColorWindow()

    /// What shows under the palette strip: the palette alone (its gradient), or a tool on the
    /// color chosen.
    enum Page: String, CaseIterable {
        case palette, color, adjust, contrast
        var title: String { rawValue.capitalized }
    }

    /// The variants of Color.
    enum Variants: String, CaseIterable {
        case scale, tints, shades, tones, harmony, history
        var title: String { rawValue.capitalized }
        var help: String {
            switch self {
            case .scale: "From light to dark, numbered like an interface palette: the color is 500"
            case .tints: "Towards white, 10 % at a time"
            case .shades: "Towards black, 10 % at a time"
            case .tones: "Towards gray, 10 % at a time"
            case .harmony: "Colors that go with it on the color wheel"
            case .history: "The colors picked before"
            }
        }
    }

    /// Where a color taken by an eyedropper of the Studio goes: the chosen color (Edit Color,
    /// Contrast's text) or Contrast's background.
    enum PickTarget: Equatable {
        case chosen, background
    }

    static let historyLimits = [12, 24, 48]

    /// Colors…'s value: a setting of its own, which the Studio's page never changes.
    nonisolated static let row = RowTab<ColorsAction>(key: "colors.action", fallback: .pick)

    @Published var doc: ColorDocument {
        didSet { if live, !isDemo { scheduleSave() } }
    }
    @Published var page: Page = .palette
    /// The image the palette came from, while it is open (its marks are in the document).
    @Published var image: PaletteImage?
    @Published var showingImage = true
    /// The block that shows its shades in its place.
    @Published var shadesOf: String?
    /// The palettes replaced by Generate, an image or a saved palette, the last one first (12).
    @Published var recent: [[Swatch]] = [] {
        didSet {
            guard live, !isDemo else { return }
            UserDefaults.standard.set(recent.map { $0.map(\.color.hex) }, forKey: Keys.recent)
            UserDefaults.standard.set(recent.map { $0.map(\.locked) }, forKey: Keys.recentLocks)
        }
    }
    /// A short word on what just happened or was refused, for 2 s.
    @Published private(set) var message: String?
    /// The text the contrast is judged on.
    @Published var specimen = "The quick brown fox"
    @Published var variants: Variants {
        didSet { if live, !isDemo { UserDefaults.standard.set(variants.rawValue, forKey: Keys.variants) } }
    }
    @Published private(set) var history: [RGBColor]
    @Published var paletteFormat: PaletteFormat {
        didSet { if live { UserDefaults.standard.set(paletteFormat.rawValue, forKey: Keys.paletteFormat) } }
    }
    /// How Generate and + place their hues, beside Generate.
    @Published var generateMethod: GenerateMethod {
        didSet { if live { UserDefaults.standard.set(generateMethod.rawValue, forKey: Keys.generateMethod) } }
    }
    /// The palettes in macOS's color lists (~/Library/Colors).
    @Published var savedPalettes: [String] = []
    /// ⌘Z: the document and the image (the window asks for it, see windowWillReturnUndoManager).
    let undo = UndoManager()

    // Settings
    /// The format copied, by Pick and from the swatches.
    @Published var preferred: ColorNotation {
        didSet { if live { UserDefaults.standard.set(preferred.rawValue, forKey: Keys.notation) } }
    }
    @Published var hexStyle: HexStyle {
        didSet { if live { UserDefaults.standard.set(hexStyle.rawValue, forKey: Keys.hexStyle) } }
    }
    @Published var historyLimit: Int {
        didSet {
            if live { UserDefaults.standard.set(historyLimit, forKey: Keys.historyLimit) }
            if history.count > historyLimit {
                history = Array(history.prefix(historyLimit))
                saveHistory()
            }
        }
    }

    var color: RGBColor { doc.color }
    var source: RGBColor { doc.source }
    var background: RGBColor { doc.background }
    var palette: [Swatch] { doc.palette }
    var active: Swatch? { doc.active }
    var isRestorable: Bool { doc.color != doc.source }
    /// What was copied last, as text (what the clipboard got, or would have in a test).
    private(set) var lastCopiedText: String?

    /// False in tests: nothing saved, nothing copied to the clipboard, nothing shown on the screen.
    let live: Bool
    /// Set by AppDelegate (see Capture.hasPermission): the loupe needs Screen Recording.
    var hasPermission: () -> Bool = { true }
    /// Tests only: what the loupe returns instead of the screen (called as it would pick).
    var testPicker: (() -> [RGBColor]?)?
    private var isOpen: Bool { KanifWindows.shared.isOpen(window) }
    private var picking = false
    private(set) var isDemo = false
    private var resetMessage: DispatchWorkItem?
    private var pendingSave: DispatchWorkItem?

    private enum Keys {
        static let variants = "colorPicker.variants"
        static let notation = "colorPicker.notation"
        static let hexStyle = "colorPicker.hexStyle"
        static let history = "colorPicker.history"
        static let historyLimit = "colorPicker.historyLimit"
        static let place = "colorPicker.topLeft"
        static let palette = "colorPicker.palette"
        static let paletteLocks = "colorPicker.paletteLocks"
        static let chosen = "colorPicker.chosen"
        static let savedName = "colorPicker.savedName"
        static let savedColors = "colorPicker.savedColors"
        static let recent = "colorPicker.recent"
        static let recentLocks = "colorPicker.recentLocks"
        static let paletteFormat = "colorPicker.paletteFormat"
        static let generateMethod = "colorPicker.generateMethod"
    }

    init(live: Bool = true) {
        self.live = live
        let defaults = UserDefaults.standard
        func value<T>(_ read: () -> T?, _ fallback: T) -> T { live ? read() ?? fallback : fallback }
        variants = value({ defaults.string(forKey: Keys.variants).flatMap(Variants.init(rawValue:)) }, .scale)
        preferred = value({ defaults.string(forKey: Keys.notation).flatMap(ColorNotation.init(rawValue:)) }, .hex)
        hexStyle = value({ defaults.string(forKey: Keys.hexStyle).flatMap(HexStyle.init(rawValue:)) }, .upper)
        let limit = live ? defaults.integer(forKey: Keys.historyLimit) : 0
        historyLimit = Self.historyLimits.contains(limit) ? limit : 24
        history = value({ defaults.stringArray(forKey: Keys.history)?.compactMap { RGBColor(parsing: $0) } }, [])
        paletteFormat = value({ defaults.string(forKey: Keys.paletteFormat).flatMap(PaletteFormat.init(rawValue:)) }, .css)
        generateMethod = value({ defaults.string(forKey: Keys.generateMethod).flatMap(GenerateMethod.init(rawValue:)) }, .auto)
        // The document as it was left: its colors, their locks, the ✓, the saved palette on show.
        var doc = ColorDocument()
        if live {
            let colors = (defaults.stringArray(forKey: Keys.palette) ?? []).compactMap { RGBColor(parsing: $0) }
            let locks = defaults.array(forKey: Keys.paletteLocks) as? [Bool] ?? []
            doc.palette = colors.prefix(Self.paletteSizes.upperBound).enumerated()
                .map { Swatch($0.element, locked: locks.indices.contains($0.offset) && locks[$0.offset]) }
            let chosen = defaults.object(forKey: Keys.chosen) as? Int
            doc.select(chosen.flatMap { doc.palette.indices.contains($0) ? doc.palette[$0].id : nil })
            doc.savedName = defaults.string(forKey: Keys.savedName)
            doc.savedColors = defaults.stringArray(forKey: Keys.savedColors)
        }
        self.doc = doc
        super.init(title: "Colors", width: KanifUI.Width.color, placeKey: Keys.place, settingsTitle: "Colors Settings")
        if live {
            let locks = defaults.array(forKey: Keys.recentLocks) as? [[Bool]] ?? []
            recent = (defaults.array(forKey: Keys.recent) as? [[String]] ?? []).enumerated().map { i, codes in
                codes.compactMap { RGBColor(parsing: $0) }.enumerated().map { j, color in
                    Swatch(color, locked: locks.indices.contains(i) && locks[i].indices.contains(j) && locks[i][j])
                }
            }
            .filter { !$0.isEmpty }
        }
        undo.levelsOfUndo = 60
    }

    /// The document is written a moment after it stops changing (a drag changes it every frame).
    private func scheduleSave() {
        pendingSave?.cancel()
        let save = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveDocument() } }
        pendingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: save)
    }

    private func saveDocument() {
        let defaults = UserDefaults.standard
        defaults.set(doc.palette.map(\.color.hex), forKey: Keys.palette)
        defaults.set(doc.palette.map(\.locked), forKey: Keys.paletteLocks)
        defaults.set(doc.palette.firstIndex { $0.id == doc.selected }, forKey: Keys.chosen)
        defaults.set(doc.savedName, forKey: Keys.savedName)
        defaults.set(doc.savedColors, forKey: Keys.savedColors)
    }

    /// A short word under the strip, gone after 2 s.
    func notify(_ text: String) {
        resetMessage?.cancel()
        message = text
        let reset = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.message = nil } }
        resetMessage = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: reset)
    }

    /// Whether a page can open: Adjust needs a color (the button and View › Adjust say the same).
    func canOpen(_ page: Page) -> Bool { page != .adjust || !palette.isEmpty }

    /// Another page under the strip; the shades and the typing end.
    func open(_ page: Page) {
        guard canOpen(page) else { return }
        window?.makeFirstResponder(nil)
        showingSettings = false
        shadesOf = nil
        self.page = page
    }

    // MARK: Undo

    private struct Snapshot {
        let doc: ColorDocument
        let image: PaletteImage?
    }

    /// Before a change ⌘Z can take back: the document and the image together.
    func record() {
        let before = Snapshot(doc: doc, image: image)
        undo.registerUndo(withTarget: self) { $0.restore(before) }
    }

    private func restore(_ state: Snapshot) {
        let now = Snapshot(doc: doc, image: image)
        undo.registerUndo(withTarget: self) { $0.restore(now) } // ⇧⌘Z
        var doc = state.doc
        if let name = doc.savedName, !FileManager.default.fileExists(atPath: savedFile(name).path) {
            doc.savedName = nil
            doc.savedColors = nil
        }
        self.doc = doc
        // The image shows again only when it is another one (closed, it stays closed).
        if state.image?.image !== image?.image { showingImage = true }
        image = state.image
        shadesOf = nil
        refreshSavedPalettes()
    }

    @objc func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { undo }

    /// A color written the way the settings say (HEX style).
    func text(_ notation: ColorNotation, _ color: RGBColor) -> String {
        notation.string(for: color, hexStyle: hexStyle)
    }

    func hex(_ color: RGBColor) -> String { hexStyle.format(color) }

    // MARK: The color on show and the background

    func select(_ id: String) {
        guard doc.palette.contains(where: { $0.id == id }) else { return }
        window?.makeFirstResponder(nil)
        doc.select(id)
    }

    /// ← →: the neighbour, round the ends.
    func selectOffset(_ by: Int) {
        guard !palette.isEmpty else { return }
        let index = palette.firstIndex { $0.id == doc.selected } ?? 0
        select(palette[(index + by + palette.count) % palette.count].id)
    }

    /// Typed, pasted, picked for Color or Contrast's text: the chosen color takes it; with
    /// nothing chosen, the loose color does.
    func setColor(_ value: RGBColor) {
        guard value != color || isRestorable else { return }
        record()
        if let id = doc.selected { doc.paint(value, id: id) }
        doc.color = value
        doc.source = value
    }

    /// The editor, live: its ⌘Z was recorded as it opened.
    func editColor(_ value: RGBColor) {
        if let id = doc.selected { doc.paint(value, id: id) }
        doc.color = value
        doc.source = value
    }

    /// A step of a band, or « Use #… » in Contrast: tried on the chosen color, without losing the
    /// one it came from (Restore).
    func tryColor(_ value: RGBColor) {
        guard value != color else { return }
        record()
        let original = doc.source
        if let id = doc.selected { doc.paint(value, id: id) }
        doc.color = value
        doc.source = original
    }

    func restore() { setColor(doc.source) }

    func setBackground(_ value: RGBColor) {
        guard value != background else { return }
        record()
        doc.background = value
    }

    /// The editor of Contrast's background, live.
    func editBackground(_ value: RGBColor) { doc.background = value }

    func swap() {
        record()
        let text = doc.color
        if let id = doc.selected { doc.paint(doc.background, id: id) }
        doc.color = doc.background
        doc.source = doc.background
        doc.background = text
    }

    /// Use as Text (right-click on a color): a color of the palette becomes the chosen one; any
    /// other stands alone, nothing chosen, so that no block is repainted. Contrast shows it.
    func useAsText(_ value: RGBColor) {
        if let swatch = palette.first(where: { $0.color == value }) {
            select(swatch.id)
        } else {
            record()
            doc.selected = nil
            doc.color = value
            doc.source = value
        }
        open(.contrast)
    }

    /// Use as Background (right-click on a color): Contrast shows it.
    func useAsBackground(_ value: RGBColor) {
        setBackground(value)
        open(.contrast)
    }

    // MARK: Picking

    /// Colors…'s row. Pick: one color on the screen, copied, and that's all. Studio: the Studio,
    /// and that's all.
    func pickFromPanel(returningTo app: NSRunningApplication?) async {
        switch Self.row.current {
        case .pick:
            guard let picked = await loupe(returningTo: app)?.first else { return }
            self.picked(picked)
            if let app, app != NSRunningApplication.current { app.activate() }
        case .studio:
            showingSettings = false
            show(returningTo: app)
        }
    }

    /// Pick's color: copied in the format of the settings, kept in the history, said in a short
    /// confirmation. Nothing opens, the palette doesn't change.
    func picked(_ color: RGBColor) {
        remember(color)
        let copied = text(preferred, color)
        copyToClipboard(copied)
        if live { ToastHUD.shared.show("Copied \(copied)", swatch: color.nsColor) }
    }

    /// The Studio's Pick (or ↩): Kanif's loupe and its plate, as many clicks as there is room;
    /// the colors go at the end, the last one chosen. Full: refused before the loupe opens.
    func pickForPalette() async {
        let room = Self.paletteSizes.upperBound - palette.count
        guard room > 0 else { return notify("Palette full · 8 colors") }
        guard let picked = await loupe(.palette(room: room), returningTo: nil), !picked.isEmpty else { return }
        record()
        for color in picked.prefix(room) { doc.palette.append(Swatch(color)) }
        doc.select(doc.palette.last?.id)
        picked.forEach(remember)
        show()
    }

    /// An eyedropper of the Studio: Edit Color's and Contrast's text (the chosen color),
    /// Contrast's background.
    func pickInto(_ target: PickTarget) async {
        guard let picked = await loupe(returningTo: nil)?.first else { return }
        switch target {
        case .chosen: setColor(picked)
        case .background: setBackground(picked)
        }
        remember(picked)
        show()
    }

    /// The colors clicked with Kanif's loupe (one, unless `gathering` says more); nil if cancelled,
    /// which brings back the app that was in front. The Studio stays on the screen, frozen with it:
    /// the tool doesn't vanish, and its own colors can be picked. It needs the Screen Recording
    /// permission, asked here for every eyedropper of Colors… (Pick, the Studio's Pick and its
    /// eyedroppers).
    private func loupe(_ gathering: ZoneSelector.Gathering? = nil, returningTo app: NSRunningApplication?) async -> [RGBColor]? {
        guard live || testPicker != nil, !picking, hasPermission() else { return nil }
        picking = true
        defer { picking = false }
        let taken: [NSColor]?
        if let testPicker { taken = testPicker()?.map(\.nsColor) } else { taken = await ZoneSelector.shared.pickColors(gathering) }
        guard let picked = taken else {
            if window?.isVisible != true, let app, app != NSRunningApplication.current { app.activate() }
            return nil
        }
        return picked.map(RGBColor.init)
    }

    // MARK: Copying

    /// A line of Color's values.
    func copy(_ notation: ColorNotation) {
        copyToClipboard(text(notation, color))
        flashCopied("code.\(notation.rawValue)")
    }

    /// A swatch (a block, a step, the history…), in the preferred format unless another is given.
    func copy(_ color: RGBColor, as notation: ColorNotation? = nil, id: String) {
        copyToClipboard(text(notation ?? preferred, color))
        flashCopied(id)
    }

    /// Several colors (a harmony), separated by commas, each in the preferred format.
    func copyList(_ colors: [RGBColor], id: String) {
        copyToClipboard(colors.map { text(preferred, $0) }.joined(separator: ", "))
        flashCopied(id)
    }

    /// Contrast's pair, as CSS.
    func copyPair() {
        copyToClipboard("color: \(color.hex);\nbackground-color: \(background.hex);")
        flashCopied("pair")
    }

    /// The palette as a CSS gradient.
    func copyGradient() {
        copyToClipboard("linear-gradient(90deg, " + palette.map(\.color.hex).joined(separator: ", ") + ")")
        flashCopied("gradient")
    }

    /// A step of a band, or a color of the history: tried on the chosen color, and copied.
    func sample(_ color: RGBColor, id: String) {
        tryColor(color)
        copy(color, id: id)
    }

    func removeFromHistory(_ color: RGBColor) {
        history.removeAll { $0 == color }
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    func remember(_ color: RGBColor) {
        guard !isDemo else { return }
        history = Array(([color] + history.filter { $0 != color }).prefix(historyLimit))
        saveHistory()
    }

    private func saveHistory() {
        if live { UserDefaults.standard.set(history.map(\.hex), forKey: Keys.history) }
    }

    func copyToClipboard(_ text: String) {
        guard !isDemo else { return }
        lastCopiedText = text
        if live { Clipboard.copy(text) }
    }

    // MARK: Menu commands (see MainMenu)

    /// Edit › Copy (the window passes it to its delegate): the palette on the palette's page, the
    /// color on show elsewhere.
    @objc(copy:) func copyMenuAction(_ sender: Any?) {
        if page == .palette, !palette.isEmpty { copyPalette() } else { copy(preferred) }
    }

    /// Edit › Paste: a code, a list of codes, or an image.
    @objc(paste:) func pasteMenuAction(_ sender: Any?) {
        let board = NSPasteboard.general
        if let text = board.string(forType: .string) {
            paste(text: text)
        } else if let image = NSImage(pasteboard: board) {
            take(image)
        } else {
            notify("Paste HEX, RGB or an image")
        }
    }

    /// View › Palette, Color, Adjust, Contrast (⌘1…⌘4): the item's tag is its index.
    @objc func showPage(_ sender: NSMenuItem) {
        guard Page.allCases.indices.contains(sender.tag) else { return }
        open(Page.allCases[sender.tag])
    }

    /// The lock keys by their place on the keyboard (the row of digits, or the keypad), so that a
    /// keyboard where 1 needs ⇧ (AZERTY) locks without it.
    private static let lockKeys: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8,
                                                  83: 1, 84: 2, 85: 3, 86: 4, 87: 5, 88: 6, 89: 7, 91: 8]

    /// Keys of the window, unless a field has the keyboard: ↩ picks for the palette, the space
    /// bar generates, Delete removes the chosen color, ← → choose the neighbour, 1…8 lock or unlock
    /// that color, Esc closes the shades, then goes back to the palette.
    func handle(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty, !showingSettings else { return false }
        if let digit = Self.lockKeys[event.keyCode], palette.indices.contains(digit - 1) {
            if !event.isARepeat { toggleLock(palette[digit - 1].id) }
            return true
        }
        switch event.keyCode {
        case 36, 76:
            pickFromMenu(nil)
        case 49:
            if !event.isARepeat { generate() }
        case 51, 117:
            removeChosen()
        case 123:
            selectOffset(-1)
        case 124:
            selectOffset(1)
        case 53 where shadesOf != nil:
            shadesOf = nil
        case 53 where page != .palette:
            open(.palette)
        default:
            return false
        }
        return true
    }

    /// Edit › Pick Color from Screen, and ↩: the Studio's Pick.
    @objc func pickFromMenu(_ sender: Any?) {
        Task { await pickForPalette() }
    }

    // MARK: Showing and closing

    func show(returningTo app: NSRunningApplication? = nil) {
        guard live else { return }
        refreshSavedPalettes()
        let window = prepareWindow()
        let wasOpen = isOpen
        KanifWindows.shared.show(window, returningTo: app)
        // No field has the keyboard as the window opens: ↩ picks, ⌘C copies.
        if !wasOpen { window.makeFirstResponder(nil) }
    }

    override var keepsPlace: Bool { !isDemo && super.keepsPlace }

    override func windowContent() -> AnyView { AnyView(ColorPickerView(model: self)) }

    /// Its own kind of window: it takes the Studio's keys.
    override func makeWindow(_ content: AnyView) -> NSWindow {
        let window = KanifWindows.make(windowTitle, width: windowWidth, content: content, as: ColorPickerWindow.self, firstMouse: true)
        window.keys = { [weak self] in self?.handle($0) ?? false }
        return window
    }

    /// Developer aid: `Kanif --demo-color "#3A7BD5" [palette|color|adjust|contrast|scale|tints|shades|tones|harmony|history|settings] [dark]`
    /// opens the window on the starting palette (two colors locked, the third chosen) with a sample
    /// history, without copying or saving anything, and prints the window number (for
    /// `screencapture -l`). `--demo-image <file>` takes an image's colors into the palette;
    /// `--demo-background "#FFF4DE"` sets Contrast's background.
    func demo(_ color: RGBColor, view: String?, dark: Bool) {
        isDemo = true
        var doc = ColorDocument(color: color, source: color)
        doc.palette = Self.startingPalette.compactMap { RGBColor(parsing: $0) }.enumerated().map { Swatch($0.element, locked: $0.offset < 2) }
        doc.select(doc.palette[2].id)
        if let back = DeveloperAids.value(after: "--demo-background").flatMap(RGBColor.init(parsing:)) { doc.background = back }
        self.doc = doc
        if let variants = view.flatMap(Variants.init(rawValue:)) {
            self.variants = variants
            page = .color
        }
        if let page = view.flatMap(Page.init(rawValue:)) { self.page = page }
        history = ["#3A7BD5", "#F74A3B", "#21DBCC", "#FFD129", "#1E2230", "#F4F5F7", "#8E5CF6", "#34EB73",
                   "#E8A33D", "#C2185B"].compactMap { RGBColor(parsing: $0) }
        // `--demo-sample "#1A2C6F"`: a shade tried, as when there is something to restore.
        if let tried = DeveloperAids.value(after: "--demo-sample").flatMap(RGBColor.init(parsing:)) { tryColor(tried) }
        if let image = DeveloperAids.value(after: "--demo-image").flatMap(NSImage.init(contentsOfFile:)) { take(image) }
        let window = prepareWindow()
        if dark { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if view == "settings" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.showingSettings = true } }
        if let snapshot = WindowSnapshot.request {
            // Off screen and transparent, without taking the focus: never on the user's screen.
            WindowSnapshot.offScreen(window)
            window.makeFirstResponder(nil)
            WindowSnapshot.take({ window.attachedSheet ?? window }, to: snapshot.path, dark: snapshot.dark)
            return
        }
        show()
        print("color-window \(window.windowNumber)")
        fflush(stdout)
    }
}

/// The window's own keys (ColorWindow.handle), unless a field has the keyboard (it then ends the
/// typing) or a sheet shows.
final class ColorPickerWindow: NSWindow {
    var keys: (NSEvent) -> Bool = { _ in false }

    override func keyDown(with event: NSEvent) {
        if attachedSheet == nil, keys(event) { return }
        super.keyDown(with: event)
    }
}

extension ColorWindow: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(showPage(_:)):
            item.state = Page.allCases.firstIndex(of: page) == item.tag ? .on : .off
            return window?.isKeyWindow == true && Page.allCases.indices.contains(item.tag) && canOpen(Page.allCases[item.tag])
        case #selector(copyMenuAction(_:)), #selector(pasteMenuAction(_:)), #selector(pickFromMenu(_:)):
            return window?.isKeyWindow == true
        default:
            return true
        }
    }
}

/// Kanif's menus, seen only while one of its windows is open (Kanif is otherwise menu bar only).
/// ⌘Q closes the windows: Kanif itself stays in the menu bar (quit it from its settings).
enum MainMenu {
    @MainActor static func make() -> NSMenu {
        let colors = ColorWindow.shared
        let main = NSMenu()

        let app = NSMenu(title: "Kanif")
        app.addItem(withTitle: "About Kanif", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        // No target: the app delegate takes it.
        app.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.checkForUpdates(_:)), keyEquivalent: "")
        app.addItem(.separator())
        // No target: the Studio takes it when in front, else the app delegate (Kanif's settings).
        app.addItem(withTitle: "Settings…", action: #selector(ColorWindow.openSettings(_:)), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Kanif", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        // The app delegate turns it into closing the windows (applicationShouldTerminate).
        app.addItem(withTitle: "Close Kanif's Windows", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // Standard items: a window hands Copy and Paste to its delegate (a color, a QR code).
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        // ↩ does it too, from the window itself: as a menu key, it would take the fields' Return.
        edit.addItem(withTitle: "Pick Color from Screen", action: #selector(ColorWindow.pickFromMenu(_:)), keyEquivalent: "").target = colors

        let view = NSMenu(title: "View")
        for (index, page) in ColorWindow.Page.allCases.enumerated() {
            let item = view.addItem(withTitle: page.title, action: #selector(ColorWindow.showPage(_:)), keyEquivalent: "\(index + 1)")
            item.tag = index
            item.target = colors
        }

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")

        for menu in [app, edit, view, window] {
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
        }
        NSApp.windowsMenu = window
        return main
    }
}


