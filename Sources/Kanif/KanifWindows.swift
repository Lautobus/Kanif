import AppKit
import Combine
import SwiftUI

/// Kanif's own windows (the Studio, QR Code, Convert Media, Download Media). Kanif lives in the
/// menu bar; while one of them is open it is a regular app, in the Dock and in ⌘Tab with its
/// menus, so the window stays at hand once the panel has closed. When the last one closes, Kanif
/// goes back to the menu bar and the app used before comes back in front.
@MainActor
final class KanifWindows {
    static let shared = KanifWindows()

    /// Open from the moment they show until they are closed (minimized or hidden included), the
    /// last one shown at the end.
    private var open: [NSWindow] = []
    /// The app to give the focus back to: the last other app in front.
    private var returnApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?

    var isAnyOpen: Bool { !open.isEmpty }
    func isOpen(_ window: NSWindow?) -> Bool { window.map { open.contains($0) } ?? false }

    /// Brings a window to the front. `app`: where to go back once every window is closed.
    func show(_ window: NSWindow, returningTo app: NSRunningApplication? = nil) {
        if open.isEmpty {
            if let app, app != NSRunningApplication.current { returnApp = app }
            NSApp.setActivationPolicy(.regular)
            trackOtherApps(true)
        }
        open.removeAll { $0 === window }
        open.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// For each window's delegate, as it closes.
    func closed(_ window: NSWindow) {
        guard open.contains(window) else { return }
        open.removeAll { $0 === window }
        guard open.isEmpty else { return }
        trackOtherApps(false)
        NSApp.setActivationPolicy(.accessory)
        if let app = returnApp, !app.isTerminated { app.activate() }
        returnApp = nil
    }

    /// ⌘Q: every window closes, each asking first if it has to (a download running).
    func closeAll() {
        for window in open.reversed() {
            if let delegate = window.delegate, delegate.windowShouldClose?(window) == false { continue }
            window.close()
        }
    }

    /// A click on Kanif's Dock icon.
    func reopen() {
        guard let last = open.last else { return }
        show(last)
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

    /// A window in Kanif's style around a SwiftUI view, as tall as it (see WindowFit). `firstMouse`:
    /// a click acts even while the window isn't in front (the Studio's colors, as a tool palette's).
    static func make<Content: View, Window: NSWindow>(_ title: String, width: CGFloat, content: Content,
                                                      as type: Window.Type = NSWindow.self, firstMouse: Bool = false) -> Window {
        let root = content.fitsWindow(ownWindow: true)
        let host = firstMouse ? FirstMouseHost(rootView: root) : NSHostingView(rootView: root)
        let window = Window(contentRect: NSRect(x: 0, y: 0, width: width, height: 400),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = title
        window.toolbar = NSToolbar() // even empty: the title sits on the left, after the buttons
        KanifUI.style(window)
        window.contentView = host
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        return window
    }

    /// Where the window was last time (its top left corner), or the middle of the screen. Only the
    /// place is kept: the size always follows the content.
    static func place(_ window: NSWindow, _ key: String) {
        window.layoutIfNeeded()
        if let saved = UserDefaults.standard.string(forKey: key).map(NSPointFromString),
           NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -2, dy: -2).contains(saved) }) {
            window.setFrameTopLeftPoint(saved)
        } else {
            window.center()
        }
    }

    static func remember(_ window: NSWindow, _ key: String) {
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: window.frame.minX, y: window.frame.maxY)), forKey: key)
    }
}

// MARK: - One of Kanif's windows

/// What every window of Kanif's own does the same way, whatever tool it is for (the Studio,
/// QR Code, the Media tools): built the first time, then kept; at its last place; the gear
/// and its settings when it has some (`settingsTitle`); Kanif back to the menu bar as the last one
/// closes; « Copied » for two seconds on what was just copied. Each tool only gives its content.
@MainActor
class KanifWindowOwner: NSObject, ObservableObject, NSWindowDelegate {
    let windowTitle: String
    let windowWidth: CGFloat
    /// Where its place is kept (its top left corner).
    let placeKey: String
    /// Its title while its settings show; nil: it has none, and no gear.
    let settingsTitle: String?
    private(set) var window: NSWindow?
    /// Keeps the gear's delegate alive.
    private var gear: GearToolbar?
    /// Its settings show in the place of its content (the gear, ⌘, or Esc to go back).
    @Published var showingSettings = false
    /// What was copied last (`flashCopied`): its button says « Copied » meanwhile.
    @Published private(set) var lastCopied: String?
    private var copiedReset: DispatchWorkItem?

    init(title: String, width: CGFloat, placeKey: String, settingsTitle: String? = nil) {
        windowTitle = title
        windowWidth = width
        self.placeKey = placeKey
        self.settingsTitle = settingsTitle
        super.init()
    }

    /// Its content (overridden by each tool).
    func windowContent() -> AnyView { AnyView(EmptyView()) }

    /// The window around its content (overridden by the Studio, whose window takes keys).
    func makeWindow(_ content: AnyView) -> NSWindow {
        KanifWindows.make(windowTitle, width: windowWidth, content: content)
    }

