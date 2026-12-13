import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// A message shown at the top of the panel, with an optional button.
struct Banner {
    let text: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
}

/// What a capture takes.
enum CaptureTarget: String, CaseIterable {
    case area, window, screen

    var title: String {
        switch self {
        case .area: "Area"
        case .window: "Window"
        case .screen: "Screen"
        }
    }
}

/// The order of the panel's tools.
enum ToolOrder: String, CaseIterable {
    /// The app's: the catalogue's order, in groups.
    case standard
    /// The one set with the arrows in Settings › Tools, without groups.
    case custom

    var title: String { self == .standard ? "Default" : "Custom" }
}

/// What becomes of it.
enum CaptureResult: String {
    /// To the clipboard, without a file.
    case copy
    /// To macOS's floating thumbnail, then a file where macOS saves screenshots.
    case save
    case record
}

/// Once the target is chosen: its bar of three buttons, or one result at once.
enum AfterSelecting: String, CaseIterable {
    case ask, copy, save, record

    var title: String {
        switch self {
        case .ask: "Ask every time"
        case .copy: "Copy"
        case .save: "Save"
        case .record: "Record"
        }
    }

    /// nil: ask.
    var result: CaptureResult? { CaptureResult(rawValue: rawValue) }
}

@MainActor
final class ToolboxModel: ObservableObject {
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
    /// What happens once an area, a window or the screen is chosen, each on its own.
    @Published private(set) var afterSelecting: [CaptureTarget: AfterSelecting]
    /// The tools switched off in Settings › Tools, by id: not in the panel, and dropped files don't go to them.
    @Published private(set) var disabledIDs: Set<String>
    /// The panel's order: the app's, or the one set in Settings › Tools.
    @Published private(set) var toolOrder: ToolOrder
    /// Every tool in the Custom order, switched off or not, so one switched back on finds its place again.
    @Published private(set) var customOrder: [String]
    /// The panel shows Kanif's settings instead of the tools (the gear, ⌘,); the gear again or Esc brings them back.
    @Published private(set) var showingSettings = false
    @Published var settingsPage: SettingsPage = .general
    /// Off while the panel opens: it shows the tools or the settings at once, without the swap.
    @Published private(set) var swapAnimated = false
    /// Counts the panel's openings: nothing is highlighted as it opens, and the keyboard is its own.
    @Published private(set) var openings = 0
    /// Screen Recording allowed (refreshed when the panel or the settings open).
    @Published private(set) var canRecordScreen = false
    /// A newer Kanif that the daily check found and nobody has looked at yet (see Updates).
    @Published var availableUpdate: String?
    /// Changes when the place or the format of screenshots does (macOS keeps them, see Screenshots).
    @Published private(set) var screenshotSettings = 0

    let tools = ToolCatalog.all
    /// Set by AppDelegate.
    /// Closes the panel quickly: a tool it launches is about to start (a capture must not see it).
    var closePanel: () -> Void = {}
    /// Closes the panel as the user asked (Esc): the opening played backwards.
    var dismissPanel: () -> Void = {}
    /// Set by AppDelegate: opens the panel under the menu bar icon, on the settings if asked.
    var showPanel: (_ settings: Bool) -> Void = { _ in }
    /// Set by AppDelegate.
    var panelShown: () -> Bool = { false }
    /// Set by AppDelegate: while a folder is chosen in the settings, the panel stays open.
    var keepPanelOpen: (Bool) -> Void = { _ in }
    /// Set by AppDelegate: only the menu bar app checks for updates.
    var updates: Updates?
    var setMenuBarTitle: (NSAttributedString?) -> Void = { _ in }
    /// The app that was in front before the panel opened, to give it focus back.
    var previousApp: NSRunningApplication?

    private var recordingStartedAt: Date?
    private var recordingTicker: Timer?
    private var stopRecordingAction: (() -> Void)?
    /// Quitting waits for the recording to be saved (see AppDelegate).
    var whenRecordingEnds: (() -> Void)?

