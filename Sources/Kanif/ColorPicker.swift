import AppKit
import Combine
import SwiftUI

// The Color Picker window: the color picked with Kanif's loupe, in every notation, with its tints and
// shades, harmonies, contrast and the colors picked before. It belongs to Kanif (no other app, no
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

    enum Tab: String, CaseIterable, Identifiable {
        case codes, harmonies, tones, contrast, history
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    /// What the color is read against, in the Contrast tab.
    enum Backdrop: String, CaseIterable, Identifiable {
        case white, black, custom
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    static let historyLimits = [12, 24, 48]

    @Published private(set) var color = RGBColor(r: 0.23, g: 0.48, b: 0.84)
    @Published private(set) var tab: Tab {
        didSet { if !isDemo { UserDefaults.standard.set(tab.rawValue, forKey: Keys.tab) } }
    }
    /// The gear: settings take the body's place; a tab brings it back.
    @Published var showingSettings = false
    /// Whether the next change of page (a tab, the settings) is animated: yes from a tab, the
    /// gear, ⌘1…⌘5 or ⌘,; no when the window resets as it opens or closes.
    var swapAnimated = false
    @Published private(set) var history: [RGBColor]
    /// What was just copied (a code line or a swatch), for its short « Copied » state.
    @Published private(set) var lastCopied: String?
    @Published var backdrop: Backdrop = .white
    @Published private(set) var customBackdrop = RGBColor(r: 0.95, g: 0.95, b: 0.96)

    // Settings
    /// The format copied each time a color is picked.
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

    /// True from the moment the window opens until it is closed (minimized or hidden included):
    /// Kanif is in the Dock meanwhile.
    private(set) var isInDock = false
    private var window: NSWindow?
    /// Keeps the toolbar's delegate alive.
    private var toolbarOwner: AnyObject?
    private var picking = false
    private var isDemo = false
    /// The app to give the focus back to when the window closes: the last other app in front.
    private var returnApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?
    private var copiedReset: DispatchWorkItem?

    private enum Keys {
        static let tab = "colorPicker.tab"
        static let notation = "colorPicker.notation"
        static let hexStyle = "colorPicker.hexStyle"
        static let history = "colorPicker.history"
        static let historyLimit = "colorPicker.historyLimit"
        static let openAfterPick = "colorPicker.openAfterPick"
        static let place = "colorPicker.topLeft"
    }

    override init() {
        let defaults = UserDefaults.standard
        tab = defaults.string(forKey: Keys.tab).flatMap(Tab.init(rawValue:)) ?? .codes
        preferred = defaults.string(forKey: Keys.notation).flatMap(ColorNotation.init(rawValue:)) ?? .hex
        hexStyle = defaults.string(forKey: Keys.hexStyle).flatMap(HexStyle.init(rawValue:)) ?? .upper
        let limit = defaults.integer(forKey: Keys.historyLimit)
        historyLimit = Self.historyLimits.contains(limit) ? limit : 24
        openAfterPick = defaults.object(forKey: Keys.openAfterPick) as? Bool ?? true
        history = (defaults.stringArray(forKey: Keys.history) ?? []).compactMap { RGBColor(parsing: $0) }
        super.init()
    }

    /// A color written the way the settings say (HEX style).
    func text(_ notation: ColorNotation, _ color: RGBColor) -> String {
        notation.string(for: color, hexStyle: hexStyle)
    }

    func hex(_ color: RGBColor) -> String { hexStyle.format(color) }

    func select(_ tab: Tab) {
        swapAnimated = true
        showingSettings = false
        self.tab = tab
    }

    var backdropColor: RGBColor {
        switch backdrop {
        case .white: .white
        case .black: .black
        case .custom: customBackdrop
        }
    }

    func setCustomBackdrop(_ color: RGBColor) {
        customBackdrop = color
        backdrop = .custom
    }

    // MARK: Picking

    /// Kanif's loupe, then the color is copied in the preferred format and shown in this window
    /// (or only confirmed, if the window is set not to open). Cancelling brings back the window if
    /// it was shown, or else the app that was in front.
    func pick(returningTo app: NSRunningApplication?) async {
        guard let picked = await loupe(returningTo: app) else { return }
        let wasShown = isInDock
        color = picked
        remember(picked)
        let copied = text(preferred, picked)
        copyToClipboard(copied)
        if wasShown || openAfterPick {
            if !isInDock, let app, app != NSRunningApplication.current { returnApp = app }
            swapAnimated = false
            showingSettings = false
            show()
            flashCopied("code.\(preferred.rawValue)")
        } else {
            ToastHUD.shared.show("Copied \(copied)", swatch: picked.nsColor)
            if let app, app != NSRunningApplication.current { app.activate() }
        }
    }

    /// The Contrast tab's custom background, picked on screen like a color.
    func pickBackdrop() async {
        guard let picked = await loupe(returningTo: nil) else { return }
        setCustomBackdrop(picked)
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

    /// Makes a color the current one, and copies it like a pick.
    func use(_ color: RGBColor) {
        self.color = color
        remember(color)
        copyToClipboard(text(preferred, color))
        flashCopied("history.\(color.hex)")
    }

    func removeFromHistory(_ color: RGBColor) {
        history.removeAll { $0 == color }
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    private func remember(_ color: RGBColor) {
        guard !isDemo else { return }
        history = Array(([color] + history.filter { $0 != color }).prefix(historyLimit))
        saveHistory()
    }

    private func saveHistory() {
        UserDefaults.standard.set(history.map(\.hex), forKey: Keys.history)
    }

    private func copyToClipboard(_ text: String) {
        guard !isDemo else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func flashCopied(_ id: String) {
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
            ToastHUD.shared.show("No HEX or RGB color in the clipboard")
            return
        }
        color = pasted
        remember(pasted)
    }

    @objc func closeColorPicker(_ sender: Any?) { window?.close() }

    /// View › Codes… History (⌘1…⌘5): the item's tag is the tab's index.
    @objc func showTab(_ sender: NSMenuItem) {
        guard Tab.allCases.indices.contains(sender.tag) else { return }
        select(Tab.allCases[sender.tag])
    }

    /// The gear.
    @objc func toggleSettings(_ sender: Any?) { swapAnimated = true; showingSettings.toggle() }

    /// Kanif › Settings… (⌘,) while this window is in front: its own settings (else Kanif's,
    /// through the app delegate).
    @objc func openSettings(_ sender: Any?) { swapAnimated = true; showingSettings.toggle() }

    @objc func pickFromMenu(_ sender: Any?) {
        Task { await pick(returningTo: nil) }
    }

    // MARK: Showing and closing

    func show() {
        let window = self.window ?? makeWindow()
        if !isInDock {
            isInDock = true
            NSApp.setActivationPolicy(.regular)
            trackOtherApps(true)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// A click on Kanif's Dock icon.
    func reopen() {
        if isInDock { show() }
    }

    func windowWillClose(_ notification: Notification) {
        isInDock = false
        swapAnimated = false
        showingSettings = false
        trackOtherApps(false)
        NSApp.setActivationPolicy(.accessory)
        if let app = returnApp, !app.isTerminated { app.activate() }
        returnApp = nil
    }

    /// Only the place is kept: the size always follows the content.
    func windowDidMove(_ notification: Notification) {
        guard let window, !isDemo else { return }
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: window.frame.minX, y: window.frame.maxY)), forKey: Keys.place)
    }

    private func makeWindow() -> NSWindow {
        // The window is as tall as its content, always (see WindowFit).
        let host = NSHostingView(rootView: ColorPickerView(model: self).fitsWindow(ownWindow: true))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: KanifUI.width, height: 400),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "Color Picker"
        let toolbar = GearToolbar(model: self)
        window.toolbar = toolbar.toolbar
        toolbarOwner = toolbar
        KanifUI.style(window)
        window.contentView = host
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.layoutIfNeeded()
        if let saved = UserDefaults.standard.string(forKey: Keys.place).map(NSPointFromString),
           NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(saved) }) {
            window.setFrameTopLeftPoint(saved)
        } else {
            window.center()
        }
        window.delegate = self
        self.window = window
        return window
    }

    private func trackOtherApps(_ on: Bool) {
        if let observer = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            activationObserver = nil
        }
        guard on else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != NSRunningApplication.current else { return }
            MainActor.assumeIsolated { self?.returnApp = app }
        }
    }

    /// Developer aid: `Kanif --demo-color "#3A7BD5" [codes|harmonies|tones|contrast|history|settings]
    /// [dark]` opens the window with sample history, without copying or saving anything, and
    /// prints the window number (for `screencapture -l`).
    func demo(_ color: RGBColor, view: String?, dark: Bool) {
        isDemo = true
        if let snapshot = WindowSnapshot.request {
            WindowSnapshot.take({ [weak self] in self?.window }, to: snapshot.path, dark: snapshot.dark)
        }
        self.color = color
        if view == "settings" {
            showingSettings = true
        } else if let tab = view.flatMap(Tab.init(rawValue:)) {
            self.tab = tab
        }
        history = ["#3A7BD5", "#F74A3B", "#21DBCC", "#FFD129", "#1E2230", "#F4F5F7", "#8E5CF6", "#34EB73",
                   "#E8A33D", "#C2185B"].compactMap { RGBColor(parsing: $0) }
        if dark { (self.window ?? makeWindow()).appearance = NSAppearance(named: .darkAqua) }
        if WindowSnapshot.request != nil {
            // Off screen, without taking the focus.
            let window = self.window ?? makeWindow()
            window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
            window.orderFrontRegardless()
            return
        }
        show()
        if let window { print("color-window \(window.windowNumber)") }
        fflush(stdout)
    }
}

