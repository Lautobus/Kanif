import AppKit
import Combine
import SwiftUI

// The Color Picker window, in three tabs: Color (the color picked with Kanif's loupe, in every
// notation, with its tints, shades, harmonies and the colors picked before), Palette (2 to 8 colors
// built together, see ColorPalette.swift) and Contrast (the color as text on a background, and
// what it is readable for). It belongs to Kanif (no other app, no other permission): while it is
// open, Kanif shows in the Dock and in ⌘Tab like any app, and goes back to the menu bar only when
// the window is closed.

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

@MainActor
final class ColorWindow: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = ColorWindow()

    /// The window's three tabs.
    enum Tab: String, CaseIterable {
        case color, palette, contrast
        var title: String { rawValue.capitalized }
    }

    /// The variants at the bottom of Color.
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

    static let historyLimits = [12, 24, 48]

    @Published var tab: Tab = .color
    /// The foreground: the color looked at, in Color, and the text in Contrast.
    @Published private(set) var color = RGBColor(r: 0.23, g: 0.48, b: 0.84)
    /// The color picked, pasted or typed, which the variants start from: trying one changes
    /// `color` only, and Restore Original comes back here.
    @Published private(set) var source = RGBColor(r: 0.23, g: 0.48, b: 0.84)
    @Published private(set) var background = RGBColor.white
    /// The text the contrast is judged on.
    @Published var specimen = "The quick brown fox"
    @Published var variants: Variants {
        didSet { if !isDemo { UserDefaults.standard.set(variants.rawValue, forKey: Keys.variants) } }
    }
    @Published var showingSettings = false
    @Published private(set) var history: [RGBColor]
    /// What was just copied (a value or a swatch), for its short « Copied » state.
    @Published private(set) var lastCopied: String?

    // The palette (ColorPalette.swift)
    @Published var palette: [Swatch] {
        didSet { if !isDemo { savePaletteState() } }
    }
    /// The blocks checked, as in the Finder: a pick or a click in the image goes to the first one.
    @Published var checked: Set<String> = []
    /// The image the palette was taken from, while it shows.
    @Published var sample: PaletteImage?
    @Published var paletteFormat: PaletteFormat {
        didSet { UserDefaults.standard.set(paletteFormat.rawValue, forKey: Keys.paletteFormat) }
    }
    /// The palettes in macOS's color lists (~/Library/Colors).
    @Published var savedPalettes: [String] = []
    /// Counts Generate's rounds: each turns the hues another way.
    var generation = 0
    /// ⌘Z: the palette, the color tried, the background (the window asks for it, see windowWillReturnUndoManager).
    let undo = UndoManager()

    // Settings
    /// Off: a pick only shows the color, without touching the clipboard.
    @Published var copyWhenPicking: Bool {
        didSet { UserDefaults.standard.set(copyWhenPicking, forKey: Keys.copyWhenPicking) }
    }
    /// The format copied, when picking and from the swatches.
    @Published var preferred: ColorNotation {
        didSet { UserDefaults.standard.set(preferred.rawValue, forKey: Keys.notation) }
    }
    @Published var hexStyle: HexStyle {
        didSet { UserDefaults.standard.set(hexStyle.rawValue, forKey: Keys.hexStyle) }
    }
    @Published var historyLimit: Int {
        didSet {
            UserDefaults.standard.set(historyLimit, forKey: Keys.historyLimit)
            if history.count > historyLimit {
                history = Array(history.prefix(historyLimit))
                saveHistory()
            }
        }
    }
    /// Off: a pick only copies the color, with a short confirmation, and the window stays closed.
    @Published var openAfterPick: Bool {
        didSet { UserDefaults.standard.set(openAfterPick, forKey: Keys.openAfterPick) }
    }

    private(set) var window: NSWindow?
    private var isOpen: Bool { KanifWindows.shared.isOpen(window) }
    /// Keeps the toolbar's delegate alive.
    private var toolbarOwner: AnyObject?
    private var picking = false
    private(set) var isDemo = false
    private var copiedReset: DispatchWorkItem?

    private enum Keys {
        static let variants = "colorPicker.variants"
        static let copyWhenPicking = "colorPicker.copyWhenPicking"
        static let notation = "colorPicker.notation"
        static let hexStyle = "colorPicker.hexStyle"
        static let history = "colorPicker.history"
        static let historyLimit = "colorPicker.historyLimit"
        static let openAfterPick = "colorPicker.openAfterPick"
        static let place = "colorPicker.topLeft"
        static let palette = "colorPicker.palette"
        static let paletteLocks = "colorPicker.paletteLocks"
        static let paletteFormat = "colorPicker.paletteFormat"
    }

    override init() {
        let defaults = UserDefaults.standard
        variants = defaults.string(forKey: Keys.variants).flatMap(Variants.init(rawValue:)) ?? .scale
        copyWhenPicking = defaults.object(forKey: Keys.copyWhenPicking) as? Bool ?? true
        preferred = defaults.string(forKey: Keys.notation).flatMap(ColorNotation.init(rawValue:)) ?? .hex
        hexStyle = defaults.string(forKey: Keys.hexStyle).flatMap(HexStyle.init(rawValue:)) ?? .upper
        let limit = defaults.integer(forKey: Keys.historyLimit)
        historyLimit = Self.historyLimits.contains(limit) ? limit : 24
        openAfterPick = defaults.object(forKey: Keys.openAfterPick) as? Bool ?? true
        history = (defaults.stringArray(forKey: Keys.history) ?? []).compactMap { RGBColor(parsing: $0) }
        paletteFormat = defaults.string(forKey: Keys.paletteFormat).flatMap(PaletteFormat.init(rawValue:)) ?? .css
        let colors = (defaults.stringArray(forKey: Keys.palette) ?? []).compactMap { RGBColor(parsing: $0) }
        let locks = defaults.array(forKey: Keys.paletteLocks) as? [Bool] ?? []
        palette = Self.paletteSizes.contains(colors.count)
            ? colors.enumerated().map { Swatch($0.element, locked: locks.indices.contains($0.offset) && locks[$0.offset]) }
            : Self.startingPalette.compactMap { RGBColor(parsing: $0) }.map { Swatch($0) }
        super.init()
    }

    private func savePaletteState() {
        UserDefaults.standard.set(palette.map(\.color.hex), forKey: Keys.palette)
        UserDefaults.standard.set(palette.map(\.locked), forKey: Keys.paletteLocks)
    }

    // MARK: Undo

    private struct Snapshot {
        let color: RGBColor
        let source: RGBColor
        let background: RGBColor
        let palette: [Swatch]
        let checked: Set<String>
        let sample: PaletteImage?
    }

    private var snapshot: Snapshot { Snapshot(color: color, source: source, background: background, palette: palette, checked: checked, sample: sample) }

    /// Before a change ⌘Z can take back.
    func record() {
        let before = snapshot
        undo.registerUndo(withTarget: self) { $0.restore(before) }
    }

    private func restore(_ state: Snapshot) {
        let now = snapshot
        undo.registerUndo(withTarget: self) { $0.restore(now) } // ⇧⌘Z
        color = state.color
        source = state.source
        background = state.background
        palette = state.palette
        checked = state.checked
        sample = state.sample
    }

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { undo }

    /// A color written the way the settings say (HEX style).
    func text(_ notation: ColorNotation, _ color: RGBColor) -> String {
        notation.string(for: color, hexStyle: hexStyle)
    }

    func hex(_ color: RGBColor) -> String { hexStyle.format(color) }

    // MARK: Foreground and background

    /// A new color to look at: picked, pasted, typed, or taken back from the history.
    private func start(with color: RGBColor) {
        record()
        self.color = color
        source = color
        remember(color)
    }

    /// A color of the palette shown: the variants start from it, the history doesn't keep it.
    func look(at color: RGBColor, recording: Bool = true) {
        if recording { record() }
        self.color = color
        source = color
    }

    /// Use #… in Contrast: tried as a variant is (Restore, in Color, brings the color back).
    func tryColor(_ color: RGBColor) {
        record()
        self.color = color
    }

    /// Typed in the foreground's field.
    func type(_ color: RGBColor) { start(with: color) }

    func setBackground(_ color: RGBColor) {
        record()
        background = color
    }

    func swap() {
        record()
        let foreground = color
        color = background
        source = background
        background = foreground
    }

    var isRestorable: Bool { color != source }
    func restore() {
        record()
        color = source
    }

    // MARK: Picking

    /// Kanif's loupe, then the color is copied in the preferred format and shown in this window
    /// (or only confirmed, if the window is set not to open). Cancelling brings back the window if
    /// it was shown, or else the app that was in front. The window closed, the color opens Color;
    /// open, it goes where one is looking: the color on show, or the palette's checked block.
    func pick(returningTo app: NSRunningApplication?) async {
        guard let picked = await loupe(returningTo: app) else { return }
        let wasOpen = isOpen
        if wasOpen, tab == .palette {
            putPicked(picked)
            remember(picked)
        } else {
            start(with: picked)
        }
        if !wasOpen { tab = .color }
        let shows = wasOpen || openAfterPick
        // A pick that shows nothing has to leave something: it copies whatever the setting.
        let copies = copyWhenPicking || !shows
        let copied = text(preferred, picked)
        if copies { copyToClipboard(copied) }
        if shows {
            showingSettings = false
            show(returningTo: app)
            if copies { flashCopied("code.\(preferred.rawValue)") }
        } else {
            ToastHUD.shared.show("Copied \(copied)", swatch: picked.nsColor)
            if let app, app != NSRunningApplication.current { app.activate() }
        }
    }

    /// The background, picked on screen like a color.
    func pickBackground() async {
        guard let picked = await loupe(returningTo: nil) else { return }
        setBackground(picked)
        show()
    }

    private func loupe(returningTo app: NSRunningApplication?) async -> RGBColor? {
        guard !picking else { return nil }
        picking = true
        defer { picking = false }
        let wasShown = window?.isVisible == true
        window?.orderOut(nil) // out of the way of what's under it
        try? await Task.sleep(for: .milliseconds(180))
        guard let picked = await ZoneSelector.shared.pickColor() else {
            if wasShown {
                show()
            } else if let app, app != NSRunningApplication.current {
                app.activate()
            }
            return nil
        }
        return RGBColor(picked)
    }

    // MARK: Copying

    /// A line of the Codes tab.
    func copy(_ notation: ColorNotation) {
        copyToClipboard(text(notation, color))
        flashCopied("code.\(notation.rawValue)")
    }

    /// A swatch (tone, harmony, history…), in the preferred format unless another is given.
    func copy(_ color: RGBColor, as notation: ColorNotation? = nil, id: String) {
        copyToClipboard(text(notation ?? preferred, color))
        flashCopied(id)
    }

    /// Several colors (a harmony), separated by commas, each in the preferred format.
    func copyList(_ colors: [RGBColor], id: String) {
        copyToClipboard(colors.map { text(preferred, $0) }.joined(separator: ", "))
        flashCopied(id)
    }

    /// A color of the history: it becomes the one the variants start from, and is copied.
    func use(_ color: RGBColor) {
        start(with: color)
        copy(color, id: "history.\(color.hex)")
    }

    /// A shade, a tone or a harmony: tried on the same background, and copied. The variants stay
    /// where they are, and the history keeps only colors picked or typed.
    func sample(_ color: RGBColor, id: String) {
        record()
        self.color = color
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
        UserDefaults.standard.set(history.map(\.hex), forKey: Keys.history)
    }

    func copyToClipboard(_ text: String) {
        guard !isDemo else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func flashCopied(_ id: String) {
        lastCopied = id
        copiedReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if self?.lastCopied == id { self?.lastCopied = nil } }
        }
        copiedReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: reset)
    }

    // MARK: Menu commands (see MainMenu)

    /// Edit › Copy (the window passes it to its delegate): the color, in the preferred format.
    @objc(copy:) func copyMenuAction(_ sender: Any?) { copy(preferred) }

    /// Edit › Paste: a color copied elsewhere (#RRGGBB or rgb()), to see its codes, tones,
    /// harmonies and contrast.
    @objc(paste:) func pasteMenuAction(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string), let pasted = RGBColor(parsing: text) else {
            NSSound.beep()
            ToastHUD.shared.show("No HEX or RGB color in the clipboard", symbol: "exclamationmark.circle")
            return
        }
        start(with: pasted)
    }

    /// View › Color, Palette, Contrast (⌘1…⌘3): the item's tag is its index.
    @objc func showTab(_ sender: NSMenuItem) {
        guard Tab.allCases.indices.contains(sender.tag) else { return }
        tab = Tab.allCases[sender.tag]
    }

    /// Edit › Select All (⌘A) on the Palette tab: every block.
    @objc func selectAll(_ sender: Any?) {
        guard tab == .palette else { return }
        checked = Set(palette.map(\.id))
    }

    /// Keys of the window: ↩ picks; on the Palette tab, the space bar generates and Delete removes
    /// the blocks checked. A field with the keyboard keeps its keys.
    func handle(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 36, 76:
            pickFromMenu(nil)
            return true
        case 49 where tab == .palette:
            generate()
            return true
        case 51, 117 where tab == .palette && !checked.isEmpty:
            removeSwatches(checked)
            return true
        default:
            return false
        }
    }

    /// The gear.
    @objc func toggleSettings(_ sender: Any?) { showingSettings.toggle() }

    /// Kanif › Settings… (⌘,) while this window is in front: its own settings (else Kanif's,
    /// through the app delegate).
    @objc func openSettings(_ sender: Any?) { showingSettings.toggle() }

    @objc func pickFromMenu(_ sender: Any?) {
        Task { await pick(returningTo: nil) }
    }

    // MARK: Showing and closing

    func show(returningTo app: NSRunningApplication? = nil) {
        refreshSavedPalettes()
        let window = self.window ?? makeWindow()
        let wasOpen = isOpen
        KanifWindows.shared.show(window, returningTo: app)
        // No field has the keyboard as the window opens: ↩ picks again, ⌘C copies the color.
        if !wasOpen { window.makeFirstResponder(nil) }
    }

    func windowWillClose(_ notification: Notification) {
        showingSettings = false
        if let window { KanifWindows.shared.closed(window) }
    }

    func windowDidMove(_ notification: Notification) {
        if let window, !isDemo { KanifWindows.remember(window, Keys.place) }
    }

    private func makeWindow() -> NSWindow {
        let window = KanifWindows.make("Color Picker", width: KanifUI.Width.color, content: ColorPickerView(model: self),
                                       as: ColorPickerWindow.self)
        window.keys = { [weak self] in self?.handle($0) ?? false }
        let toolbar = GearToolbar(model: self)
        window.toolbar = toolbar.toolbar
        toolbarOwner = toolbar
        KanifWindows.place(window, Keys.place)
        window.delegate = self
        self.window = window
        return window
    }

    /// Developer aid: `Kanif --demo-color "#3A7BD5" [color|palette|contrast|scale|tints|shades|tones|harmony|history|settings] [dark]`
    /// opens the window with sample history and the starting palette (two blocks locked, the
    /// third checked), without copying or saving anything, and prints the window number (for
    /// `screencapture -l`). `--demo-image <file>` takes an image's colors into the palette;
    /// `--demo-background "#FFF4DE"` sets Contrast's background.
    func demo(_ color: RGBColor, view: String?, dark: Bool) {
        isDemo = true
        self.color = color
        source = color
        palette = Self.startingPalette.compactMap { RGBColor(parsing: $0) }.enumerated().map { Swatch($0.element, locked: $0.offset < 2) }
        checked = [palette[2].id]
        if let variants = view.flatMap(Variants.init(rawValue:)) { self.variants = variants }
        if let tab = view.flatMap(Tab.init(rawValue:)) { self.tab = tab }
        history = ["#3A7BD5", "#F74A3B", "#21DBCC", "#FFD129", "#1E2230", "#F4F5F7", "#8E5CF6", "#34EB73",
                   "#E8A33D", "#C2185B"].compactMap { RGBColor(parsing: $0) }
        // `--demo-sample "#1A2C6F"`: a shade tried, as when there is something to restore.
        let arguments = DeveloperAids.arguments
        if let index = arguments.firstIndex(of: "--demo-sample"), index + 1 < arguments.count,
           let tried = RGBColor(parsing: arguments[index + 1]) { self.color = tried }
        if let index = arguments.firstIndex(of: "--demo-background"), index + 1 < arguments.count,
           let back = RGBColor(parsing: arguments[index + 1]) { background = back }
        if let index = arguments.firstIndex(of: "--demo-image"), index + 1 < arguments.count,
           let image = NSImage(contentsOfFile: arguments[index + 1]) { take(image) }
        let window = self.window ?? makeWindow()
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
        case #selector(showTab(_:)):
            item.state = Tab.allCases.firstIndex(of: tab) == item.tag ? .on : .off
            return window?.isKeyWindow == true
        case #selector(selectAll(_:)):
            return window?.isKeyWindow == true && tab == .palette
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
        // No target: the Color Picker takes it when in front, else the app delegate (Kanif's settings).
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
        for (index, tab) in ColorWindow.Tab.allCases.enumerated() {
            let item = view.addItem(withTitle: tab.title, action: #selector(ColorWindow.showTab(_:)), keyEquivalent: "\(index + 1)")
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

// MARK: - Toolbar

/// Only the gear, on the right of the title (the same place as in every Kanif tool). It stays
/// pressed while the settings show (a selectable item, as macOS draws them), and the title says so.
@MainActor
private final class GearToolbar: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "KanifColorPicker")
    private let model: ColorWindow
    private static let gear = NSToolbarItem.Identifier("gear")
    private var showing: AnyCancellable?
    private weak var gearItem: NSToolbarItem?

    /// Gray at rest; on, filled and blue, as in the panel, in light and dark alike.
    private static func gearImage(on: Bool) -> NSImage? {
        let config = NSImage.SymbolConfiguration(paletteColors: [on ? KanifUI.blue : KanifUI.secondaryInk])
        return NSImage(systemSymbolName: on ? "gearshape.fill" : "gearshape", accessibilityDescription: "Settings")?
            .withSymbolConfiguration(config)
    }

    init(model: ColorWindow) {
        self.model = model
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        showing = model.$showingSettings.sink { [weak self] on in
            guard let self else { return }
            self.toolbar.selectedItemIdentifier = on ? Self.gear : nil
            self.gearItem?.image = Self.gearImage(on: on)
            model.window?.title = on ? "Color Picker Settings" : "Color Picker"
        }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.gear] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.gear] }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.gear] }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard id == Self.gear else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.image = Self.gearImage(on: model.showingSettings)
        gearItem = item
        item.label = "Settings"
        item.toolTip = "Settings (⌘,)"
        item.isBordered = true
        item.target = model
        item.action = #selector(ColorWindow.toggleSettings(_:))
        return item
    }
}