    private enum Keys {
        static let showClicks = "showClicks"
        static let menuBarDrop = "menuBarDrop"
        static let disabledTools = "disabledTools"
        static let toolOrder = "toolOrder"
        static let customOrder = "customToolOrder"
        static func after(_ target: CaptureTarget) -> String { "afterSelecting.\(target.rawValue)" }
    }

    init() {
        let defaults = UserDefaults.standard
        showClicks = defaults.bool(forKey: Keys.showClicks)
        menuBarDrop = defaults.bool(forKey: Keys.menuBarDrop)
        afterSelecting = Dictionary(uniqueKeysWithValues: CaptureTarget.allCases.map { target in
            (target, defaults.string(forKey: Keys.after(target)).flatMap(AfterSelecting.init(rawValue:)) ?? .ask)
        })
        disabledIDs = Set(defaults.stringArray(forKey: Keys.disabledTools) ?? [])
        toolOrder = defaults.string(forKey: Keys.toolOrder).flatMap(ToolOrder.init(rawValue:)) ?? .standard
        customOrder = defaults.stringArray(forKey: Keys.customOrder) ?? []
    }

    // MARK: Panel

    /// Each opening shows the tools, unless it was asked for the settings (⌘, from a Kanif window).
    func panelWillOpen(settings: Bool = false) {
        banner = nil
        openings += 1
        swapAnimated = false
        showingSettings = settings
        refreshSettings()
        Task { hiddenFilesVisible = await SystemTools.hiddenFilesVisible() }
    }

    /// The panel has shown its first page: changes from now on are animated.
    func panelDidOpen() { swapAnimated = true }

    // MARK: Which tools, in which order (Settings › Tools)

    /// The panel's list, part by part: in the Default order, the groups that still have a tool
    /// switched on (a hairline between them); in the Custom order, one part without hairlines.
    var panelSections: [[Tool]] {
        switch toolOrder {
        case .standard:
            return ToolGroup.allCases
                .map { group in tools.filter { $0.group == group && isEnabled($0) } }
                .filter { !$0.isEmpty }
        case .custom:
            let shown = orderedTools.filter(isEnabled)
            return shown.isEmpty ? [] : [shown]
        }
    }

    /// The whole list, from top to bottom, as the arrow keys go through it.
    var panelTools: [Tool] { panelSections.flatMap { $0 } }

    /// Every tool, switched on or off, in the order the settings show: the app's, or the Custom one.
    var orderedTools: [Tool] {
        guard toolOrder == .custom else { return tools }
        let known = customOrder.compactMap { id in tools.first { $0.id == id } }
        return known + tools.filter { tool in !known.contains { $0.id == tool.id } }
    }

    /// The Custom order is Kanif's own: nothing to reset.
    var customIsKanifOrder: Bool { orderedTools.map(\.id) == tools.map(\.id) }

    /// Back to Kanif's order in the Custom list. The switches stay as they are.
    func resetCustomOrder() {
        customOrder = []
        UserDefaults.standard.removeObject(forKey: Keys.customOrder)
    }

    func isEnabled(_ tool: Tool) -> Bool { !disabledIDs.contains(tool.id) }

    func isEnabled(id: String) -> Bool { !disabledIDs.contains(id) }

    /// Switched off, a tool leaves the panel. Stay Awake stops first: nothing would be left to stop it.
    func setEnabled(_ tool: Tool, _ on: Bool) {
        if !on, tool.id == "awake", keepAwake { keepAwake = SystemTools.setKeepAwake(false) }
        if on { disabledIDs.remove(tool.id) } else { disabledIDs.insert(tool.id) }
        UserDefaults.standard.set(disabledIDs.sorted(), forKey: Keys.disabledTools)
    }

    func setToolOrder(_ order: ToolOrder) {
        toolOrder = order
        UserDefaults.standard.set(order.rawValue, forKey: Keys.toolOrder)
    }

    /// Where a tool can go in the Custom order.
    enum Move: CaseIterable {
        case top, up, down, bottom

