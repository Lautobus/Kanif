import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The one window of the Media tools, read the same way from top to bottom in Convert Media and
// Download Media: the tabs (what you get), how things come in on the left and the tab's result
// on the right, then the drop zone or the list, then where the files go. Each row says what it
// makes and changes it with the menu of the tab's head (ResultMenu). A tool only gives its data
// (MediaToolModel): never a window of its own.

/// What a Media tool gives the shared window.
@MainActor
protocol MediaToolModel: ObservableObject {
    associatedtype Settings: View
    associatedtype Extras: View
    associatedtype Below: View

    var tool: MediaTool { get }
    var queue: MediaQueue { get }
    /// The tab on show; the value of the tool's row in the panel.
    var tab: MediaKind { get set }
    /// The settings show in the window's place (the gear, ⌘,).
    var showingSettings: Bool { get set }
    /// What a tab's new work makes: its head's value.
    func result(for tab: MediaKind) -> MediaResult
    func setResult(_ result: MediaResult, for tab: MediaKind)
    /// The format of the Sound tab, which "Sound only" makes too.
    var soundFormat: SoundFormat { get }

    /// The button on the left of the head, and a click on the empty zone: "Add files…", "Paste Link".
    var addTitle: String { get }
    func add(in tab: MediaKind)
    /// ⌘V (Edit › Paste).
    func paste(in tab: MediaKind)
    /// Something dropped on the window.
    var dropTypes: [UTType] { get }
    func take(_ providers: [NSItemProvider], in tab: MediaKind) -> Bool

    /// The empty zone of a tab: its pictogram, what to drop, and how else.
    var emptySymbol: String { get }
    func emptyTitle(_ tab: MediaKind) -> String
    func emptyMessage(_ tab: MediaKind) -> String
    @ViewBuilder func settings() -> Settings
    /// A row's own sizes, when its source says which (a video site's offer).
    func sizes(for job: MediaJob) -> [(Int, String)]?
    /// A row's own menus, after its result (a video's subtitles and audio).
    @ViewBuilder func extras(_ job: MediaJob) -> Extras
    /// Under a row (a sign-in it needs).
    @ViewBuilder func below(_ job: MediaJob) -> Below
}

extension MediaToolModel {
    func sizes(for job: MediaJob) -> [(Int, String)]? { nil }
}

struct MediaWindow<Model: MediaToolModel>: View {
    @ObservedObject var model: Model
    @ObservedObject var queue: MediaQueue
    /// The zone under the title, empty while the settings show (see BandStage).
    @State private var band = BandStage()
    @State private var targeted = false

    init(model: Model) {
        self.model = model
        queue = model.queue
    }

    var body: some View {
        VStack(spacing: 0) {
            HeadStrip(stage: band, lineBelow: false) { head }
            SettingsSwap(showing: model.showingSettings, band: $band) {
                model.settings()
                    .onExitCommand { model.showingSettings = false }
            } content: {
                content
            }
        }
        .frame(width: KanifUI.Width.media)
        .background(KanifUI.bodyColor)
        .kanifInk()
        .onDrop(of: model.dropTypes, isTargeted: $targeted) { model.take($0, in: model.tab) }
        // New work (dropped, pasted): back from the settings to the list.
        .onChange(of: queue.jobs.count) { old, new in if new > old { model.showingSettings = false } }
    }

    private var head: some View {
        VStack(spacing: KanifUI.Space.m) {
            SegmentTabs(tabs: MediaKind.allCases, selection: model.tab, title: \.title) { model.tab = $0 }
            HStack {
                Button(model.addTitle) { model.add(in: model.tab) }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                Spacer(minLength: KanifUI.Space.s)
                let result = model.result(for: model.tab)
                MenuValue(label: "Result", text: result.title(in: model.tab), help: result.hint) {
                    ResultMenu.lines(for: result, in: model.tab, of: model.tool, sound: model.soundFormat) {
                        model.setResult($0, for: model.tab)
                    }
                }
                .fixedSize()
            }
        }
    }

