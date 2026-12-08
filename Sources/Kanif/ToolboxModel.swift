import AppKit
import ServiceManagement
import SwiftUI

enum PanelTab: Hashable {
    case recents
    case category(ToolCategory)
    /// Every tool shown, on the panel's only page (`onePage`).
    case all
}

/// A message shown at the top of the panel, with an optional button.
struct Banner {
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
}

@MainActor
final class ToolboxModel: ObservableObject {
    @Published var tab: PanelTab = .category(.captures)
    /// The panel shows Kanif's settings instead of the tools.
    @Published var showingSettings = false
    /// Whether the next change of page (a tab, the settings) is animated: yes when asked for in
    /// the panel, no when the panel resets on opening.
    var swapAnimated = false
    /// "Choose Tools…": the settings open on the tool switches (each change scrolls the settings page there).
    @Published var settingsJump = 0
    @Published private(set) var recentIDs: [String] = []
    @Published var banner: Banner?
    @Published var keepAwake = false
    @Published var hiddenFilesVisible = false
    @Published var launchAtLogin = false
    @Published private(set) var isRecording = false
    @Published private(set) var recordingSeconds = 0
    @Published private(set) var recordingStopping = false
    @Published var showClicks: Bool {
        didSet { UserDefaults.standard.set(showClicks, forKey: Keys.showClicks) }
    }
    /// Files dropped on the menu bar icon go to their tool (see MenuBarDrop). Off by default.
    @Published var menuBarDrop: Bool {
        didSet { UserDefaults.standard.set(menuBarDrop, forKey: Keys.menuBarDrop) }
    }
    /// Every tool on a single page, without tabs (no Recent, no categories): for those who keep
    /// only a few tools. Off by default; chosen in the settings, never by Kanif itself.
    @Published var onePage: Bool {
        didSet {
            UserDefaults.standard.set(onePage, forKey: Keys.onePage)
            tab = openingTab
        }
    }
    /// Tools turned off in "Customize Tools…" (by id): not shown anywhere in the panel.
    @Published private(set) var hiddenIDs: Set<String>
    /// Screen Recording allowed (refreshed when the settings open).
    @Published private(set) var canRecordScreen = false
    /// A newer Kanif that the daily check found and nobody has looked at yet (see Updates).
    @Published var availableUpdate: String?

    let tools = ToolCatalog.all
    /// Set by AppDelegate.
    var closePanel: () -> Void = {}
    /// Set by AppDelegate: only the menu bar app checks for updates.
    var updates: Updates?
    var setMenuBarTitle: (NSAttributedString?) -> Void = { _ in }
    /// The app that was in front before the panel opened, to give it focus back.
    var previousApp: NSRunningApplication?

    private var recordingStartedAt: Date?
    private var recordingTicker: Timer?
    private var stopRecordingAction: (() -> Void)?

    private enum Keys {
        static let recents = "recentTools"
        static let showClicks = "showClicks"
        static let hiddenTools = "hiddenTools"
        static let menuBarDrop = "menuBarDrop"
        static let onePage = "onePage"
    }

    init() {
        UserDefaults.standard.removeObject(forKey: "timerDelay") // Timed Capture's delay, removed in 2.0
        showClicks = UserDefaults.standard.bool(forKey: Keys.showClicks)
        menuBarDrop = UserDefaults.standard.bool(forKey: Keys.menuBarDrop)
        onePage = UserDefaults.standard.bool(forKey: Keys.onePage)
        recentIDs = UserDefaults.standard.stringArray(forKey: Keys.recents) ?? []
        // Only ids of tools that still exist (a removed tool must not keep "Show all" on).
        hiddenIDs = Set(UserDefaults.standard.stringArray(forKey: Keys.hiddenTools) ?? [])
            .intersection(ToolCatalog.all.map(\.id))
    }

    // MARK: Panel

    func panelWillOpen() {
        banner = nil
        swapAnimated = false // reset while the panel is away: no swap animation as it opens
        showingSettings = false
        recentIDs = UserDefaults.standard.stringArray(forKey: Keys.recents) ?? []
        tab = openingTab
        refreshSettings()
        Task { hiddenFilesVisible = await SystemTools.hiddenFilesVisible() }
    }

    var recentTools: [Tool] { recentIDs.compactMap { id in visibleTools.first { $0.id == id } } }

    var visibleTools: [Tool] { tools.filter { !hiddenIDs.contains($0.id) } }

    /// The categories that still have a tool shown (the others lose their tab).
    var visibleCategories: [ToolCategory] {
        ToolCategory.allCases.filter { category in visibleTools.contains { $0.category == category } }
    }

    func tools(in category: ToolCategory) -> [Tool] { visibleTools.filter { $0.category == category } }

    func isHidden(_ tool: Tool) -> Bool { hiddenIDs.contains(tool.id) }

    func setHidden(_ tool: Tool, _ hidden: Bool) {
        setHidden([tool], hidden)
    }

