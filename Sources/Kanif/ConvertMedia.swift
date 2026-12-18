import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Convert Media: files in, files out, one tab per kind of result (MediaWindow). A video gives a
// video (or its sound alone, or a GIF), a sound a sound, an image an image; the Sound tab also
// takes videos, for their sound. Nothing downloads. Files come by Add Files… (⌘O, or a click on
// the empty zone), a drop on the window or the Dock icon, or ⌘V (files copied in the Finder, or an
// image copied, such as an area taken with Copy).

@MainActor
final class ConvertMedia: ObservableObject, MediaToolModel {
    static let shared = ConvertMedia()
    /// Where results go: empty means next to the original (set in the settings).
    static let folderKey = "convert.folder"

    let tool = MediaTool.convert
    let queue = MediaQueue(parallel: 1)
    private let history = MediaHistory(.convert)

    @Published var tab: MediaKind {
        didSet { if tab != oldValue { MediaTab.set(tab, for: tool) } }
    }
    @Published private var results: [MediaKind: MediaResult]

    private static func resultKey(_ tab: MediaKind) -> String { "convert.result.\(tab.rawValue)" }
    private static let defaults: [MediaKind: MediaResult] = [
        .video: .video(.h264, height: 0), .sound: .sound(.mp3), .image: .image(.jpeg, side: 0),
    ]

    private init() {
        tab = MediaTab.developerTab ?? MediaTab.current(.convert)
        results = Dictionary(uniqueKeysWithValues: MediaKind.allCases.map { tab in
            let saved = UserDefaults.standard.data(forKey: Self.resultKey(tab)).flatMap { try? JSONDecoder().decode(MediaResult.self, from: $0) }
            return (tab, saved ?? Self.defaults[tab]!)
        })
        queue.save = { [history] jobs in history.save(jobs.compactMap(\.entry)) }
        queue.show(history.load().compactMap { ConvertJob(entry: $0, history: history) })
        MediaTab.follow(.convert) { [weak self] kind in
            if self?.tab != kind { self?.tab = kind }
        }
    }

    // MARK: Results

    func result(for tab: MediaKind) -> MediaResult {
        let saved = results[tab] ?? Self.defaults[tab]!
        // "Sound only" makes the Sound tab's format, whichever it is now.
        if tab == .video, case .sound = saved { return .sound(soundFormat) }
        return saved
    }

    func setResult(_ result: MediaResult, for tab: MediaKind) {
        results[tab] = result
        UserDefaults.standard.set(try? JSONEncoder().encode(result), forKey: Self.resultKey(tab))
    }

    var soundFormat: SoundFormat {
        if case .sound(let format) = results[.sound] { return format }
        return .mp3
    }

    // MARK: What comes in

    let addTitle = "Add Files…"

    /// The file chooser of a tab: the files it takes.
    func add(in tab: MediaKind) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = switch tab {
        case .video: [.movie, .audiovisualContent]
        case .sound: [.audio, .movie, .audiovisualContent]
        case .image: [.image]
        }
        panel.prompt = "Convert"
        if panel.runModal() == .OK { take(panel.urls, in: tab) }
    }

    /// Files copied in the Finder; in the Image tab, an image copied (it becomes a file first).
    func paste(in tab: MediaKind) {
        let pasteboard = NSPasteboard.general
        let files = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty {
            take(files, in: tab)
        } else if tab == .image, let image = NSImage(pasteboard: pasteboard), let file = Self.keep(pasted: image) {
            take([file], in: .image, folder: OutputFolder.current(Self.folderKey) ?? DownloadDestination.downloads)
        } else {
            NSSound.beep()
        }
    }

    let dropTypes: [UTType] = [.fileURL]

    func take(_ providers: [NSItemProvider], in tab: MediaKind) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                guard let url = (object as? NSURL) as URL?, url.isFileURL else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { ConvertMedia.shared.take([url], in: tab) } }
            }
        }
        return !providers.isEmpty
    }

    /// Files dropped on the Dock icon, or opened with the tool: each goes to the tab of what it is,
    /// and the window shows the first one's.
    func open(_ files: [URL]) {
        let kinds = files.map { MediaKind.of($0) ?? tab }
        for kind in MediaKind.allCases {
            let mine = zip(files, kinds).filter { $0.1 == kind }.map(\.0)
            if !mine.isEmpty { take(mine, in: kind) }
        }
        if let first = kinds.first { tab = first }
    }

    /// Each file becomes a job of the tab, with the tab's result; one the tab can't take is
    /// refused on its own row, which says where it goes.
    func take(_ files: [URL], in tab: MediaKind, folder: URL? = nil) {
        let folder = folder ?? OutputFolder.current(Self.folderKey)
        let jobs = files.filter(\.isFileURL).map { file -> MediaJob in
            if let refusal = Self.refusal(of: MediaKind.of(file), in: tab) {
                return ConvertJob(refusing: file, tab: tab, message: refusal)
            }
            return ConvertJob(source: file, tab: tab, result: result(for: tab), folder: folder)
        }
        queue.add(jobs)
    }

    /// Why a tab doesn't take a file, and where it goes; nil: it takes it.
    static func refusal(of kind: MediaKind?, in tab: MediaKind) -> String? {
        switch (tab, kind) {
        case (.video, .video), (.sound, .sound), (.sound, .video), (.image, .image):
            nil
        case (_, nil):
            "Not a video, a sound or an image."
        case (.sound, .image):
            "An image has no sound: drop it in Image."
        case (.video, let other?):
            "Not a video: drop it in \(other.title)."
        case (.image, let other?):
            "Not an image: drop it in \(other.title)."
        default:
            nil
        }
    }

    /// A pasted image, as a PNG in Kanif's folder, to convert like a file.
    private static func keep(pasted image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            return nil
        }
        let folder = MediaTool.convert.supportFolder.appendingPathComponent("Pasted", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "Pasted Image " + Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute().second())
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        let file = MediaEncoding.freeName(name, "png", in: folder)
        return (try? png.write(to: file)) == nil ? nil : file
    }

    // MARK: The window's words

    let emptySymbol = "square.and.arrow.down"

    func emptyTitle(_ tab: MediaKind) -> String {
        switch tab {
        case .video: "Drop videos here"
        case .sound: "Drop sounds or videos here"
        case .image: "Drop images here"
        }
    }

    func emptyMessage(_ tab: MediaKind) -> String { "or click to choose them" }

    func folderName(_ tab: MediaKind) -> String {
        OutputFolder.current(Self.folderKey).map { FileManager.default.displayName(atPath: $0.path) } ?? "Next to the original"
    }

    func folderURL(_ tab: MediaKind) -> URL? { OutputFolder.current(Self.folderKey) }

    let settingsTitle = "Convert Settings"

    func settings() -> some View {
        OutputSettings(key: Self.folderKey) { EmptyView() }
    }

    func extras(_ job: MediaJob) -> some View { EmptyView() }
    func below(_ job: MediaJob) -> some View { EmptyView() }
}