    private var content: some View {
        let tab = model.tab
        let jobs = queue.jobs(in: tab)
        return VStack(spacing: 0) {
            if jobs.isEmpty {
                // A click on the empty zone does what the button does.
                Button { model.add(in: tab) } label: {
                    DropZone(symbol: model.emptySymbol, title: model.emptyTitle(tab), message: model.emptyMessage(tab),
                             targeted: targeted, height: 200) { EmptyView() }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.bottom, KanifUI.Space.xs)
            } else {
                CappedScroll(maxHeight: 428) {
                    JobList(items: jobs) { MediaRow(job: $0, model: model) }
                }
                .padding(.bottom, KanifUI.Space.xs)
            }
            let folder = model.tool.folder
            FolderLine(text: jobs.isEmpty ? folder.name : counted(jobs.count, "item") + "  ·  " + folder.name,
                       folder: folder.url,
                       clearTitle: queue.hasFinishedJobs(in: tab) ? "Clear finished" : nil) { queue.clearFinished(in: tab) }
        }
        .overlay {
            if !jobs.isEmpty {
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                shape.strokeBorder(KanifUI.blueColor, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .background(shape.fill(KanifUI.blueColor.opacity(0.08)))
                    .padding(KanifUI.Space.s)
                    .opacity(targeted ? 1 : 0)
                    .allowsHitTesting(false)
                    .animation(KanifUI.moderate, value: targeted)
            }
        }
    }
}

/// One piece of work: its picture, its name, where it stands and its action on the right; under it,
/// what it makes (the menu of the tab's head) and the tool's own menus.
struct MediaRow<Model: MediaToolModel>: View {
    @ObservedObject var job: MediaJob
    let model: Model
    @State private var hovering = false
    /// What is under the title starts after the picture: 60 + 12.
    private static var indent: CGFloat { 60 + KanifUI.Space.m }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            model.below(job)
            if showsResult {
                HStack(spacing: KanifUI.Space.l) {
                    resultMenu
                    model.extras(job)
                }
                .padding(.leading, Self.indent)
                .padding(.bottom, KanifUI.Space.l)
                .transition(.opacity)
            }
        }
        .padding(.top, KanifUI.Space.xs)
        // Without its result under it (refused, or being looked at), room above the next row's line.
        .padding(.bottom, showsResult ? 0 : KanifUI.Space.s)
        .onHover { hovering = $0 }
        .animation(KanifUI.moderate, value: showsResult)
        .contextMenu {
            if let file = job.file {
                Button("Open") { NSWorkspace.shared.open(file) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                Divider()
            }
            if let original = job.original, FileManager.default.fileExists(atPath: original.path) {
                Button("Show Original in Finder") { NSWorkspace.shared.activateFileViewerSelecting([original]) }
            }
            if let link = job.link {
                Button("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link, forType: .string)
                }
            }
            if job.isActive {
                Button("Cancel") { model.queue.cancel(job) }
            } else {
                Button("Remove from List") { model.queue.remove(job) }
            }
        }
    }

    /// The result, once there is something to make: not for what was refused, nor while a link is
    /// being looked at.
    private var showsResult: Bool {
        guard job.showsResult else { return false }
        return job.state != .preparing
    }

    @ViewBuilder private var resultMenu: some View {
        let text = job.result.title(in: job.tab)
        if job.canChange {
            MenuValue(label: "Result", text: text, size: KanifUI.Size.secondary, edge: .leading, help: job.result.hint) {
                ResultMenu.lines(for: job.result, in: job.tab, of: model.tool, sound: model.soundFormat,
                                 sizes: model.sizes(for: job)) { job.change(to: $0) }
            }
            .fixedSize()
        } else {
            ValueLabel(text: text, size: KanifUI.Size.secondary, opens: false)
                .fixedSize()
                .help("The original is no longer there: this can't be made again.")
        }
    }

    private var cancel: some View {
        SymbolButton(symbol: "xmark.circle", help: "Cancel") { model.queue.cancel(job) }
    }

    /// Once it's over: the row leaves the list, the file stays. Only under the pointer, so that the
    /// row keeps one action in sight.
    private var remove: some View {
        SymbolButton(symbol: "xmark", help: "Remove from List", size: KanifUI.Glyph.small) { model.queue.remove(job) }
            .opacity(hovering ? 1 : 0)
            .animation(KanifUI.fast, value: hovering)
    }

