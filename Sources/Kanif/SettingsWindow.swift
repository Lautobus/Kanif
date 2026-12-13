import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case general, capture, tools
    var title: String { rawValue.capitalized }
}

/// Kanif's settings, in a window of their own: the panel closes as soon as something else has the
/// focus. The gear of the panel or Kanif › Settings… (⌘,) opens it. Each tool keeps its settings in
/// its own window.
@MainActor
final class SettingsWindow: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = SettingsWindow()

    @Published var page: SettingsPage = .general
    private(set) var window: NSWindow?
    private weak var model: ToolboxModel?

    func open(_ model: ToolboxModel, _ page: SettingsPage) {
        let window = prepare(model, page)
        KanifWindows.shared.show(window, returningTo: model.previousApp)
    }

    /// The window, made or ready again, without showing it.
    func prepare(_ model: ToolboxModel, _ page: SettingsPage) -> NSWindow {
        self.model = model
        self.page = page
        model.refreshSettings()
        if let window { return window }
        let made = KanifWindows.make("Settings", width: KanifUI.Width.settings, content: SettingsView(model: model, settings: self))
        KanifWindows.place(made, "settings.topLeft")
        made.delegate = self
        window = made
        return made
    }

    /// Back from System Settings, or from ⇧⌘5's options: what they changed.
    func windowDidBecomeKey(_ notification: Notification) { model?.refreshSettings() }

    func windowDidMove(_ notification: Notification) {
        if let window { KanifWindows.remember(window, "settings.topLeft") }
    }

    func windowWillClose(_ notification: Notification) {
        if let window { KanifWindows.shared.closed(window) }
    }
}

private struct SettingsView: View {
    @ObservedObject var model: ToolboxModel
    @ObservedObject var settings: SettingsWindow

    var body: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            SegmentTabs(tabs: SettingsPage.allCases, selection: settings.page, title: \.title) { settings.page = $0 }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 12)
            PageSwap(showing: settings.page, pages: SettingsPage.allCases) { page in
                switch page {
                case .general: GeneralSettings(model: model)
                case .capture: CaptureSettings(model: model)
                case .tools: ToolSwitches(model: model)
                }
            }
        }
        .frame(width: KanifUI.Width.settings)
        .kanifInk()
    }
}

/// Kanif's version, as its Info.plist says it.
enum KanifVersion {
    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }
}

/// A row that leads somewhere else: a window of Kanif, or System Settings.
private struct LinkRow: View {
    let title: String
    let symbol: String
    var value: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol).font(.system(size: 14, weight: .light)).frame(width: 17)
                Text(title).font(.system(size: 13)).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 8)
                if let value { Text(value).font(.system(size: 12, weight: .medium)).foregroundStyle(KanifUI.secondaryColor) }
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium)).foregroundStyle(KanifUI.secondaryColor)
            }
            .padding(.horizontal, KanifUI.margin)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @ObservedObject var model: ToolboxModel
    @State private var theme = KanifTheme.current

    var body: some View {
        VStack(spacing: 0) {
            SettingSection("Startup")
            SwitchRow("Open at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            LinkRow(title: "Tools in Dock…", symbol: "dock.rectangle") { DockWindow.shared.open(model) }
            SwitchRow("Drop files on the menu bar icon",
                      detail: "Videos and images convert, links download.", isOn: $model.menuBarDrop)
            if let updates = model.updates { UpdateSwitch(updates: updates) }
            RowDivider()
            SettingSection("Appearance")
            SettingRow("Theme") {
                ValuePicker("Theme", selection: $theme, options: KanifTheme.allCases, title: \.title)
            }
            .onChange(of: theme) { _, new in KanifTheme.set(new) }
            RowDivider()
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Kanif  \(KanifVersion.current)").font(.system(size: 12, weight: .medium))
                    if let updates = model.updates { LastCheck(updates: updates) }
                }
                .foregroundStyle(KanifUI.secondaryColor)
                Spacer(minLength: 8)
                if let updates = model.updates {
                    Button("Check Now") { updates.checkNow() }.buttonStyle(KanifButtonStyle(prominent: false))
                }
                Button("Quit Kanif") { AppDelegate.quit() }.buttonStyle(KanifButtonStyle(prominent: false))
            }
            .padding(.horizontal, KanifUI.margin)
            .padding(.top, 5)
            .padding(.bottom, 16)
        }
    }
}

private struct UpdateSwitch: View {
    @ObservedObject var updates: Updates

    var body: some View {
        SwitchRow("Check for updates automatically",
                  detail: "Once a day. Nothing installs without your click.",
                  isOn: Binding(get: { updates.automaticChecks }, set: { updates.automaticChecks = $0 }))
    }
}

private struct LastCheck: View {
    @ObservedObject var updates: Updates

    var body: some View { Text(text).font(.system(size: 12)) }

    private var text: String {
        guard let date = updates.lastCheck else { return "Not checked yet" }
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "Checked today at \(time)" }
        if calendar.isDateInYesterday(date) { return "Checked yesterday at \(time)" }
        return "Checked \(date.formatted(date: .abbreviated, time: .omitted))"
    }
}

// MARK: - Capture

private struct CaptureSettings: View {
    @ObservedObject var model: ToolboxModel

