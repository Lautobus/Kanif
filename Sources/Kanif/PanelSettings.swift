import AppKit
import SwiftUI

enum SettingsPage: String, CaseIterable {
    case general, capture, tools
    var title: String { rawValue.capitalized }
}

/// Kanif's settings, in the panel: the gear (or ⌘,) fades the tools out, the panel takes the
/// settings' size, and they fade in (see PageSwap); the gear again, which stays in its place and
/// shows it is on, or Esc, brings the tools back the same way. Wider than the tools, so that each setting holds on one line. Each tool keeps its own
/// settings in its window.
struct PanelSettings: View {
    @ObservedObject var model: ToolboxModel

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Settings") {
                SymbolButton(symbol: "gearshape", help: "Back to the tools (Esc)", selected: true) { model.closeSettings() }
            }
            SegmentTabs(tabs: SettingsPage.allCases, selection: model.settingsPage, title: \.title) { model.settingsPage = $0 }
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.top, KanifUI.Space.m)
                .padding(.bottom, KanifUI.Space.m)
            PageSwap(showing: model.settingsPage, pages: SettingsPage.allCases, animated: model.swapAnimated) { page in
                switch page {
                case .general: GeneralSettings(model: model)
                case .capture: CaptureSettings(model: model)
                case .tools: ToolChoices(model: model)
                }
            }
        }
        .padding(.bottom, KanifUI.Space.s)
        .frame(width: KanifUI.Width.settings)
        // Esc wherever the keyboard is: on a tab, a switch, a menu that just closed.
        .onExitCommand { model.closeSettings() }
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
            HStack(spacing: KanifUI.Space.m) {
                Image(systemName: symbol).font(.system(size: KanifUI.Glyph.regular, weight: .light)).frame(width: 20)
                Text(title).font(.system(size: KanifUI.Size.body)).lineLimit(1).layoutPriority(1)
                Spacer(minLength: KanifUI.Space.s)
                if let value { Text(value).font(.system(size: KanifUI.Size.body)).foregroundStyle(KanifUI.secondaryColor).fixedSize() }
                Image(systemName: "chevron.right").font(.system(size: KanifUI.Glyph.tiny, weight: .medium)).foregroundStyle(KanifUI.secondaryColor)
            }
            .padding(.horizontal, KanifUI.Space.margin)
            .frame(height: KanifUI.Space.row)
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
            HStack(spacing: KanifUI.Space.s) {
                VStack(alignment: .leading, spacing: KanifUI.Space.xxs) {
                    Text("Kanif  \(KanifVersion.current)").font(.system(size: KanifUI.Size.secondary, weight: .medium))
                    if let updates = model.updates { LastCheck(updates: updates) }
                }
                .foregroundStyle(KanifUI.secondaryColor)
                Spacer(minLength: KanifUI.Space.s)
                if let updates = model.updates {
                    Button("Check Now") { updates.checkNow() }.buttonStyle(KanifButtonStyle(prominent: false))
                }
                Button("Quit Kanif") { AppDelegate.quit() }.buttonStyle(KanifButtonStyle(prominent: false))
            }
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.top, KanifUI.Space.xs)
            .padding(.bottom, KanifUI.Space.l)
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

    var body: some View { Text(text).font(.system(size: KanifUI.Size.secondary)) }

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
                .padding(.bottom, KanifUI.Space.s)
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
        // The panel would close as soon as the folder chooser takes the focus.
        model.keepPanelOpen(true)
        defer { model.keepPanelOpen(false) }
        if panel.runModal() == .OK, let url = panel.url { model.setCaptureFolder(url) }
    }
}

// MARK: - Tools

/// Which tools the panel shows, and in which order. Each tool has its switch: off, it leaves the
/// panel (and takes no dropped file), and its name here turns gray. The order is Kanif's, in groups, or the Custom one, set with
/// the arrows on each line: ⤒ ↑ ↓ ⤓. A moved line slides to its place and stays tinted a moment,
/// since the pointer stays where it was. The list scrolls past eight lines and a half.
private struct ToolChoices: View {
    @ObservedObject var model: ToolboxModel
    /// The line just moved, tinted until it fades.
    @State private var moved: String?