    private var retry: some View {
        Button("Retry") { model.queue.retry(job) }.buttonStyle(KanifButtonStyle(prominent: false, minWidth: 58))
    }

    @ViewBuilder private var content: some View {
        switch job.state {
        case .preparing:
            row(job.detail, indeterminate: true) { cancel }
        case .waiting:
            row(job.detail.isEmpty ? "Waiting" : "Waiting · \(job.detail)", dimmed: true) { cancel }
        case .running, .updating:
            row(job.detail, progress: job.progress, indeterminate: job.progress == nil) { cancel }.help(job.detail)
        case .done(let file):
            row(job.note ?? job.doneText, tone: job.note == nil ? .done : .normal) {
                HStack(spacing: 0) {
                    remove
                    SymbolButton(symbol: "folder", help: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
            }
            .onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() }
        case .failed(let message):
            row(message, tone: .failed, dimmed: true) {
                HStack(spacing: KanifUI.Space.xs) {
                    remove
                    if job.canChange { retry }
                }
            }
        case .cancelled:
            row("Canceled", dimmed: true) {
                HStack(spacing: KanifUI.Space.xs) {
                    remove
                    if job.canChange { retry }
                }
            }
        }
    }

    private func row<Action: View>(_ status: String, tone: JobTone = .normal, progress: Double? = nil, indeterminate: Bool = false,
                                   dimmed: Bool = false, @ViewBuilder action: () -> Action) -> some View {
        JobRowView(title: job.title, status: status, tone: tone, progress: progress, indeterminate: indeterminate, dimmed: dimmed,
                   thumbnailSize: CGSize(width: 60, height: 40), titleWeight: .semibold) {
            picture
        } action: { action() }
    }

    @ViewBuilder private var picture: some View {
        let symbol = switch job.tab {
        case .video: "film"
        case .sound: "waveform"
        case .image: "photo"
        }
        switch job.picture {
        case .file(let url): FileThumbnail(url: url, symbol: symbol)
        case .web(let url): RemoteThumbnail(url: url)
        case .none: Image(systemName: symbol).foregroundStyle(KanifUI.secondaryColor)
        }
    }
}

/// Where a Media tool saves: its default (next to each original, Downloads), the folder chosen, or
/// another one. The same row in every tool's settings.
struct FolderSetting: View {
    let folder: MediaFolder
    @AppStorage private var path: String

    init(_ folder: MediaFolder) {
        self.folder = folder
        _path = AppStorage(wrappedValue: "", folder.key)
    }

    var body: some View {
        SettingRow("Save to") {
            let chosen = path.isEmpty ? nil : FileManager.default.displayName(atPath: path)
            MenuValue(label: "Save to", text: chosen ?? folder.defaultName,
                      help: path.isEmpty ? "" : (path as NSString).abbreviatingWithTildeInPath) {
                [.choice(folder.defaultName, chosen: path.isEmpty) { path = "" }]
                    + (chosen.map { [.choice($0, chosen: true) {}] } ?? [])
                    + [.action("Choose a Folder…", run: choose)]
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if let url = folder.url { panel.directoryURL = url }
        if panel.runModal() == .OK, let url = panel.url { path = url.path }
    }
}

/// A Media tool's window: one of Kanif's own, as the Color Picker (Kanif is in the Dock while it is
/// open). The tool's model owns it: its gear, its place, and what Kanif's menus ask of it while it
/// is in front: Paste (⌘V), Settings… (⌘,). Closing it while work is running asks first: the work
/// stops with it.
@MainActor
class MediaToolBase: NSObject, ObservableObject, NSWindowDelegate {
    let tool: MediaTool
    let queue: MediaQueue
    @Published var tab: MediaKind {
        willSet { objectWillChange.send() }
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: tabKey) }
    }
    @Published var showingSettings = false
    /// What each tab makes, kept in Kanif's preferences ("convert.result.video"…).
    @Published private var results: [MediaKind: MediaResult] {
        willSet { objectWillChange.send() }
    }
    let history: MediaHistory
    private(set) var window: NSWindow?
    private var gear: GearToolbar?
    private var tabKey: String { "media.\(tool.rawValue).tab" }
    private var placeKey: String { "media.\(tool.rawValue).topLeft" }
    private func resultKey(_ tab: MediaKind) -> String { "\(tool.preferences).result.\(tab.rawValue)" }