    var body: some View {
        VStack(spacing: 0) {
            SettingSection("After selecting")
            ForEach(CaptureTarget.allCases, id: \.self) { target in
                SettingRow(target.title) {
                    ValuePicker(target.title, selection: Binding(
                        get: { model.afterSelecting[target] ?? .ask },
                        set: { model.setAfterSelecting(target, $0) }
                    ), options: AfterSelecting.allCases, title: \.title)
                }
            }
            RowDivider()
            SettingRow("Save location") { FolderMenu(model: model) }
            SettingRow("Image format", detail: "Both are shared with macOS's ⇧⌘3 and ⇧⌘4.") {
                ValuePicker("Image format", selection: Binding(get: { Screenshots.format }, set: { model.setCaptureFormat($0) }),
                            options: ScreenshotFormat.allCases, title: \.title)
            }
            SwitchRow("Show clicks in recordings", isOn: $model.showClicks)
            RowDivider()
            LinkRow(title: "Screen Recording permission", symbol: "lock",
                    value: model.canRecordScreen ? "Allowed" : "Not allowed") { model.openScreenRecordingSettings() }
                .padding(.bottom, 10)
        }
    }
}

/// Where screenshots go: the usual folders, another one, or a look at it in the Finder.
private struct FolderMenu: View {
    @ObservedObject var model: ToolboxModel

    private var usual: [URL] {
        [FileManager.SearchPathDirectory.desktopDirectory, .documentDirectory, .downloadsDirectory]
            .compactMap { FileManager.default.urls(for: $0, in: .userDomainMask).first }
    }

    var body: some View {
        let current = model.captureFolderURL
        let folders = usual.contains { same($0, current) } ? usual : usual + [current]
        Menu {
            ForEach(folders, id: \.path) { folder in
                Toggle(isOn: Binding(get: { same(folder, current) }, set: { if $0 { model.setCaptureFolder(folder) } })) {
                    Text(name(folder))
                }
            }
            Button("Other…", action: choose)
            Divider()
            Button("Show in Finder") { NSWorkspace.shared.open(current) }
        } label: {
            ValueLabel(text: name(current))
        }
        .kanifMenu()
        .accessibilityLabel("Save location")
        .accessibilityValue(name(current))
    }

    private func name(_ folder: URL) -> String { FileManager.default.displayName(atPath: folder.path) }
    private func same(_ a: URL, _ b: URL) -> Bool { a.standardizedFileURL.path == b.standardizedFileURL.path }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.directoryURL = model.captureFolderURL
        if panel.runModal() == .OK, let url = panel.url { model.setCaptureFolder(url) }
    }
}

// MARK: - Tools

/// One switch per tool: always visible, or further down the panel's list. The tools have the same room as the other
/// settings and scroll under their title: the catalogue can grow without the window growing.
private struct ToolSwitches: View {
    @ObservedObject var model: ToolboxModel

    var body: some View {
        VStack(spacing: 0) {
            SettingSection("Always visible")
            CappedScroll(maxHeight: 272) { // eight tools and a half: the cut one says there are more
                VStack(spacing: 0) {
                    ForEach(model.tools) { tool in
                        SwitchRow(tool.shortName, isOn: Binding(get: { !model.isSecondary(tool) }, set: { model.setSecondary(tool, !$0) }))
                    }
                }
            }
            KanifUI.lineColor.frame(height: 1)
            Text("The others are further down the list: scroll.")
                .font(.system(size: 12))
                .foregroundStyle(KanifUI.secondaryColor)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, KanifUI.margin)
                .frame(height: 40)
        }
    }
}

// MARK: - Tools in Dock

/// Which tools can stay in the Dock, what each takes when something is dropped on its icon, and
/// how to keep it there (only macOS can do that).
@MainActor
final class DockWindow: NSObject, NSWindowDelegate {
    static let shared = DockWindow()
    private(set) var window: NSWindow?

    func open(_ model: ToolboxModel) { KanifWindows.shared.show(prepare(model)) }

    func prepare(_ model: ToolboxModel) -> NSWindow {
        if let window { return window }
        let made = KanifWindows.make("Tools in Dock", width: KanifUI.Width.dock, content: DockView(model: model))
        KanifWindows.place(made, "dock.topLeft")
        made.delegate = self
        window = made
        return made
    }

    func windowDidMove(_ notification: Notification) {
        if let window { KanifWindows.remember(window, "dock.topLeft") }
    }

    func windowWillClose(_ notification: Notification) {
        if let window { KanifWindows.shared.closed(window) }
    }
}

private struct DockView: View {
    let model: ToolboxModel
    private let tools = [("download-video", "Video links"), ("convert-video", "Video files"), ("convert-image", "Image files")]

    var body: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            SettingSection("Open a tool to keep it in the Dock")
                .padding(.top, 12)
                .padding(.bottom, 4)
            ForEach(tools, id: \.0) { id, takes in
                HStack(spacing: 14) {
                    if let tile = ToolTiles.all[id] {
                        ToolIcon(spec: tile.icon, color: tile.color).scaleEffect(36 / 48).frame(width: 36, height: 36)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ToolApps.names[id] ?? id).font(.system(size: 14, weight: .medium))
                        Text(takes).font(.system(size: 12)).foregroundStyle(KanifUI.secondaryColor)
                    }
                    Spacer(minLength: 8)
                    Button("Open") { ToolApps.launch(id, from: model) }
                        .buttonStyle(KanifButtonStyle(prominent: false, minWidth: 64))
                }
                .padding(.horizontal, KanifUI.margin)
                .frame(height: 56)
                RowDivider(spacing: 0)
            }
            (Text("Control-click its icon in the Dock, then choose ") + Text("Options → Keep in Dock.").fontWeight(.semibold).foregroundStyle(KanifUI.inkColor)
                + Text(" Drop files on it, even when it is closed."))
                .font(.system(size: 12))
                .foregroundStyle(KanifUI.secondaryColor)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, KanifUI.margin)
                .padding(.top, 14)
                .padding(.bottom, 18)
        }
        .frame(width: KanifUI.Width.dock)
        .kanifInk()
    }
}