extension ColorWindow: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(showTab(_:)):
            item.state = !showingSettings && Tab.allCases.firstIndex(of: tab) == item.tag ? .on : .off
            return window?.isKeyWindow == true
        case #selector(openSettings(_:)):
            return true
        case #selector(copyMenuAction(_:)), #selector(pasteMenuAction(_:)):
            return window?.isKeyWindow == true
        case #selector(pickFromMenu(_:)):
            return window?.isKeyWindow == true
        case #selector(closeColorPicker(_:)):
            return isInDock
        default:
            return true
        }
    }
}

/// Kanif's menus, seen only while the Color Picker is open (Kanif is otherwise menu bar only).
/// ⌘Q closes the Color Picker: Kanif itself stays in the menu bar (quit it from the panel).
enum MainMenu {
    @MainActor static func make() -> NSMenu {
        let colors = ColorWindow.shared
        let main = NSMenu()

        let app = NSMenu(title: "Kanif")
        app.addItem(withTitle: "About Kanif", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        // No target: the app delegate takes it.
        app.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.checkForUpdates(_:)), keyEquivalent: "")
        app.addItem(.separator())
        // No target: the Color Picker takes it when in front, else the app delegate (the panel, on its settings).
        app.addItem(withTitle: "Settings…", action: #selector(ColorWindow.openSettings(_:)), keyEquivalent: ",")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide Kanif", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Quit Color Picker", action: #selector(ColorWindow.closeColorPicker(_:)), keyEquivalent: "q")
            .target = colors

        // Standard items: the window hands Copy and Paste to ColorWindow, its delegate (the color).
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        let pick = edit.addItem(withTitle: "Pick from Screen", action: #selector(ColorWindow.pickFromMenu(_:)), keyEquivalent: "\r")
        pick.keyEquivalentModifierMask = []
        pick.target = colors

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

/// Only the gear, on the right of the title (the same place as in every Kanif tool).
@MainActor
private final class GearToolbar: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "KanifColorPicker")
    private let model: ColorWindow
    private static let gear = NSToolbarItem.Identifier("gear")

    init(model: ColorWindow) {
        self.model = model
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.gear] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.gear] }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard id == Self.gear else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        let config = NSImage.SymbolConfiguration(paletteColors: [KanifUI.anthracite])
        item.image = NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: "Settings")?
            .withSymbolConfiguration(config)
        item.label = "Settings"
        item.toolTip = "Settings (⌘,)"
        item.isBordered = true
        item.target = model
        item.action = #selector(ColorWindow.toggleSettings(_:))
        return item
    }
}