        var title: String {
            switch self {
            case .top: "Move to Top"
            case .up: "Move Up"
            case .down: "Move Down"
            case .bottom: "Move to Bottom"
            }
        }

        var symbol: String {
            switch self {
            case .top: "arrow.up.to.line"
            case .up: "arrow.up"
            case .down: "arrow.down"
            case .bottom: "arrow.down.to.line"
            }
        }
    }

    /// Whether the move would change anything: nothing goes above the first or below the last.
    func canMove(_ tool: Tool, _ move: Move) -> Bool {
        guard let index = orderedTools.firstIndex(where: { $0.id == tool.id }) else { return false }
        switch move {
        case .top, .up: return index > 0
        case .down, .bottom: return index < orderedTools.count - 1
        }
    }

    func move(_ tool: Tool, _ move: Move) {
        var ids = orderedTools.map(\.id)
        guard canMove(tool, move), let index = ids.firstIndex(of: tool.id) else { return }
        ids.remove(at: index)
        switch move {
        case .top: ids.insert(tool.id, at: 0)
        case .up: ids.insert(tool.id, at: index - 1)
        case .down: ids.insert(tool.id, at: index + 1)
        case .bottom: ids.append(tool.id)
        }
        customOrder = ids
        UserDefaults.standard.set(ids, forKey: Keys.customOrder)
    }

    func setAfterSelecting(_ target: CaptureTarget, _ after: AfterSelecting) {
        afterSelecting[target] = after
        UserDefaults.standard.set(after.rawValue, forKey: Keys.after(target))
    }

    func run(_ tool: Tool) {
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
        whenRecordingEnds?()
        whenRecordingEnds = nil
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

    /// The gear or ⌘,: the panel shows the settings, and opens for them if it was closed.
    func openSettings(_ page: SettingsPage = .general) {
        settingsPage = page
        if panelShown() { showingSettings = true } else { showPanel(true) }
    }

    /// The gear again, or Esc: back to the tools.
    func closeSettings() {
        showingSettings = false
    }

    func refreshSettings() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
        canRecordScreen = CGPreflightScreenCaptureAccess()
        screenshotSettings += 1 // macOS's ⇧⌘5 can have changed them
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Open at login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    var captureFolderURL: URL { Screenshots.folder }

    func setCaptureFolder(_ folder: URL) {
        Screenshots.folder = folder
        screenshotSettings += 1
    }

    func setCaptureFormat(_ format: ScreenshotFormat) {
        Screenshots.format = format
        screenshotSettings += 1
    }

    func openScreenRecordingSettings() {
        closePanel()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Where macOS saves screenshots and in which format: the settings of ⇧⌘5 › Options, which Kanif
/// shares rather than keeping its own. The thumbnail saves there, whoever took the picture.
enum Screenshots {
    private static let domain = "com.apple.screencapture" as CFString

    private static func read(_ key: String) -> String? {
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key as CFString, domain) as? String
    }

    private static func write(_ key: String, _ value: String) {
        CFPreferencesSetAppValue(key as CFString, value as CFString, domain)
        CFPreferencesAppSynchronize(domain)
    }

    /// The Desktop unless chosen otherwise.
    static var folder: URL {
        get {
            let raw = read("location") ?? ""
            let path = (raw.isEmpty ? "~/Desktop" : raw) as NSString
            return URL(fileURLWithPath: path.expandingTildeInPath, isDirectory: true)
        }
        set { write("location", (newValue.path as NSString).abbreviatingWithTildeInPath) }
    }

    static var format: ScreenshotFormat {
        get { read("type").flatMap { ScreenshotFormat(rawValue: $0.lowercased()) } ?? .png }
        set { write("type", newValue.rawValue) }
    }
}

/// The raw values are macOS's own (`screencapture -t`).
enum ScreenshotFormat: String, CaseIterable {
    case png, jpg, heic, tiff

    var title: String { self == .jpg ? "JPEG" : rawValue.uppercased() }

    var type: UTType {
        switch self {
        case .png: .png
        case .jpg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        }
    }
}