    var body: some View {
        VStack(spacing: 0) {
            SettingRow("Order", detail: model.toolOrder == .standard ? "Kanif's, in groups." : nil) {
                SegmentTabs(tabs: ToolOrder.allCases, selection: model.toolOrder, title: \.title) { order in
                    withAnimation(KanifUI.moderate) { model.setToolOrder(order) }
                }
                .frame(width: 168)
            }
            if model.toolOrder == .custom {
                // Reset only when there is something to reset: the order differs from Kanif's.
                HStack(spacing: KanifUI.Space.s) {
                    Text("Yours, set with the arrows, without groups.")
                        .font(.system(size: KanifUI.Size.secondary))
                        .foregroundStyle(KanifUI.secondaryColor)
                    Spacer(minLength: KanifUI.Space.s)
                    if !model.customIsKanifOrder {
                        Button("Reset") { withAnimation(KanifUI.slow) { model.resetCustomOrder() } }
                            .buttonStyle(KanifButtonStyle(prominent: false))
                            .help("Back to Kanif's order. The switches stay as they are.")
                    }
                }
                .frame(minHeight: 26)
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.bottom, KanifUI.Space.s)
            }
            RowDivider()
            ScrollViewReader { proxy in
                CappedScroll(maxHeight: KanifUI.Space.row * 8.5) {
                    VStack(spacing: 0) {
                        switch model.toolOrder {
                        case .standard:
                            let groups = ToolGroup.allCases.map { group in model.tools.filter { $0.group == group } }
                            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                                if index > 0 { RowDivider() }
                                ForEach(group) { line($0, movable: false, proxy) }
                            }
                        case .custom:
                            ForEach(model.orderedTools) { line($0, movable: true, proxy) }
                        }
                    }
                    .padding(.bottom, KanifUI.Space.s)
                }
            }
        }
    }

    private func line(_ tool: Tool, movable: Bool, _ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: KanifUI.Space.s) {
            // Switched off: the name turns gray, readable, so the list says at a glance what the panel holds.
            Text(tool.shortName).font(.system(size: KanifUI.Size.body)).lineLimit(1)
                .foregroundStyle(model.isEnabled(tool) ? KanifUI.inkColor : KanifUI.secondaryColor)
                .animation(KanifUI.moderate, value: model.isEnabled(tool))
            Spacer(minLength: KanifUI.Space.s)
            if movable {
                HStack(spacing: KanifUI.Space.xxs) {
                    ForEach(ToolboxModel.Move.allCases, id: \.self) { move in
                        if model.canMove(tool, move) {
                            SymbolButton(symbol: move.symbol, help: "\(move.title): \(tool.shortName)", size: KanifUI.Glyph.small) {
                                self.move(tool, move, proxy)
                            }
                        } else {
                            // Nothing above the first or below the last: the place stays, the columns too.
                            Color.clear.frame(width: 24, height: 24)
                        }
                    }
                }
            }
            Toggle(tool.shortName, isOn: Binding(get: { model.isEnabled(tool) }, set: { model.setEnabled(tool, $0) }))
                .kanifSwitch()
        }
        .padding(.horizontal, KanifUI.Space.m)
        .frame(height: KanifUI.Space.row)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(moved == tool.id ? KanifUI.hoverColor : .clear))
        .padding(.horizontal, KanifUI.Space.margin - KanifUI.Space.m)
        .id(tool.id)
    }

    private func move(_ tool: Tool, _ move: ToolboxModel.Move, _ proxy: ScrollViewProxy) {
        withAnimation(KanifUI.slow) {
            model.move(tool, move)
            moved = tool.id
            proxy.scrollTo(tool.id)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            withAnimation(.easeOut(duration: 0.4)) { if moved == tool.id { moved = nil } }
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
                .padding(.top, KanifUI.Space.m)
                .padding(.bottom, KanifUI.Space.xs)
            ForEach(tools, id: \.0) { id, takes in
                HStack(spacing: KanifUI.Space.m) {
                    if let tile = ToolTiles.all[id] {
                        ToolIcon(spec: tile.icon, color: tile.color).scaleEffect(36 / 48).frame(width: 36, height: 36)
                    }
                    VStack(alignment: .leading, spacing: KanifUI.Space.xxs) {
                        Text(ToolApps.names[id] ?? id).font(.system(size: KanifUI.Size.body, weight: .medium))
                        Text(takes).font(.system(size: KanifUI.Size.secondary)).foregroundStyle(KanifUI.secondaryColor)
                    }
                    Spacer(minLength: KanifUI.Space.s)
                    Button("Open") { ToolApps.launch(id, from: model) }
                        .buttonStyle(KanifButtonStyle(prominent: false, minWidth: 64))
                }
                .padding(.horizontal, KanifUI.Space.margin)
                .frame(height: 56)
                RowDivider(spacing: 0)
            }
            (Text("Control-click its icon in the Dock, then choose ") + Text("Options → Keep in Dock.").fontWeight(.semibold).foregroundStyle(KanifUI.inkColor)
                + Text(" Drop files on it, even when it is closed."))
                .font(.system(size: KanifUI.Size.secondary))
                .foregroundStyle(KanifUI.secondaryColor)
                .lineSpacing(KanifUI.Space.line)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.top, KanifUI.Space.m)
                .padding(.bottom, KanifUI.Space.l)
        }
        .frame(width: KanifUI.Width.dock)
        .kanifInk()
    }
}