// MARK: - Views

/// Head: the tabs. Body: the current tab, or the settings.
struct ColorPickerView: View {
    @ObservedObject var model: ColorWindow
    /// The head's band: the tabs, gone while the settings show (see BandStage).
    @State private var band: BandStage

    init(model: ColorWindow) {
        self.model = model
        _band = State(initialValue: BandStage(empty: model.showingSettings))
    }

    var body: some View {
        VStack(spacing: 0) {
            HeadStrip(stage: band) { ColorTabs(model: model) }
            // One page per tab, plus the settings: going from one to another fades the page out,
            // takes the window to the next page's height, and fades it in.
            PageSwap(showing: model.showingSettings ? ColorPage.settings : .tab(model.tab),
                     pages: [.settings] + ColorWindow.Tab.allCases.map { .tab($0) },
                     animated: model.swapAnimated, band: $band, bandEmpty: { $0 == .settings }) { page in
                switch page {
                case .settings: ColorSettingsView(model: model)
                case .tab(.codes): CodesView(model: model)
                case .tab(.harmonies): HarmoniesView(model: model)
                case .tab(.tones): TonesView(model: model)
                case .tab(.contrast): ContrastView(model: model)
                case .tab(.history): HistoryView(model: model)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(KanifUI.bodyColor)
        }
        .frame(width: KanifUI.width)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What the body shows: a tab, or the settings.
private enum ColorPage: Hashable {
    case settings
    case tab(ColorWindow.Tab)
}

/// The tabs (the settings take their place, see HeadStrip).
private struct ColorTabs: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        TabStrip(tabs: ColorWindow.Tab.allCases, selection: model.tab,
                 title: \.title) { model.select($0) }
    }
}

// MARK: Codes

private struct CodesView: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(spacing: 4) {
            ColorBanner(model: model)
                .padding(.horizontal, KanifUI.margin)
                .padding(.top, 14)
            GlideList(items: ColorNotation.allCases) { notation in
                CodeRow(notation: notation, model: model)
            }
        }
        .padding(.bottom, 10)
    }
}