    /// `restore`: a job of the kept list, as the tool writes them (nil once it has nothing to show).
    init(tool: MediaTool, parallel: Int, restore: (Data, MediaHistory) -> MediaJob?) {
        self.tool = tool
        queue = MediaQueue(tool: tool, parallel: parallel)
        history = MediaHistory(tool)
        tab = MediaTab.developerTab
            ?? UserDefaults.standard.string(forKey: "media.\(tool.rawValue).tab").flatMap(MediaKind.init(rawValue:)) ?? .video
        results = Dictionary(uniqueKeysWithValues: MediaKind.allCases.map { tab in
            let saved = UserDefaults.standard.data(forKey: "\(tool.preferences).result.\(tab.rawValue)")
                .flatMap { try? JSONDecoder().decode(MediaResult.self, from: $0) }
            return (tab, saved ?? tool.defaultResults[tab]!)
        })
        super.init()
        let history = history
        queue.save = { jobs in history.save(jobs.compactMap(\.entry)) }
        queue.show(history.load().compactMap { restore($0, history) })
    }

    // MARK: Results

    func result(for tab: MediaKind) -> MediaResult {
        let saved = results[tab] ?? tool.defaultResults[tab]!
        // "Sound only" makes the Sound tab's format, whichever it is now.
        if tab == .video, case .sound = saved { return .sound(soundFormat) }
        return saved
    }

    func setResult(_ result: MediaResult, for tab: MediaKind) {
        results[tab] = result
        UserDefaults.standard.set(try? JSONEncoder().encode(result), forKey: resultKey(tab))
    }

    var soundFormat: SoundFormat {
        if case .sound(let format) = results[.sound] { return format }
        return .mp3
    }

    /// The window's content (MediaWindow with the tool's model).
    func content() -> AnyView { AnyView(EmptyView()) }
    /// ⌘V in the window.
    func pasteInTab() {}

    func show(returningTo app: NSRunningApplication? = nil) {
        KanifWindows.shared.show(prepareWindow(), returningTo: app)
    }

    /// Built the first time, then kept.
    func prepareWindow() -> NSWindow {
        if let window { return window }
        let made = KanifWindows.make(tool.name, width: KanifUI.Width.media, content: content())
        let gear = GearToolbar(id: "Kanif\(tool.rawValue)", showing: $showingSettings.eraseToAnyPublisher(),
                               window: { [weak self] in self?.window }, titles: (tool.name, tool.name + " Settings"),
                               target: self, action: #selector(toggleSettings(_:)))
        made.toolbar = gear.toolbar
        self.gear = gear
        KanifWindows.place(made, placeKey)
        made.delegate = self
        window = made
        made.title = showingSettings ? tool.name + " Settings" : tool.name
        return made
    }

    /// The gear.
    @objc func toggleSettings(_ sender: Any?) { showingSettings.toggle() }
    /// Kanif › Settings… (⌘,) while this window is in front: its own settings.
    @objc func openSettings(_ sender: Any?) { showingSettings.toggle() }
    /// Edit › Paste (⌘V): the window has no text field, it adds to the tab on show.
    @objc func paste(_ sender: Any?) { pasteInTab() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard queue.hasRunningJobs else { return true }
        guard Self.confirmStop(what: tool == .download ? "A download is running" : "A conversion is running",
                               consequence: "If you close the window, it stops.", button: "Stop and Close") else { return false }
        queue.cancelAll()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        showingSettings = false
        if let window { KanifWindows.shared.closed(window) }
    }

    func windowDidMove(_ notification: Notification) {
        if let window, WindowSnapshot.request == nil { KanifWindows.remember(window, placeKey) }
    }

    /// Asks before work is stopped: Cancel (the default) keeps everything as it is.
    static func confirmStop(what: String, consequence: String, button: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = what
        alert.informativeText = consequence
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: button)
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }
}

extension MediaTool {
    /// The tool itself, built the first time it is needed.
    @MainActor var model: MediaToolBase {
        switch self {
        case .convert: ConvertMedia.shared
        case .download: DownloadMedia.shared
        }
    }
}
