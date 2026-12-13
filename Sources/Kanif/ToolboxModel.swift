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
        case .screen: "Entire screen"
        }
    }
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
    /// The tools further down the panel's list, by id: a scroll away, never gone.
    @Published private(set) var secondaryIDs: Set<String>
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
    var closePanel: () -> Void = {}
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
        static let secondaryTools = "secondaryTools"
        static func after(_ target: CaptureTarget) -> String { "afterSelecting.\(target.rawValue)" }
        /// Kanif 2.5's hidden tools: read once (see ToolCatalog.secondary), never written again.
        static let hiddenBefore = "hiddenTools"
    }

    init() {
        let defaults = UserDefaults.standard
        showClicks = defaults.bool(forKey: Keys.showClicks)
        menuBarDrop = defaults.bool(forKey: Keys.menuBarDrop)
        afterSelecting = Dictionary(uniqueKeysWithValues: CaptureTarget.allCases.map { target in
            (target, defaults.string(forKey: Keys.after(target)).flatMap(AfterSelecting.init(rawValue:)) ?? .ask)
        })
        // Only ids of tools that still exist.
        secondaryIDs = (defaults.stringArray(forKey: Keys.secondaryTools).map(Set.init)
            ?? ToolCatalog.secondary(hiddenBefore: Set(defaults.stringArray(forKey: Keys.hiddenBefore) ?? [])))
            .intersection(ToolCatalog.all.map(\.id))
    }

    // MARK: Panel

    func panelWillOpen() {
        banner = nil
        openings += 1
        refreshSettings()
        Task { hiddenFilesVisible = await SystemTools.hiddenFilesVisible() }
    }

    /// The tools always visible, group by group (the groups that still have one).
    var mainGroups: [[Tool]] {
        ToolGroup.allCases
            .map { group in tools.filter { $0.group == group && !secondaryIDs.contains($0.id) } }
            .filter { !$0.isEmpty }
    }

    /// The ones further down, in the catalogue's order.
    var moreTools: [Tool] { tools.filter { secondaryIDs.contains($0.id) } }

    /// The whole list, from top to bottom.
    var panelTools: [Tool] { mainGroups.flatMap { $0 } + moreTools }

    func isSecondary(_ tool: Tool) -> Bool { secondaryIDs.contains(tool.id) }

    func setSecondary(_ tool: Tool, _ secondary: Bool) {
        if secondary { secondaryIDs.insert(tool.id) } else { secondaryIDs.remove(tool.id) }
        UserDefaults.standard.set(secondaryIDs.sorted(), forKey: Keys.secondaryTools)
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

    func openSettings(_ page: SettingsPage = .general) {
        closePanel()
        SettingsWindow.shared.open(self, page)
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