/// The color itself; hovering shows that a click (or ↩) picks a new one.
private struct ColorBanner: View {
    @ObservedObject var model: ColorWindow
    @State private var hovering = false

    var body: some View {
        Button { model.pickFromMenu(nil) } label: {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(model.color.color)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                .overlay {
                    Label("Pick a new color · ↩", systemImage: "eyedropper")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.color.prefersDarkText ? Color.black.opacity(0.75) : Color.white)
                        .opacity(hovering ? 0.95 : 0)
                        .offset(y: hovering ? 0 : 2)
                }
                .frame(height: 64)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Pick a new color (↩)")
        .onHover { hovering = $0 }
        .animation(KanifUI.moderate, value: hovering)
        .animation(KanifUI.slow, value: model.color)
    }
}

/// Label and value; the whole line copies, « Copied » takes the value's place for 2 s.
private struct CodeRow: View {
    let notation: ColorNotation
    @ObservedObject var model: ColorWindow
    @State private var hovering = false

    var body: some View {
        let copied = model.lastCopied == "code.\(notation.rawValue)"
        Button { model.copy(notation) } label: {
            HStack(spacing: 0) {
                Text(notation.title)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 58, alignment: .leading)
                ZStack(alignment: .leading) {
                    Text(model.text(notation, model.color))
                        .monospacedDigit()
                        .lineLimit(1)
                        .opacity(copied ? 0 : 1)
                        .offset(y: copied ? -4 : 0)
                    Label("Copied", systemImage: "checkmark")
                        .fontWeight(.semibold)
                        .opacity(copied ? 1 : 0)
                        .offset(y: copied ? 0 : 4)
                }
                .font(.system(size: 13))
                Spacer(minLength: 8)
                Text("Copy")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .opacity(hovering && !copied ? 1 : 0)
            }
            .frame(height: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(KanifUI.fast, value: copied)
        .animation(KanifUI.fast, value: hovering)
    }
}

// MARK: Harmonies

private struct Harmony: Identifiable {
    let id: String
    let detail: String
    let colors: [RGBColor]
}

private struct HarmoniesView: View {
    @ObservedObject var model: ColorWindow