    /// A whole category: its tab leaves the panel when all its tools are hidden.
    func setHidden(_ category: ToolCategory, _ hidden: Bool) {
        setHidden(tools.filter { $0.category == category }, hidden)
    }

    private func setHidden(_ some: [Tool], _ hidden: Bool) {
        for tool in some {
            if hidden { hiddenIDs.insert(tool.id) } else { hiddenIDs.remove(tool.id) }
        }
        UserDefaults.standard.set(hiddenIDs.sorted(), forKey: Keys.hiddenTools)
        if case .category(let category) = tab, !visibleCategories.contains(category) { tab = firstCategoryTab }
    }

    func showAllTools() {
        hiddenIDs.removeAll()
        UserDefaults.standard.removeObject(forKey: Keys.hiddenTools)
    }

    private var firstCategoryTab: PanelTab { visibleCategories.first.map { .category($0) } ?? .recents }

    /// The page the panel opens on: its only one, or Recent (the first category while Recent is empty).
    private var openingTab: PanelTab {
        if onePage { return .all }
        return recentTools.isEmpty ? firstCategoryTab : .recents
    }

    func run(_ tool: Tool) {
        // Saved now, shown in Recent the next time the panel opens (tiles don't move under the pointer).
        let recents = Array(([tool.id] + recentIDs.filter { $0 != tool.id }).prefix(6))
        UserDefaults.standard.set(recents, forKey: Keys.recents)
        Task { await tool.run(self) }
    }

    func reactivatePreviousApp() {
        if let app = previousApp, app != NSRunningApplication.current { app.activate() }
    }

    // MARK: Menu bar text (recording)

    func showMenuBarText(_ text: String?) {
        setMenuBarTitle(text.map {
            NSAttributedString(string: " \($0)", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
        })
    }

    func recordingStarted(stop: @escaping () -> Void) {
        isRecording = true
        recordingSeconds = 0
        recordingStopping = false
        recordingStartedAt = Date()
        stopRecordingAction = stop
        updateRecordingTitle()
        recordingTicker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateRecordingTitle() }
        }
    }

    func recordingEnded() {
        isRecording = false
        recordingStopping = false
        recordingTicker?.invalidate()
        recordingTicker = nil
        recordingStartedAt = nil
        stopRecordingAction = nil
        setMenuBarTitle(nil)
    }

    /// A click on the menu bar icon during a recording stops it.
    func stopRecordingIfRunning() -> Bool {
        guard isRecording, !recordingStopping else { return isRecording }
        recordingStopping = true
        recordingTicker?.invalidate()
        recordingTicker = nil
        showMenuBarText("Stopping…")
        let stop = stopRecordingAction
        stopRecordingAction = nil
        stop?()
        return true
    }

    private func updateRecordingTitle() {
        guard let start = recordingStartedAt else { return }
        let seconds = Int(Date().timeIntervalSince(start))
        recordingSeconds = seconds
        let title = NSMutableAttributedString(string: " ●", attributes: [
            .foregroundColor: NSColor.systemRed, .font: NSFont.systemFont(ofSize: 11),
        ])
        title.append(NSAttributedString(string: String(format: " %d:%02d", seconds / 60, seconds % 60), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
        ]))
        setMenuBarTitle(title)
    }

    // MARK: Settings

    /// The gear, ⌘, or "Choose Tools…" (`atTools`): the panel swaps its tools for the settings.
    func openSettings(atTools: Bool = false, animated: Bool = true) {
        swapAnimated = animated
        refreshSettings()
        showingSettings = true
        if atTools { settingsJump += 1 }
    }

    /// The panel's tabs: Recent, then the categories that still have a tool shown; with every
    /// tool on one page, that page only (and no tabs on screen).
    var panelTabs: [PanelTab] { onePage ? [.all] : [.recents] + visibleCategories.map { .category($0) } }

    /// A tab: shows its tools (and leaves the settings).
    func select(_ tab: PanelTab) {
        swapAnimated = true // the panel is on screen
        self.tab = tab
        showingSettings = false
    }

    /// Back from the settings to the tools, with the swap animation (the panel is on screen).
    func closeSettings() {
        swapAnimated = true
        showingSettings = false
    }

    func refreshSettings() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        canRecordScreen = CGPreflightScreenCaptureAccess()
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            banner = Banner(text: "Couldn't change Open at Login: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Where macOS saves screenshots (set in ⇧⌘5 › Options). Desktop by default.
    var captureFolderURL: URL {
        let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        let path = (raw?.isEmpty == false ? raw! : "~/Desktop") as NSString
        return URL(fileURLWithPath: path.expandingTildeInPath, isDirectory: true)
    }

    var captureFolderName: String { FileManager.default.displayName(atPath: captureFolderURL.path) }

    func openCaptureFolder() {
        closePanel()
        NSWorkspace.shared.open(captureFolderURL)
    }

    func openScreenRecordingSettings() {
        closePanel()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
