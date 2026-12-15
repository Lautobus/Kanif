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

    /// In the capture's row.
    var short: String { self == .ask ? "Ask" : title }

    /// nil: ask.
    var result: CaptureResult? { CaptureResult(rawValue: rawValue) }
}

@MainActor
final class ToolboxModel: ObservableObject {
    @Published var banner: Banner?
    /// Stay Awake is on (see setAwake).
    @Published private(set) var keepAwake = false
    /// When it turns itself off; nil: never.
    @Published private(set) var awakeUntil: Date?
    /// How long it stays on once switched on, in minutes; nil: until switched off.
    @Published private(set) var awakeMinutes: Int?
    /// It keeps the Mac awake, but lets the display sleep.
    @Published private(set) var awakeDisplaySleeps: Bool
    private var awakeEnd: Timer?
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
    /// Every tool in the Custom order, switched off or not, so one switched back on finds its place
    /// again, and the separators between them. Empty: Kanif's order (see customItems).
    @Published private(set) var customOrder: [String]
    /// The panel shows Kanif's settings instead of the tools (the gear, ⌘,); the gear again or Esc brings them back.
    @Published private(set) var showingSettings = false
    @Published var settingsPage: SettingsPage = .general {
        didSet { if settingsPage != oldValue { selectedLines = [] } }
    }
    /// The lines selected in Settings › Tools (Custom), as in the Finder: a click, ⌘ or ⇧. They move
    /// together; ⌘A takes them all, Delete removes the separators among them. Nothing is selected
    /// as the panel opens.
    @Published var selectedLines: Set<String> = []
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

