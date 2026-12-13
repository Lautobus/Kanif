import AppKit
import SwiftUI

/// One executable, several apps: Kanif (menu bar) and the tool apps bundled inside it, told apart by
/// the `KanifTool` key of their Info.plist.
@main
enum Entry {
    @MainActor static func main() {
        DeveloperAids.lockDownIfInstalled()
        let arguments = DeveloperAids.arguments
        func value(after flag: String, offset: Int = 1) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + offset < arguments.count else { return nil }
            return arguments[index + offset]
        }

        // Developer aids, used by build.sh and to check the icons.
        if let path = value(after: "--snapshot") {
            IconSheet.render(to: path)
            return
        }
        if let id = value(after: "--render-icon"), let path = value(after: "--render-icon", offset: 2) {
            AppIconRenderer.render(toolID: id, to: path)
            return
        }
        if let path = value(after: "--render-app-icon") {
            KanifAppIcon.render(to: path)
            return
        }
        if let path = value(after: "--render-menu-bar-icon") {
            KanifGlyph.renderMenuBarIcons(to: path)
            return
        }
        if let path = value(after: "--snapshot-hud") {
            RecordingHUDView.render(to: path)
            return
        }
        if let path = value(after: "--snapshot-scroll-hud") {
            ScrollCaptureHUDView.render(to: path)
            return
        }
        if let folder = value(after: "--snapshot-selection") {
            SelectionSnapshot.render(to: folder, background: value(after: "--background"))
            return
        }

        if let path = value(after: "--snapshot-toast") {
            ToastHUD.render(to: path)
            return
        }

        let tool = Bundle.main.object(forInfoDictionaryKey: "KanifTool") as? String ?? value(after: "--tool")
        switch tool {
        case "download-video": DownloaderApp.main()
        case "convert-video": ConverterApp.main()
        case "convert-image": ImageConverterApp.main()
        default: MenuBarApp.run()
        }
    }
}

enum MenuBarApp {
    @MainActor static func run() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // menu bar only
        app.run()
    }
}

