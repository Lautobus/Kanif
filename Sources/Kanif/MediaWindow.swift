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
    /// The tab on show, shared with the panel (MediaTab).
    var tab: MediaKind { get set }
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
    /// Where a tab's files go: its name in the footer and the folder a click shows (nil: next to each
    /// original, nothing to show).
    func folderName(_ tab: MediaKind) -> String
    func folderURL(_ tab: MediaKind) -> URL?

    var settingsTitle: String { get }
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
    @ObservedObject private var settings = ToolSettings.shared
    /// The zone under the title, empty while the settings show (see BandStage).
    @State private var band = BandStage(empty: ToolSettings.shared.showing)
    @State private var targeted = false

    init(model: Model) {
        self.model = model
        queue = model.queue
    }

    var body: some View {
        VStack(spacing: 0) {
            HeadStrip(stage: band, lineBelow: false) { head }
            SettingsSwap(showing: settings.showing, band: $band) {
                model.settings()
            } content: {
                content
            }
        }
        .toolWindow(model.tool.name, settingsTitle: model.settingsTitle, width: KanifUI.Width.media)
        .onDrop(of: model.dropTypes, isTargeted: $targeted) { model.take($0, in: model.tab) }
        // New work (dropped, pasted, sent to the Dock icon): back from the settings to the list.
        .onChange(of: queue.jobs.count) { old, new in if new > old { settings.showing = false } }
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
            FolderLine(text: jobs.isEmpty ? model.folderName(tab) : counted(jobs.count, "item") + "  ·  " + model.folderName(tab),
                       folder: model.folderURL(tab),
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

/// The menus of a Media tool's app: File › Add Files… (⌘O) or Paste Link, Edit › Paste (⌘V), and
/// the settings (⌘,). The window has no text field: ⌘V always adds to the tab on show.
struct MediaCommands<Model: MediaToolModel>: Commands {
    let model: Model

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(model.addTitle) { model.add(in: model.tab) }
                .keyboardShortcut("o")
        }
        CommandGroup(replacing: .pasteboard) {
            Button("Paste") { model.paste(in: model.tab) }
                .keyboardShortcut("v")
        }
        ToolSettingsCommands()
    }
}