    /// What the tool apps have at work, by tool id (see ToolWork).
    @Published private(set) var work: [String: ToolWork] = [:]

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
        static let awakeMinutes = "stayAwake.minutes"
        static let awakeDisplaySleeps = "stayAwake.displaySleeps"
        static func after(_ target: CaptureTarget) -> String { "afterSelecting.\(target.rawValue)" }
    }

    init() {
        let defaults = UserDefaults.standard
        showClicks = defaults.bool(forKey: Keys.showClicks)
        menuBarDrop = defaults.bool(forKey: Keys.menuBarDrop)
        afterSelecting = Dictionary(uniqueKeysWithValues: CaptureTarget.allCases.map { target in
            (target, defaults.string(forKey: Keys.after(target)).flatMap(AfterSelecting.init(rawValue:)) ?? .ask)
        })
        awakeMinutes = (defaults.object(forKey: Keys.awakeMinutes) as? Int).flatMap { $0 > 0 ? $0 : nil }
        awakeDisplaySleeps = defaults.bool(forKey: Keys.awakeDisplaySleeps)
        disabledIDs = Set(defaults.stringArray(forKey: Keys.disabledTools) ?? [])
        toolOrder = defaults.string(forKey: Keys.toolOrder).flatMap(ToolOrder.init(rawValue:)) ?? .standard
        customOrder = defaults.stringArray(forKey: Keys.customOrder) ?? []
    }

    // MARK: Panel

    /// Each opening shows the tools, unless it was asked for the settings (⌘, from a Kanif window).
    func panelWillOpen(settings: Bool = false) {
        banner = nil
        openings += 1
        selectedLines = []
        swapAnimated = false
        showingSettings = settings
        refreshSettings()
        Task { hiddenFilesVisible = await SystemTools.hiddenFilesVisible() }
    }

    /// The panel has shown its first page: changes from now on are animated.
    func panelDidOpen() { swapAnimated = true }

    // MARK: Which tools, in which order (Settings › Tools)

    /// The panel's list, part by part, a hairline between two parts: in the Default order, the groups
    /// that still have a tool switched on; in the Custom order, what lies between its separators. A
    /// part without a tool switched on goes with its line: never a line at the top or the bottom, nor
    /// two in a row.
    var panelSections: [[Tool]] {
        switch toolOrder {
        case .standard:
            return ToolGroup.allCases
                .map { group in tools.filter { $0.group == group && isEnabled($0) } }
                .filter { !$0.isEmpty }
        case .custom:
            var parts: [[Tool]] = [[]]
            for id in customItems {
                if Self.isSeparator(id) {
                    parts.append([])
                } else if let tool = tool(id), isEnabled(tool) {
                    parts[parts.count - 1].append(tool)
                }
            }
            return parts.filter { !$0.isEmpty }
        }
    }

    /// The whole list, from top to bottom, as the arrow keys go through it.
    var panelTools: [Tool] { panelSections.flatMap { $0 } }

    func tool(_ id: String) -> Tool? { tools.first { $0.id == id } }

    /// A separator of the Custom order: a line of Settings › Tools, a hairline in the panel. Stored
    /// among the tools' ids as `separator-1`, `separator-2`…
    static func isSeparator(_ id: String) -> Bool { id.hasPrefix(separatorPrefix) }
    private static let separatorPrefix = "separator-"

    /// Kanif's order as the Custom one starts from it: the tools in their groups, a separator
    /// between two groups.
    var kanifItems: [String] {
        var items: [String] = []
        for (index, group) in ToolGroup.allCases.enumerated() {
            let ids = tools.filter { $0.group == group }.map(\.id)
            guard !ids.isEmpty else { continue }
            if !items.isEmpty { items.append(Self.separatorPrefix + String(index)) }
            items += ids
        }
        return items
    }

    /// The Custom order, its separators included, as Settings › Tools shows it: the saved one (a tool
    /// it doesn't know yet comes last), or Kanif's while none is saved.
    var customItems: [String] {
        guard !customOrder.isEmpty else { return kanifItems }
        var seen = Set<String>()
        let known = customOrder.filter { id in
            (Self.isSeparator(id) || tool(id) != nil) && seen.insert(id).inserted
        }
        return known + tools.map(\.id).filter { !seen.contains($0) }
    }

    /// The Custom order is Kanif's own, separators in the same places: nothing to reset.
    var customIsKanifOrder: Bool {
        func shape(_ items: [String]) -> [String] { items.map { Self.isSeparator($0) ? "|" : $0 } }
        return shape(customItems) == shape(kanifItems)
    }

    /// Back to Kanif's order and its separators in the Custom list. The switches stay as they are.
    func resetCustomOrder() {
        customOrder = []
        UserDefaults.standard.removeObject(forKey: Keys.customOrder)
    }

    /// A new separator, at the bottom of the Custom list, to drag to its place. Its id, to show it.
    @discardableResult
    func addSeparator() -> String {
        let items = customItems
        let last = items.compactMap { id in Self.isSeparator(id) ? Int(id.dropFirst(Self.separatorPrefix.count)) : nil }.max() ?? 0
        let id = Self.separatorPrefix + String(last + 1)
        saveCustomOrder(items + [id])
        return id
    }

    func removeSeparator(_ id: String) {
        guard Self.isSeparator(id) else { return }
        saveCustomOrder(customItems.filter { $0 != id })
    }

    private func saveCustomOrder(_ ids: [String]) {
        customOrder = ids
        UserDefaults.standard.set(ids, forKey: Keys.customOrder)
    }

    func isEnabled(_ tool: Tool) -> Bool { !disabledIDs.contains(tool.id) }

    func isEnabled(id: String) -> Bool { !disabledIDs.contains(id) }

    /// Switched off, a tool leaves the panel. Stay Awake stops first: nothing would be left to stop it.
    func setEnabled(_ tool: Tool, _ on: Bool) {
        if !on, tool.id == "awake", keepAwake { setAwake(false) }
        if on { disabledIDs.remove(tool.id) } else { disabledIDs.insert(tool.id) }
        UserDefaults.standard.set(disabledIDs.sorted(), forKey: Keys.disabledTools)
    }

    func setToolOrder(_ order: ToolOrder) {
        selectedLines = []
        toolOrder = order
        UserDefaults.standard.set(order.rawValue, forKey: Keys.toolOrder)
    }

    /// Lines of the Custom list put elsewhere together, dragged or by VoiceOver, in their order:
    /// `index` is where they go among the others.
    func place(_ moved: [String], at index: Int) {
        let items = customItems
        let rest = items.filter { !moved.contains($0) }
        let at = min(max(index, 0), rest.count)
        let ids = Array(rest[..<at]) + moved.filter { items.contains($0) } + Array(rest[at...])
        guard ids != items else { return }
        saveCustomOrder(ids)
    }

    /// The Custom list is on screen, the only place where lines are selected.
    private var customListShows: Bool { showingSettings && settingsPage == .tools && toolOrder == .custom }

    /// ⌘A in Settings › Tools (Custom).
    func selectAllLines() {
        guard customListShows else { return }
        selectedLines = Set(customItems)
    }

    /// Delete in Settings › Tools (Custom): the separators selected go; a tool can only be switched off.
    func removeSelectedSeparators() {
        guard customListShows else { return }
        let gone = selectedLines.filter(Self.isSeparator)
        guard !gone.isEmpty else { return }
        saveCustomOrder(customItems.filter { !gone.contains($0) })
        selectedLines.subtract(gone)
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

    // MARK: The tool apps at work

    func setWork(_ work: ToolWork, of id: String) {
        let said = work.text == nil ? nil : work
        if self.work[id] != said { self.work[id] = said }
    }

    // MARK: Stay Awake

    /// On, it lasts the time chosen last, then turns itself off.
    func setAwake(_ on: Bool) {
        awakeEnd?.invalidate()
        awakeEnd = nil
        keepAwake = SystemTools.setKeepAwake(on, displaySleeps: awakeDisplaySleeps)
        awakeUntil = keepAwake ? awakeMinutes.map { Date().addingTimeInterval(Double($0) * 60) } : nil
        guard let awakeUntil else { return }
        // At that time of day: a Mac put to sleep by hand turns it off as it wakes, if it is past.
        let end = Timer(fire: awakeUntil, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.setAwake(false) }
        }
        RunLoop.main.add(end, forMode: .common)
        awakeEnd = end
    }

    /// From its menu: counted from now.
    func setAwakeMinutes(_ minutes: Int?) {
        awakeMinutes = minutes
        UserDefaults.standard.set(minutes ?? 0, forKey: Keys.awakeMinutes)
        if keepAwake { setAwake(true) }
    }

    /// The time left doesn't change.
    func setAwakeDisplaySleeps(_ on: Bool) {
        awakeDisplaySleeps = on
        UserDefaults.standard.set(on, forKey: Keys.awakeDisplaySleeps)
        if keepAwake { keepAwake = SystemTools.setKeepAwake(true, displaySleeps: on) }
    }

    static let awakeTimes: [(minutes: Int?, title: String)] =
        [(30, "30 minutes"), (60, "1 hour"), (120, "2 hours"), (240, "4 hours"), (nil, "Until I turn it off")]

    /// What is left: 2:00, 0:42, and ∞ until switched off. The minute under way counts whole.
    func awakeLeft(at now: Date = .now) -> String {
        guard let awakeUntil else { return "∞" }
        let minutes = max(Int((awakeUntil.timeIntervalSince(now) / 60).rounded(.up)), 0)
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// The menu of the time left.
    var awakeLines: [MenuLine] {
        Self.awakeTimes.map { time in
            .choice(time.title, chosen: awakeMinutes == time.minutes) { [weak self] in self?.setAwakeMinutes(time.minutes) }
        } + [.divider, .toggle("Let the display sleep", on: awakeDisplaySleeps) { [weak self] in
            self.map { $0.setAwakeDisplaySleeps(!$0.awakeDisplaySleeps) }
        }]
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

    /// Esc in the settings: a selection goes first, as in the Finder; then back to the tools.
    func escapeSettings() {
        if !selectedLines.isEmpty { selectedLines = [] } else { closeSettings() }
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