/// Owns the menu bar icon and the panel (a popover) that opens under it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let model = ToolboxModel()
    private let panelFit = WindowFit()
    private var menuBarDrop: MenuBarDrop?
    private var updateDot: MenuBarUpdateDot?
    private var panelSnapshotWindow: NSWindow?
    private var updates: Updates!

    /// Set by the settings' "Quit Kanif": any other quit (⌘Q, the Dock) only closes Kanif's windows.
    private static var quitting = false

    static func quit() {
        quitting = true
        NSApp.terminate(nil)
        quitting = false // the quit was called off (a recording, see applicationShouldTerminate)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Logging out, restarting or shutting down: always quit.
        let reason = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))
        if reason == nil, !Self.quitting, KanifWindows.shared.isAnyOpen {
            KanifWindows.shared.closeAll()
            return .terminateCancel
        }
        guard reason == nil, model.isRecording else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Quit Kanif?"
        alert.informativeText = "A recording is in progress. Stop and save it before quitting."
        alert.addButton(withTitle: "Save & Quit")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        // The recording may have ended while the question was up.
        guard model.isRecording else { return .terminateNow }
        model.whenRecordingEnds = { NSApp.reply(toApplicationShouldTerminate: true) }
        _ = model.stopRecordingIfRunning()
        return .terminateLater
    }

    /// Kanif › Settings… (⌘,) when the Color Picker isn't in front (it takes it otherwise).
    @objc func openSettings(_ sender: Any?) { model.openSettings() }

    /// Kanif › Check for Updates…
    @objc func checkForUpdates(_ sender: Any?) {
        updates.checkNow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        KanifWindows.shared.reopen()
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        KanifTheme.follow()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            // Filled, like most menu bar icons: the outline version reads poorly at this size.
            button.image = KanifGlyph.menuBarImage
            button.imagePosition = .imageLeading
            button.toolTip = "Kanif"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            menuBarDrop = MenuBarDrop(button: button, model: model)
            updateDot = MenuBarUpdateDot(on: button)
        }

        // The popover takes the panel's own size, through WindowFit (just before each opening, see
        // showPanel). Left to the hosting controller, the size would count the popover's edges twice
        // (hasFullSizeContent), leaving strips on the top and right.
        let host = NSHostingController(rootView: PopoverPanel(model: model, fit: panelFit))
        host.sizingOptions = []
        popover.contentViewController = host
        popover.behavior = .transient
        popover.hasFullSizeContent = true // the background reaches into the arrow
        panelFit.attach(popover)
        // The panel gets ready for its next opening as soon as it closes (at the top,
        // nothing highlighted), so these changes happen while it is away, never as it opens.
        _ = NotificationCenter.default.addObserver(forName: NSPopover.didCloseNotification, object: popover,
                                                   queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.model.panelWillOpen() }
        }

        // Updates: a new version puts a dot on the icon and a line in the panel (see Updates).
        updates = Updates()
        model.updates = updates
        updates.availabilityChanged = { [weak self] version in
            self?.model.availableUpdate = version
            self?.updateDot?.isShown = version != nil
        }

        model.closePanel = { [weak self] in self?.popover.performClose(nil) }
        CodeWindow.shared.askForPermission = { [model] in _ = Capture.hasPermission(model) }
        model.setMenuBarTitle = { [weak self] title in
            self?.statusItem.button?.attributedTitle = title ?? NSAttributedString(string: "")
        }

        // Developer aids: `--open <tool id>` runs a tool at launch, `--show-panel` opens the panel
        // (to check it on screen), `--settings [capture|tools|dock]` Kanif's settings or Tools
        // in Dock, `--qr create|read [text or picture]` the QR Code window. With `--snapshot-window
        // file.png`, they are drawn off screen into a PNG instead (see WindowSnapshot).
        let arguments = DeveloperAids.arguments
        func value(after flag: String, offset: Int = 1) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + offset < arguments.count,
                  !arguments[index + offset].hasPrefix("--") else { return nil }
            return arguments[index + offset]
        }
        if arguments.contains("--show-panel") {
            if let snapshot = WindowSnapshot.request {
                model.panelWillOpen()
                let window = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: KanifUI.Width.panel, height: 400),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: ToolsPanel(model: model, row: value(after: "--highlight")))
                window.orderFrontRegardless()
                panelSnapshotWindow = window
                WindowSnapshot.take({ [weak self] in self?.panelSnapshotWindow }, to: snapshot.path, dark: snapshot.dark)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.showPanel() }
            }
        }
        if arguments.contains("--settings") {
            let page = value(after: "--settings")
            let window = page == "dock" ? DockWindow.shared.prepare(model)
                : SettingsWindow.shared.prepare(model, page.flatMap(SettingsPage.init(rawValue:)) ?? .general)
            WindowSnapshot.takeOrShow(window)
        }
        if arguments.contains("--qr") {
            WindowSnapshot.takeOrShow(CodeWindow.shared.demo(value(after: "--qr") ?? "create", value(after: "--qr", offset: 2)))
        }
        // `--demo-recording-hud`: the recording capsule with a running timer, without recording anything.
        if arguments.contains("--demo-recording-hud") {
            let model = self.model
            model.recordingStarted {
                model.recordingEnded()
                RecordingHUD.shared.hide()
            }
            RecordingHUD.shared.show(model: model, avoiding: nil)
        }
        // `--demo-color "#3A7BD5" [scale|tints|shades|tones|harmony|history|settings] [dark]`: the Color Picker window.
        if let index = arguments.firstIndex(of: "--demo-color"), index + 1 < arguments.count,
           let color = RGBColor(parsing: arguments[index + 1]) {
            let view = index + 2 < arguments.count ? arguments[index + 2] : nil
            ColorWindow.shared.demo(color, view: view, dark: arguments.contains("dark"))
        }
        // `--demo-update 2.1.0`: the panel and the icon as when a new version is waiting.
        if let index = arguments.firstIndex(of: "--demo-update"), index + 1 < arguments.count {
            model.availableUpdate = arguments[index + 1]
            updateDot?.isShown = true
        }
        // `--snapshot-menu-bar file.png`: the menu bar icon as its button draws it, then beside a
        // recording time (`file-time.png`), then Kanif quits. With `--demo-update`, the dot's place.
        if let index = arguments.firstIndex(of: "--snapshot-menu-bar"), index + 1 < arguments.count {
            let path = arguments[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self, let button = self.statusItem.button else { return }
                KanifGlyph.snapshot(button, to: path)
                self.model.showMenuBarText("0:42")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    KanifGlyph.snapshot(button, to: path.replacingOccurrences(of: ".png", with: "-time.png"))
                    NSApp.terminate(nil)
                }
            }
        }
        if let index = arguments.firstIndex(of: "--open"), index + 1 < arguments.count,
           let tool = model.tools.first(where: { $0.id == arguments[index + 1] }) {
            model.run(tool)
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if model.stopRecordingIfRunning() { return }
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        showPanel()
    }

    private func showPanel() {
        guard let button = statusItem.button else { return }
        model.previousApp = NSWorkspace.shared.frontmostApplication
        model.panelWillOpen()
        // The panel is laid out first and the popover opens at that size, the first time too.
        panelFit.popoverWillOpen()
        // A chosen theme; with macOS's, the popover follows the menu bar icon as before.
        popover.appearance = KanifTheme.current.appearance
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
    }
}