    /// Whether moving it keeps its place: not while it is drawn for a picture (a developer aid).
    var keepsPlace: Bool { WindowSnapshot.request == nil }

    /// Built the first time, then kept.
    func prepareWindow() -> NSWindow {
        if let window { return window }
        let made = makeWindow(windowContent())
        if let settingsTitle {
            let gear = GearToolbar(id: "Kanif.\(placeKey)", showing: $showingSettings.eraseToAnyPublisher(),
                                   window: { [weak self] in self?.window }, titles: (windowTitle, settingsTitle),
                                   target: self, action: #selector(toggleSettings(_:)))
            made.toolbar = gear.toolbar
            self.gear = gear
            made.title = showingSettings ? settingsTitle : windowTitle
        }
        KanifWindows.place(made, placeKey)
        made.delegate = self
        window = made
        return made
    }

    /// The gear.
    @objc func toggleSettings(_ sender: Any?) { showingSettings.toggle() }

    /// Kanif › Settings… (⌘,) while it is in front: its own settings. A window without any lets
    /// the menu go to Kanif's.
    @objc func openSettings(_ sender: Any?) { showingSettings.toggle() }

    override func responds(to selector: Selector!) -> Bool {
        if selector == #selector(openSettings(_:)) { return settingsTitle != nil }
        return super.responds(to: selector)
    }

    /// Whether it may close now (a Media tool asks first while work runs).
    func windowShouldClose(_ sender: NSWindow) -> Bool { true }

    func windowWillClose(_ notification: Notification) {
        showingSettings = false
        if let window { KanifWindows.shared.closed(window) }
    }

    func windowDidMove(_ notification: Notification) {
        if let window, keepsPlace { KanifWindows.remember(window, placeKey) }
    }

    /// Says « Copied » on what `id` names for two seconds.
    func flashCopied(_ id: String) {
        lastCopied = id
        copiedReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if self?.lastCopied == id { self?.lastCopied = nil } }
        }
        copiedReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: reset)
    }
}

// MARK: - The gear

/// The gear of Kanif's windows that have settings (the Studio, Convert Media, Download
/// Media): alone on the right of the title. It stays pressed while the settings show (a selectable
/// item, as macOS draws them), and the title says so.
@MainActor
final class GearToolbar: NSObject, NSToolbarDelegate {
    let toolbar: NSToolbar
    private static let gear = NSToolbarItem.Identifier("gear")
    private let target: AnyObject
    private let action: Selector
    private var on = false
    private var showing: AnyCancellable?
    private weak var gearItem: NSToolbarItem?

    /// Gray at rest; on, filled and blue, as in the panel, in light and dark alike.
    private static func gearImage(on: Bool) -> NSImage? {
        let config = NSImage.SymbolConfiguration(paletteColors: [on ? KanifUI.blue : KanifUI.secondaryInk])
        return NSImage(systemSymbolName: on ? "gearshape.fill" : "gearshape", accessibilityDescription: "Settings")?
            .withSymbolConfiguration(config)
    }

    /// `showing`: whether the settings show; `titles`: the window's, without and with them.
    init(id: String, showing: AnyPublisher<Bool, Never>, window: @escaping () -> NSWindow?, titles: (String, String),
         target: AnyObject, action: Selector) {
        toolbar = NSToolbar(identifier: id)
        self.target = target
        self.action = action
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        self.showing = showing.sink { [weak self] on in
            guard let self else { return }
            self.on = on
            self.toolbar.selectedItemIdentifier = on ? Self.gear : nil
            self.gearItem?.image = Self.gearImage(on: on)
            window()?.title = on ? titles.1 : titles.0
        }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.gear] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Self.gear] }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [Self.gear] }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard id == Self.gear else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.image = Self.gearImage(on: on)
        gearItem = item
        item.label = "Settings"
        item.toolTip = "Settings (⌘,)"
        item.isBordered = true
        item.target = target
        item.action = action
        return item
    }
}

// MARK: - Light or dark

/// Kanif's appearance: macOS's, or always light, or always dark. Chosen in Kanif's settings.
enum KanifTheme: String, CaseIterable {
    case system, light, dark

    var title: String { rawValue.capitalized }

    private static let key = "theme"
    private static let changed = Notification.Name("com.lautobus.kanif.themeChanged")
    private static let kanif = "com.lautobus.kanif" as CFString

    static var current: KanifTheme {
        CFPreferencesAppSynchronize(kanif)
        return (CFPreferencesCopyAppValue(key as CFString, kanif) as? String).flatMap(KanifTheme.init(rawValue:)) ?? .system
    }

    @MainActor static func set(_ theme: KanifTheme) {
        CFPreferencesSetAppValue(key as CFString, theme.rawValue as CFString, kanif)
        CFPreferencesAppSynchronize(kanif)
        apply()
        DistributedNotificationCenter.default().postNotificationName(changed, object: nil, deliverImmediately: true)
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    @MainActor static func apply() { NSApp.appearance = current.appearance }

    /// At launch, in Kanif and in each tool app.
    @MainActor static func follow() {
        apply()
        DistributedNotificationCenter.default().addObserver(forName: changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { apply() }
        }
    }
}

/// A window's content that takes the first click even while another app is in front.
private final class FirstMouseHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