/// Where Download Media saves by default, and pasted images converted with nowhere "next to".
enum DownloadDestination {
    static var downloads: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }
}

// MARK: - A file to convert

@MainActor
final class ConvertJob: MediaJob {
    let source: SavedFile
    /// Where its result goes; nil: next to the original.
    let folder: URL?
    init(source: URL, tab: MediaKind, result: MediaResult, folder: URL?) {
        self.source = SavedFile(source)
        self.folder = folder
        super.init(tab: tab, title: source.lastPathComponent, picture: .file(source), result: result)
    }

    init(refusing file: URL, tab: MediaKind, message: String) {
        source = SavedFile(file)
        folder = nil
        super.init(tab: tab, title: file.lastPathComponent, picture: .file(file), state: .failed(message), result: .sound(.mp3))
        refused = true
    }

    override var original: URL? { source.current ?? source.url }
    override var canChange: Bool { !refused && source.current != nil }

    override func work() async throws -> URL {
        guard let input = source.current else { throw MediaFailure("The original is no longer there.") }
        detail = "Converting"
        let output = MediaEncoding.freeName(input.deletingPathExtension().lastPathComponent + " (converted)", result.fileExtension,
                                            in: folder ?? input.deletingLastPathComponent())
        try await MediaEncoding.make(result, from: input, to: output, report: reportProgress)
        picture = .file(output)
        return output
    }

    // MARK: Kept between launches

    private struct Entry: Codable {
        var id: UUID
        var tab: MediaKind
        var source: SavedFile
        var folder: URL?
        var result: MediaResult
        var output: SavedFile?
        var failure: String?
    }

    /// A job at work when the tool quits comes back canceled, to retry.
    override var entry: Data? {
        guard !refused else { return nil }
        var entry = Entry(id: id, tab: tab, source: source, folder: folder, result: result)
        switch state {
        case .done(let file), .updating(let file): entry.output = SavedFile(file)
        case .failed(let message): entry.failure = message
        default: break
        }
        return try? JSONEncoder().encode(entry)
    }

    /// A kept job; nil once its result has gone (thrown away: nothing left to show).
    convenience init?(entry data: Data, history: MediaHistory) {
        guard let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        let state: MediaState
        if let output = entry.output {
            guard let file = output.current else { return nil }
            state = .done(file)
        } else {
            state = entry.failure.map(MediaState.failed) ?? .cancelled
        }
        self.init(id: entry.id, source: entry.source, tab: entry.tab, result: entry.result, folder: entry.folder, state: state)
    }

    private init(id: UUID, source: SavedFile, tab: MediaKind, result: MediaResult, folder: URL?, state: MediaState) {
        self.source = source
        self.folder = folder
        let picture: MediaPicture = if case .done(let file) = state { .file(file) } else { .file(source.current ?? source.url) }
        super.init(id: id, tab: tab, title: (source.current ?? source.url).lastPathComponent, picture: picture, state: state, result: result)
    }
}

// MARK: - The app

struct ConvertMediaApp: App {
    @NSApplicationDelegateAdaptor(ToolAppDelegate.self) private var delegate

    init() {
        let model = ConvertMedia.shared
        ToolAppDelegate.hasRunningWork = { model.queue.hasRunningJobs }
        ToolAppDelegate.stopAllWork = { model.queue.cancelAll() }
        ToolAppDelegate.openFiles = { model.open($0) }
        model.queue.changeFirstWhenDone { model.tab }
        DemoLists.fillIfAsked(.convert)
        // Developer aid: `--convert <file>` adds a file at launch, to the tab of what it is.
        let arguments = DeveloperAids.arguments
        if let index = arguments.firstIndex(of: "--convert"), index + 1 < arguments.count {
            let file = URL(fileURLWithPath: arguments[index + 1])
            DispatchQueue.main.async { MainActor.assumeIsolated { model.open([file]) } }
        }
    }

    var body: some Scene {
        Window("Convert Media", id: "main") {
            MediaWindow(model: ConvertMedia.shared).fitsWindow()
        }
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unifiedCompact)
        .commands { MediaCommands(model: ConvertMedia.shared) }
    }
}
