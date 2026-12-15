import AppKit
import SwiftUI

/// Kanif's own windows (Color Picker, the two of QR codes, the settings, Tools in Dock). Kanif lives in the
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

    func closeAll() { open.reversed().forEach { $0.close() } }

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

// MARK: - Light or dark

/// Kanif's appearance: macOS's, or always light, or always dark. Chosen in Kanif's settings, and
/// followed by the tool apps, which read it in Kanif's preferences.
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
