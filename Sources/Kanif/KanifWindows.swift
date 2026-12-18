import AppKit
import Combine
import SwiftUI

/// Kanif's own windows (Color Picker, the two of QR codes, Convert Media, Download Media). Kanif lives in the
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

    /// A window in Kanif's style around a SwiftUI view, as tall as it (see WindowFit).
    static func make<Content: View, Window: NSWindow>(_ title: String, width: CGFloat, content: Content,
                                                      as type: Window.Type = NSWindow.self) -> Window {
        let host = NSHostingView(rootView: content.fitsWindow(ownWindow: true))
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

// MARK: - The gear

/// The gear of Kanif's windows that have settings (the Color Picker, Convert Media, Download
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
