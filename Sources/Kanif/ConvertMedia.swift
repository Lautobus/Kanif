import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Convert Media: files in, files out, one tab per kind of result (MediaWindow). A video gives a
// video (or its sound alone, or a GIF), a sound a sound, an image an image; the Sound tab also
// takes videos, for their sound. Nothing downloads. Files come by Add Files… (or a click on the
// empty zone), a drop on the window, or ⌘V (files copied in the Finder, or an image copied, such as
// an area taken with Copy).

@MainActor
final class ConvertMedia: MediaToolBase, MediaToolModel {
    static let shared = ConvertMedia()

    private init() {
        super.init(tool: .convert, parallel: 1) { ConvertJob(entry: $0, history: $1) }
        Self.removeUnusedPasted(in: pastedFolder, keeping: queue.jobs.compactMap { ($0 as? ConvertJob)?.source.url })
    }

    override func windowContent() -> AnyView { AnyView(MediaWindow(model: self)) }
    override func pasteInTab() { paste(in: tab) }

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
        } else if tab == .image, let image = NSImage(pasteboard: pasteboard), let file = keep(pasted: image) {
            take([file], in: .image, folder: tool.folder.chosen ?? MediaFolder.downloads, pasted: true)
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

    /// Developer aid (`--convert <file>`): each file to the tab of what it is, the window on the first one's.
    func open(_ files: [URL]) {
        let kinds = files.map { MediaKind.of($0) ?? tab }
        for kind in MediaKind.allCases {
            let mine = zip(files, kinds).filter { $0.1 == kind }.map(\.0)
            if !mine.isEmpty { take(mine, in: kind) }
        }
        if let first = kinds.first { tab = first }
    }

    /// Each file becomes a job of the tab, with the tab's result; one the tab can't take is
    /// refused on its own row, which says where it goes. `pasted`: Kanif's copies of pasted images.
    func take(_ files: [URL], in tab: MediaKind, folder: URL? = nil, pasted: Bool = false) {
        let folder = folder ?? tool.folder.url
        let jobs = files.filter(\.isFileURL).map { file -> MediaJob in
            if let refusal = Self.refusal(of: MediaKind.of(file), in: tab) {
                return ConvertJob(refusing: file, tab: tab, message: refusal)
            }
            return ConvertJob(source: file, tab: tab, result: result(for: tab), folder: folder, ownsSource: pasted)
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
        }
    }

    /// Where pasted images become files, beside the list (`--history-folder` included): Kanif's
    /// own copies, each kept while a row uses it (ConvertJob.forget).
    private var pastedFolder: URL { history.folder.appendingPathComponent("Pasted", isDirectory: true) }

    /// A pasted image, as a PNG in Kanif's folder, to convert like a file.
    private func keep(pasted image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            return nil
        }
        let folder = pastedFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "Pasted Image " + Date().formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute().second())
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
        guard let file = try? Files.reserve(name, "png", in: folder) else { return nil }
        guard (try? png.write(to: file)) != nil else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return file
    }

    /// The pasted copies no row uses any more: left by a crash, or by a version of Kanif that kept
    /// them for good. Once at launch, the list read.
    static func removeUnusedPasted(in folder: URL, keeping used: [URL]) {
        let kept = Set(used.map { $0.standardizedFileURL.path })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let file = folder.appendingPathComponent(name)
            if !kept.contains(file.standardizedFileURL.path) { try? FileManager.default.removeItem(at: file) }
        }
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

    func settings() -> some View {
        VStack(spacing: 0) {
            SettingSection("Output").padding(.top, KanifUI.Space.m)
            FolderSetting(tool.folder)
        }
        .padding(.bottom, KanifUI.Space.l)
    }

    func extras(_ job: MediaJob) -> some View { EmptyView() }
    func below(_ job: MediaJob) -> some View { EmptyView() }
}

// MARK: - A file to convert

@MainActor
final class ConvertJob: MediaJob {
    let source: SavedFile
    /// Where its result goes; nil: next to the original.
    let folder: URL?
    /// Its source is Kanif's own copy (an image pasted): it goes with the row.
    let ownsSource: Bool
    init(source: URL, tab: MediaKind, result: MediaResult, folder: URL?, ownsSource: Bool = false) {
        self.source = SavedFile(source)
        self.folder = folder
        self.ownsSource = ownsSource
        super.init(tab: tab, title: source.lastPathComponent, picture: .file(source), result: result)
    }

    init(refusing file: URL, tab: MediaKind, message: String) {
        source = SavedFile(file)
        folder = nil
        ownsSource = false
        super.init(tab: tab, title: file.lastPathComponent, picture: .file(file), result: .sound(.mp3))
        refuse(message)
    }

    override var original: URL? { source.current ?? source.url }
    override var canChange: Bool { !refused && source.current != nil }

    /// Leaving the list, a pasted image's copy goes: nothing else uses it. A file of the Mac stays.
    override func forget() {
        if ownsSource { try? FileManager.default.removeItem(at: source.current ?? source.url) }
    }

    override func work() async throws -> URL {
        guard let input = source.current else { throw MediaFailure("The original is no longer there.") }
        detail = "Converting"
        let output = try Files.reserve(input.deletingPathExtension().lastPathComponent + " (converted)", result.fileExtension,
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
        var ownsSource: Bool?
    }

    /// A job at work when the tool quits comes back canceled, to retry.
    override var entry: Data? {
        guard !refused else { return nil }
        var entry = Entry(id: id, tab: tab, source: source, folder: folder, result: result, ownsSource: ownsSource)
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
        self.init(id: entry.id, source: entry.source, tab: entry.tab, result: entry.result, folder: entry.folder,
                  ownsSource: entry.ownsSource ?? false, state: state)
    }

    private init(id: UUID, source: SavedFile, tab: MediaKind, result: MediaResult, folder: URL?, ownsSource: Bool,
                 state: MediaState) {
        self.source = source
        self.folder = folder
        self.ownsSource = ownsSource
        let picture: MediaPicture = if case .done(let file) = state { .file(file) } else { .file(source.current ?? source.url) }
        super.init(id: id, tab: tab, title: (source.current ?? source.url).lastPathComponent, picture: picture, state: state, result: result)
    }
}
