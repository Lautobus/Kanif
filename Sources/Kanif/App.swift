import AppKit
import SwiftUI

/// Kanif: the menu bar app, and the developer aids that draw a picture and quit.
@main
enum Entry {
    @MainActor static func main() {
        DeveloperAids.lockDownIfInstalled()
        // Developer aids, used by build.sh and to check the icons.
        if let path = DeveloperAids.value(after: "--snapshot") {
            IconSheet.render(to: path)
            return
        }
        if let id = DeveloperAids.value(after: "--render-icon"), let path = DeveloperAids.value(after: "--render-icon", offset: 2) {
            AppIconRenderer.render(toolID: id, to: path)
            return
        }
        if let path = DeveloperAids.value(after: "--render-app-icon") {
            KanifAppIcon.render(to: path)
            return
        }
        if let path = DeveloperAids.value(after: "--render-menu-bar-icon") {
            KanifGlyph.renderMenuBarIcons(to: path)
            return
        }
        if let path = DeveloperAids.value(after: "--snapshot-hud") {
            RecordingHUDView.render(to: path)
            return
        }
        // `--check-scroll`: Ruban's own checks of the scrolling capture's engine (pages drawn here, joined, compared
        // byte for byte), run in Kanif's build.
        if DeveloperAids.has("--check-scroll") {
            do { try Verification.check() } catch { print(error); exit(1) }
            return
        }
        if let path = DeveloperAids.value(after: "--snapshot-scroll-hud") {
            ScrollCaptureHUDView.render(to: path)
            return
        }
        if let folder = DeveloperAids.value(after: "--snapshot-selection") {
            SelectionSnapshot.render(to: folder, background: DeveloperAids.value(after: "--background"))
            return
        }

        if let path = DeveloperAids.value(after: "--snapshot-toast") {
            ToastHUD.render(to: path)
            return
        }

        MenuBarApp.run()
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

/// Owns the menu bar icon and the panel (MenuPanel) that opens under it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var panel: MenuPanel!
    private let model = ToolboxModel()
    private let panelFit = WindowFit()
    /// When the panel last closed: a click on the icon that closed it doesn't reopen it.
    private var lastClosed: Date?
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

    /// An update is about to relaunch Kanif (Updates): it quits for real, windows and all.
    static func relaunchingForUpdate() { quitting = true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Logging out, restarting or shutting down: always quit.
        let reason = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))
        if reason == nil, !Self.quitting, KanifWindows.shared.isAnyOpen {
            KanifWindows.shared.closeAll()
            return .terminateCancel
        }
        // Quit Kanif with a download or a conversion running: it stops with Kanif, if so wished, and
        // Kanif quits once it has cleaned up (10 s at most).
        if reason == nil, MediaQueue.anyRunning {
            guard MediaToolBase.confirmStop(what: "Quit Kanif?", consequence: "A download or a conversion is running. Quitting stops it.",
                                            button: "Stop and Quit") else { return .terminateCancel }
            Task { @MainActor in
                await MediaQueue.stopAll(within: .seconds(10))
                let reply = self.quitAfterRecording(reason)
                if reply != .terminateLater { NSApp.reply(toApplicationShouldTerminate: reply == .terminateNow) }
            }
            return .terminateLater
        }
        return quitAfterRecording(reason)
    }

    /// The end of a quit: a recording in progress is stopped and saved first, if so wished.
    private func quitAfterRecording(_ reason: NSAppleEventDescriptor?) -> NSApplication.TerminateReply {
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
        BundledTools.removeFormerYtDlpCopies() // yt-dlp runs from the app now
        SignIns.removeLeftovers() // cookies files a crash left behind
        NSApp.mainMenu = MainMenu.make()
        KanifTheme.follow()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = KanifGlyph.menuBarImage
            button.imagePosition = .imageLeading
            button.toolTip = "Kanif"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            updateDot = MenuBarUpdateDot(on: button)
        }

        // The panel takes its content's size through WindowFit (as it opens, see showPanel, then
        // with a spring); the content never sizes the window itself.
        let host = NSHostingView(rootView: PanelContent(model: model, fit: panelFit))
        host.sizingOptions = []
        panel = MenuPanel(content: host)
        panelFit.attach(panel)
        // The panel gets ready for its next opening as soon as it closes (at the top,
        // nothing highlighted), so these changes happen while it is away, never as it opens.
        panel.didClose = { [weak self] in
            self?.lastClosed = Date()
            self?.panelFit.panelClosed()
            self?.model.panelWillOpen()
        }

        // The Media tools say what they have at work, for their rows.
        MediaQueue.tell = { [model] tool, work in model.setWork(work, of: tool.rawValue) }

        // Updates: a new version puts a dot on the icon and a line in the panel (see Updates).
        updates = Updates()
        model.updates = updates
        updates.availabilityChanged = { [weak self] version in
            self?.model.availableUpdate = version
            self?.updateDot?.isShown = version != nil
        }

        model.closePanel = { [weak self] in self?.panel.dismiss(quickly: true) }
        model.dismissPanel = { [weak self] in self?.panel.dismiss() }
        model.showPanel = { [weak self] settings in self?.showPanel(settings: settings) }
        model.panelShown = { [weak self] in self?.panel.isOpen ?? false }
        model.keepPanelOpen = { [weak self] keep in
            guard let self else { return }
            self.panel.staysOpen = keep
            if !keep { self.panel.makeKey() }
        }
        QRCodeWindow.shared.hasPermission = { [model] in Capture.hasPermission(model) }
        model.setMenuBarTitle = { [weak self] title in
            self?.statusItem.button?.attributedTitle = title ?? NSAttributedString(string: "")
        }

        // Developer aids: `--open <tool id>` runs a tool at launch, `--show-panel` opens the panel
        // (to check it on screen), `--settings [capture|tools|dock]` the panel on Kanif's settings
        // or the Tools in Dock window, `--qr create [text]` or `--qr read [picture]` the QR Code window (`--qr-format svg`). With `--snapshot-window
        // file.png`, they are drawn off screen into a PNG instead (see WindowSnapshot).
        let arguments = DeveloperAids.arguments
        if DeveloperAids.has("--show-panel") {
            if let snapshot = WindowSnapshot.request {
                model.panelWillOpen()
                let window = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: KanifUI.Width.panel, height: 400),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: ToolsPanel(model: model, row: DeveloperAids.value(after: "--highlight")).background(KanifUI.bodyColor))
                window.orderFrontRegardless()
                panelSnapshotWindow = window
                WindowSnapshot.take({ [weak self] in self?.panelSnapshotWindow }, to: snapshot.path, dark: snapshot.dark)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.showPanel(settings: false) }
            }
        }
        if DeveloperAids.has("--settings") {
            let page = DeveloperAids.value(after: "--settings")
            if let snapshot = WindowSnapshot.request {
                model.panelWillOpen(settings: true)
                model.settingsPage = page.flatMap(SettingsPage.init(rawValue:)) ?? .general
                let window = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: KanifUI.Width.settings, height: 400),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.contentView = NSHostingView(rootView: ToolsPanel(model: model).background(KanifUI.bodyColor))
                window.orderFrontRegardless()
                panelSnapshotWindow = window
                WindowSnapshot.take({ [weak self] in self?.panelSnapshotWindow }, to: snapshot.path, dark: snapshot.dark)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.model.openSettings(page.flatMap(SettingsPage.init(rawValue:)) ?? .general)
                }
            }
        }
        if DeveloperAids.has("--qr") {
            let given = DeveloperAids.value(after: "--qr", offset: 2)
            let tab: QRTab = DeveloperAids.value(after: "--qr") == "read" ? .read : .create
            WindowSnapshot.takeOrShow(QRCodeWindow.shared.demo(tab, given))
        }
        // `--demo-recording-hud`: the recording capsule with a running timer, without recording anything.
        if DeveloperAids.has("--demo-recording-hud") {
            let model = self.model
            model.recordingStarted {
                model.recordingEnded()
                RecordingHUD.shared.hide()
            }
            RecordingHUD.shared.show(model: model, avoiding: nil)
        }
        // `--demo-color "#3A7BD5" [scale|tints|shades|tones|harmony|history|settings] [dark]`: the Color Picker window.
        if let color = DeveloperAids.value(after: "--demo-color").flatMap(RGBColor.init(parsing:)) {
            ColorWindow.shared.demo(color, view: DeveloperAids.value(after: "--demo-color", offset: 2), dark: arguments.contains("dark"))
        }
        // `--demo-update 2.1.0`: the panel and the icon as when a new version is waiting.
        if let version = DeveloperAids.value(after: "--demo-update") {
            model.availableUpdate = version
            updateDot?.isShown = true
        }
        // `--snapshot-menu-bar file.png`: the menu bar icon as its button draws it, then beside a
        // recording time (`file-time.png`), then Kanif quits. With `--demo-update`, the dot's place.
        if let path = DeveloperAids.value(after: "--snapshot-menu-bar") {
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
        // `--tool convert-media` (or download-media): its window, with `--tab sound`, `--demo-list`
        // (a job in each state, nothing done), `--media-settings`, `--convert <file>`,
        // `--download <links>`, `--change '<result as JSON>'`, `--history-folder <path>`.
        if let tool = DeveloperAids.value(after: "--tool").flatMap(MediaTool.init(rawValue:)) {
            let media = tool.model
            DemoLists.fillIfAsked(tool)
            media.queue.changeFirstWhenDone { media.tab }
            if let file = DeveloperAids.value(after: "--convert") { ConvertMedia.shared.open([URL(fileURLWithPath: file)]) }
            if DeveloperAids.value(after: "--download") != nil, let index = arguments.firstIndex(of: "--download") {
                DownloadMedia.shared.add(DownloadMedia.links(in: arguments[(index + 1)...].joined(separator: " ")), in: media.tab)
            }
            if DeveloperAids.has("--media-settings") { media.showingSettings = true }
            WindowSnapshot.takeOrShow(media.prepareWindow())
        }
        if let id = DeveloperAids.value(after: "--open"), let tool = model.tools.first(where: { $0.id == id }) {
            model.run(tool)
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if model.stopRecordingIfRunning() { return }
        if panel.isOpen {
            panel.dismiss()
            return
        }
        // A click on the icon that has just closed the panel (it took the focus away) doesn't open it again.
        if let lastClosed, Date().timeIntervalSince(lastClosed) < 0.25 { return }
        showPanel(settings: false)
    }

    /// Opens the panel on the tools, or on the settings (⌘, while it was closed).
    private func showPanel(settings: Bool) {
        guard let button = statusItem.button else { return }
        model.previousApp = NSWorkspace.shared.frontmostApplication
        model.panelWillOpen(settings: settings)
        // Under the icon, on its screen; laid out first, so it opens at its size, the first time too.
        if let window = button.window {
            panel.anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            panel.screenArea = (window.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        }
        guard let size = panelFit.panelWillOpen() else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.open(size: size)
        // From now on, the swaps between tools and settings are animated.
        DispatchQueue.main.async { [model] in model.panelDidOpen() }
    }
}