    private var harmonies: [Harmony] {
        let c = model.color
        return [
            Harmony(id: "Complementary", detail: "Opposite on the wheel", colors: [c, c.rotated(by: 180)]),
            Harmony(id: "Analogous", detail: "Neighbors, 30° apart", colors: [c.rotated(by: -30), c, c.rotated(by: 30)]),
            Harmony(id: "Triadic", detail: "Three, evenly spaced", colors: [c, c.rotated(by: 120), c.rotated(by: 240)]),
            Harmony(id: "Split Complementary", detail: "Both sides of the opposite", colors: [c, c.rotated(by: 150), c.rotated(by: 210)]),
            Harmony(id: "Square", detail: "Four, evenly spaced", colors: [c, c.rotated(by: 90), c.rotated(by: 180), c.rotated(by: 270)]),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GlideList(items: harmonies) { harmony in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(harmony.id).font(.system(size: 13, weight: .medium))
                        Text(harmony.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    SwatchBar(colors: harmony.colors, ids: harmony.colors.indices.map { "\(harmony.id).\($0)" },
                              model: model)
                }
                .frame(height: 48)
                .contextMenu {
                    Button("Copy the \(harmony.colors.count) Colors") { model.copyList(harmony.colors, id: harmony.id) }
                }
            }
            if model.color.hsb.s < 0.03 {
                Text("A gray has no hue, so its harmonies are the same gray.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, KanifUI.margin)
            }
        }
        .padding(.vertical, 10)
    }
}

// MARK: Tones

private struct TonesView: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ramp("Tints", caption: "mix with white", toward: .white)
            ramp("Shades", caption: "mix with black", toward: .black)
            ramp("Tones", caption: "mix with gray", toward: .gray)
        }
        .padding(.horizontal, KanifUI.margin)
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    private func ramp(_ title: String, caption: String, toward target: RGBColor) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text("(\(caption))").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            VStack(spacing: 4) {
                // One bar across the width, the ten steps side by side.
                SwatchBar(colors: (0..<10).map { model.color.mixed(with: target, Double($0) / 10) },
                          ids: (0..<10).map { "\(title).\($0)" }, blockWidth: nil, model: model)
                HStack(spacing: 0) {
                    ForEach(0..<10, id: \.self) { step in
                        Text("\(step * 10) %")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .fixedSize()
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
}

/// Colors side by side in one bar, only its four outer corners rounded; each block copies its
/// color like a swatch. Blocks are 30 pt wide, or share the width given (blockWidth nil).
private struct SwatchBar: View {
    let colors: [RGBColor]
    /// One per block, for its « Copied » state.
    let ids: [String]
    var blockWidth: CGFloat? = Swatch.size
    @ObservedObject var model: ColorWindow

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 0) {
            ForEach(colors.indices, id: \.self) { i in
                Swatch(color: colors[i], id: ids[i], model: model)
                    .frame(width: blockWidth)
                    .frame(maxWidth: blockWidth == nil ? .infinity : nil)
            }
        }
        .frame(height: Swatch.size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
    }
}

/// One block of a SwatchBar: a click copies its color (in the preferred format), a right-click
/// in another one. The bar draws the corners and the border.
private struct Swatch: View {
    static let size: CGFloat = 30
    let color: RGBColor
    let id: String
    @ObservedObject var model: ColorWindow

    var body: some View {
        Button { model.copy(color, id: id) } label: {
            Rectangle()
                .fill(color.color)
                .overlay {
                    if model.lastCopied == id {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(color.prefersDarkText ? Color.black.opacity(0.7) : Color.white)
                            .transition(.opacity.combined(with: .scale(scale: 0.6)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(KanifUI.fast, value: model.lastCopied)
        .help("Copy \(model.text(model.preferred, color))")
        .contextMenu {
            CopyMenu(color: color, id: id, model: model)
            Button("Make It the Current Color") { model.use(color) }
        }
    }
}

/// "Copy as …" for every format, then a divider.
private struct CopyMenu: View {
    let color: RGBColor
    let id: String
    @ObservedObject var model: ColorWindow

    var body: some View {
        ForEach(ColorNotation.allCases) { notation in
            Button("Copy as \(notation.title)") { model.copy(color, as: notation, id: id) }
        }
        Divider()
    }
}

// MARK: Contrast

private struct ContrastView: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        let background = model.backdropColor
        let ratio = model.color.contrast(with: background)
        VStack(alignment: .leading, spacing: 14) {
            preview(background)
            Picker("Background", selection: $model.backdrop) {
                ForEach(ColorWindow.Backdrop.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if model.backdrop == .custom {
                BackdropMenu(model: model)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(format: "%.2f:1", ratio))
                    .font(.system(size: 28, weight: .semibold).monospacedDigit())
                    .contentTransition(.numericText(value: ratio))
                    .animation(KanifUI.moderate, value: ratio)
                Text("against \(model.backdrop == .custom ? model.hex(background) : model.backdrop.rawValue)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                grade("Normal text", detail: nil, aa: ratio >= 4.5, aaa: ratio >= 7)
                KanifUI.lineColor.frame(height: 1)
                grade("Large text", detail: "24 px, or 19 px bold", aa: ratio >= 3, aaa: ratio >= 4.5)
            }
        }
        .padding(.horizontal, KanifUI.margin)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private func preview(_ background: RGBColor) -> some View {
        HStack(spacing: 12) {
            Text("The quick brown fox jumps over the lazy dog.")
                .font(.system(size: 13))
                .lineLimit(2)
            Spacer(minLength: 0)
            Text("Aa").font(.system(size: 30, weight: .bold))
        }
        .foregroundStyle(model.color.color)
        .padding(.horizontal, 16)
        .frame(height: 76)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(background.color))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        .animation(KanifUI.slow, value: background)
    }

    private func grade(_ title: String, detail: String?, aa: Bool, aaa: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: aa ? "checkmark" : "xmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(aa ? Color(nsColor: .systemGreen) : Color.secondary)
                .frame(width: 14)
            Text(title).font(.system(size: 13))
            if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(.tertiary) }
            Spacer(minLength: 8)
            GradeChip(label: "AA", passes: aa)
            GradeChip(label: "AAA", passes: aaa)
        }
        .frame(height: 36)
    }
}

private struct GradeChip: View {
    let label: String
    let passes: Bool

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(passes ? Color(nsColor: .systemGreen) : Color.secondary.opacity(0.6))
            .frame(width: 40, height: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(passes ? Color(nsColor: .systemGreen).opacity(0.13) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(passes ? .clear : KanifUI.lineColor, lineWidth: 1))
    }
}

/// The custom background: picked on screen, or one of the colors picked before.
private struct BackdropMenu: View {
    @ObservedObject var model: ColorWindow
    @State private var hovering = false

    var body: some View {
        Menu {
            Button("Pick from Screen…") { Task { await model.pickBackdrop() } }
            if !model.history.isEmpty {
                Divider()
                ForEach(model.history, id: \.self) { color in
                    Button { model.setCustomBackdrop(color) } label: {
                        Label { Text(model.hex(color)) } icon: { Image(nsImage: Self.dot(color)) }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text("Background").font(.system(size: 12)).foregroundStyle(.secondary)
                Circle().fill(model.customBackdrop.color)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                    .frame(width: 12, height: 12)
                Text(model.hex(model.customBackdrop)).font(.system(size: 13).monospacedDigit())
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovering ? KanifUI.hover : .clear))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.leading, -9)
        .onHover { hovering = $0 }
        .animation(KanifUI.fast, value: hovering)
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

// MARK: History

private struct HistoryView: View {
    @ObservedObject var model: ColorWindow
    private let columns = Array(repeating: GridItem(.fixed(52), spacing: 7), count: 6)

    var body: some View {
        if model.history.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "clock")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Color.secondary.opacity(0.7))
                    .padding(.bottom, 6)
                Text("No colors yet").font(.system(size: 14, weight: .semibold))
                Text("The colors you pick show up here, kept between launches.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 240)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            VStack(spacing: 0) {
                CappedScroll(maxHeight: 318) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                        ForEach(model.history, id: \.self) { color in
                            HistoryChip(color: color, model: model)
                        }
                    }
                    .padding(.horizontal, KanifUI.margin)
                    .padding(.vertical, 12)
                }
                StatusLine(text: "\(counted(model.history.count, "color")) · kept between launches",
                           actionTitle: "Clear history") { model.clearHistory() }
            }
        }
    }
}

/// A picked color: a click makes it the current one (and copies it). The current one is ringed.
private struct HistoryChip: View {
    let color: RGBColor
    @ObservedObject var model: ColorWindow
    @State private var hovering = false

    var body: some View {
        let current = color == model.color
        let copied = model.lastCopied == "history.\(color.hex)"
        Button { model.use(color) } label: {
            VStack(spacing: 4) {
                Circle()
                    .fill(color.color)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
                    .overlay {
                        if copied {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(color.prefersDarkText ? Color.black.opacity(0.7) : Color.white)
                        }
                    }
                    .frame(width: 32, height: 32)
                    .padding(3)
                    .overlay(Circle().strokeBorder(KanifUI.anthraciteColor, lineWidth: 1.5).opacity(current ? 1 : 0))
                Text(model.hex(color))
                    .font(.system(size: 10.5).monospacedDigit())
                    .foregroundStyle(current ? .primary : .secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(width: 52)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? KanifUI.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Use \(model.hex(color))")
        .onHover { hovering = $0 }
        .animation(KanifUI.fast, value: hovering)
        .animation(KanifUI.fast, value: copied)
        .contextMenu {
            CopyMenu(color: color, id: "history.\(color.hex)", model: model)
            Button("Remove from History") { model.removeFromHistory(color) }
        }
    }
}

// MARK: Settings

private struct ColorSettingsView: View {
    @ObservedObject var model: ColorWindow

    var body: some View {
        VStack(spacing: 0) {
            SettingRow("Copied on pick", detail: "The format put in the clipboard each time you pick a color.") {
                Picker("Copied on pick", selection: $model.preferred) {
                    ForEach(ColorNotation.allCases) { Text($0.title).tag($0) }
                }
            }
            RowDivider()
            SettingRow("HEX style") {
                Picker("HEX style", selection: $model.hexStyle) {
                    ForEach(HexStyle.allCases) { Text($0.title).tag($0) }
                }
            }
            RowDivider()
            SettingRow("History", detail: "Colors kept between launches.") {
                Picker("History", selection: $model.historyLimit) {
                    ForEach(ColorWindow.historyLimits, id: \.self) { Text("\($0) colors").tag($0) }
                }
            }
            RowDivider()
            SettingRow("Open after each pick", detail: "Off: the color is only copied, with a short confirmation.") {
                Toggle("Open after each pick", isOn: $model.openAfterPick).toggleStyle(.switch).controlSize(.small)
            }
        }
        .padding(.vertical, 6)
    }
}
