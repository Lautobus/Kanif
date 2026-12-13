import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ConversionFormat: String, CaseIterable, Identifiable {
    case h264, hevc, prores

    var id: String { rawValue }

    var title: String {
        switch self {
        case .h264: "MP4 · H.264"
        case .hevc: "MP4 · HEVC"
        case .prores: "MOV · ProRes"
        }
    }

    var hint: String {
        switch self {
        case .h264: "Plays everywhere: browsers, messaging apps, social networks."
        case .hevc: "Same quality, about half the size. Plays on recent Apple devices."
        case .prores: "For editing: very large, but visually lossless."
        }
    }

    var fileExtension: String { self == .prores ? "mov" : "mp4" }

    /// Video encoding with Apple's hardware encoders (VideoToolbox, AudioToolbox) where possible.
    var arguments: [String] {
        switch self {
        case .h264:
            ["-c:v", "h264_videotoolbox", "-q:v", "65", "-c:a", "aac_at", "-b:a", "192k", "-movflags", "+faststart"]
        case .hevc:
            ["-c:v", "hevc_videotoolbox", "-q:v", "60", "-tag:v", "hvc1", "-c:a", "aac_at", "-b:a", "192k", "-movflags", "+faststart"]
        case .prores:
            ["-c:v", "prores_ks", "-profile:v", "2", "-c:a", "pcm_s16le"]
        }
    }
}

enum ConversionSize: Int, CaseIterable, Identifiable {
    case original = 0, uhd = 2160, fullHD = 1080, hd = 720, sd = 480

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .original: "Original"
        case .uhd: "4K (2160p)"
        case .fullHD: "1080p"
        case .hd: "720p"
        case .sd: "480p"
        }
    }
}

/// Converts videos with the bundled ffmpeg, one after another. Each result is saved next to its
/// source as "Nom (converti).mp4".
@MainActor
final class VideoConverter: ObservableObject {
    static let shared = VideoConverter()

    @Published private(set) var jobs: [ConversionJob] = []
    @Published var format: ConversionFormat {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: "conversion.format") }
    }
    @Published var size: ConversionSize {
        didSet { UserDefaults.standard.set(size.rawValue, forKey: "conversion.size") }
    }
    private var working = false
    /// Where results go: empty means next to the original (set in Settings).
    static let folderKey = "conversion.folder"

    var hasRunningJobs: Bool { jobs.contains { $0.isActive } }
    var hasFinishedJobs: Bool { jobs.contains { !$0.isActive } }

    init() {
        format = ConversionFormat(rawValue: UserDefaults.standard.string(forKey: "conversion.format") ?? "") ?? .h264
        size = ConversionSize(rawValue: UserDefaults.standard.integer(forKey: "conversion.size")) ?? .original
    }

    func add(_ files: [URL]) {
        let folder = OutputFolder.current(Self.folderKey)
        for file in files {
            jobs.insert(ConversionJob(source: file, format: format, size: size, folder: folder), at: 0)
        }
        Task { await work() }
    }

    /// A conversion that failed or was canceled waits for its turn again.
    func retry(_ job: ConversionJob) {
        guard !job.isActive else { return }
        job.startAgain()
        Task { await work() }
    }

    /// Developer aid (see DemoLists).
    func show(_ jobs: [ConversionJob]) { self.jobs = jobs }

    func clearFinished() { jobs.removeAll { !$0.isActive } }
    func cancelAll() { jobs.filter(\.isActive).forEach { $0.cancel() } }

    /// Runs the waiting jobs one at a time, oldest first.
    private func work() async {
        guard !working else { return }
        working = true
        let ticker = Task { while !Task.isCancelled { refreshDock(); try? await Task.sleep(for: .milliseconds(400)) } }
        while let job = jobs.last(where: { if case .waiting = $0.state { true } else { false } }) {
            await job.run()
        }
        ticker.cancel()
        working = false
        refreshDock()
        ToolAppDelegate.workDidFinish()
    }

    private func refreshDock() {
        let active = jobs.filter(\.isActive)
        let running = jobs.first { if case .running = $0.state { true } else { false } }
        let failed = jobs.contains { if case .failed = $0.state { true } else { false } }
        DockProgress.update(fraction: active.isEmpty ? nil : (running?.progress ?? 0), remaining: active.count, failed: failed)
    }
}

@MainActor
final class ConversionJob: ObservableObject, Identifiable {
    enum State {
        case waiting
        case running
        case done(URL)
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let source: URL
    let format: ConversionFormat
    let size: ConversionSize
    let folder: URL?
    @Published var state: State = .waiting
    @Published var progress: Double?
    private var process: LineProcess?
    private var cancelled = false
    private var lastError: String?

    init(source: URL, format: ConversionFormat, size: ConversionSize, folder: URL?) {
        self.source = source
        self.format = format
        self.size = size
        self.folder = folder
    }

    var isActive: Bool {
        switch state {
        case .waiting, .running: true
        default: false
        }
    }

    var summary: String {
        size == .original ? format.title : "\(format.title) · \(size.title)"
    }

    func cancel() {
        cancelled = true
        if case .waiting = state { state = .cancelled }
        process?.interrupt()
    }

    func startAgain() {
        cancelled = false
        lastError = nil
        progress = nil
        state = .waiting
    }

    func run() async {
        guard case .waiting = state else { return }
        state = .running
        do {
            let ffmpeg = try BundledTools.ffmpeg()
            let probe = await Self.probe(source)
            let duration = probe.duration
            guard !probe.format.isEmpty else {
                state = .failed("This file can't be read as a video.")
                return
            }
            guard Set(probe.format.split(separator: ",").map(String.init)).isDisjoint(with: Self.listFormats) else {
                state = .failed("This file is a list of other files, not a video.")
                return
            }
            let output = OutputFolder.url(for: source, fileExtension: format.fileExtension, in: folder)
            // ffmpeg reads the file with the format ffprobe found, nothing else: a file swapped in
            // the meantime for a list of other files is refused.
            var arguments = ["-hide_banner", "-loglevel", "error", "-nostats", "-progress", "pipe:1", "-n",
                             "-format_whitelist", probe.format,
                             "-i", source.path, "-map_metadata", "0", "-sn", "-dn",
                             // The other metadata stays; the place where it was filmed doesn't, as for images.
                             "-metadata", "location=", "-metadata", "location-eng=",
                             "-metadata", "com.apple.quicktime.location.ISO6709="]
            if size != .original {
                // Only ever shrinks; the width follows and stays even.
                arguments += ["-vf", "scale=-2:'min(\(size.rawValue),ih)'"]
            }
            arguments += format.arguments + [output.path]

            let status: Int32 = await withCheckedContinuation { continuation in
                let process = LineProcess(ffmpeg, arguments, onLine: { [weak self] line, isError in
                    guard let self else { return }
                    if isError {
                        self.lastError = line
                    } else if line.hasPrefix("out_time_us="), let duration, duration > 0,
                              let micro = Double(line.dropFirst("out_time_us=".count)) {
                        self.progress = min(max(micro / 1_000_000 / duration, 0), 1)
                    }
                }, onExit: { status in
                    continuation.resume(returning: status)
                })
                self.process = process
                do {
                    try process.start()
                } catch {
                    self.lastError = error.localizedDescription
                    continuation.resume(returning: -1)
                }
            }
            process = nil
            if cancelled {
                try? FileManager.default.removeItem(at: output)
                state = .cancelled
            } else if status == 0 {
                state = .done(output)
            } else {
                try? FileManager.default.removeItem(at: output)
                state = .failed(lastError.map { "Conversion failed: \($0)" } ?? "Conversion failed.")
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Formats that only list other files (a concat list, a playlist, an image sequence…). ffmpeg
    /// recognizes them by their content, whatever the file's name: converting one would pull in the
    /// files it names, so they are refused.
    private static let listFormats: Set<String> = ["concat", "hls", "applehttp", "dash", "image2", "ffmetadata", "tee"]

    /// What ffprobe finds: the duration, and the format (demuxer) that reads the file.
    private static func probe(_ file: URL) async -> (duration: Double?, format: String) {
        guard let ffprobe = try? BundledTools.ffprobe() else { return (nil, "") }
        let result = await Shell.run(ffprobe.path, ["-v", "error", "-show_entries", "format=format_name,duration",
                                                    "-of", "default=noprint_wrappers=1", file.path])
        var duration: Double?
        var format = ""
        for line in result.output.split(separator: "\n") {
            if line.hasPrefix("duration=") { duration = Double(line.dropFirst("duration=".count)) }
            if line.hasPrefix("format_name=") { format = String(line.dropFirst("format_name=".count)) }
        }
        return (duration, format)
    }
}

// MARK: - Window

struct ConverterWindow: View {
    @ObservedObject private var converter = VideoConverter.shared
    @ObservedObject private var settings = ToolSettings.shared
    /// The zone under the title, empty while the settings show (see BandStage).
    @State private var band = BandStage(empty: ToolSettings.shared.showing)
    @State private var importing = false

    var body: some View {
        VStack(spacing: 0) {
            HeadStrip(stage: band, lineBelow: false) {
                FileToolHead(add: { importing = true },
                             format: $converter.format, formats: ConversionFormat.allCases, formatTitle: \.title,
                             size: $converter.size, sizes: ConversionSize.allCases, sizeTitle: { $0 == .original ? "Original size" : $0.title },
                             help: converter.format.hint + " The video's location is left out.")
            }
            SettingsSwap(showing: settings.showing, band: $band) {
                OutputSettings(key: VideoConverter.folderKey) {
                    SettingRow("Video format", detail: converter.format.hint) {
                        ValuePicker("Video format", selection: $converter.format, options: ConversionFormat.allCases, title: \.title)
                    }
                    SettingRow("Resize") {
                        ValuePicker("Resize", selection: $converter.size, options: ConversionSize.allCases) { $0 == .original ? "Original size" : $0.title }
                    }
                }
            } content: {
                FileToolBody(items: converter.jobs, noun: "video", types: [.movie, .video, .audiovisualContent],
                             canClear: converter.hasFinishedJobs, folderKey: VideoConverter.folderKey, importing: $importing,
                             add: { converter.add($0) }, clear: { converter.clearFinished() }) { job in
                    ConversionRow(job: job)
                }
            }
        }
        // New files (dropped on the Dock icon…): back from the settings to the list.
        .onChange(of: converter.jobs.count) { old, new in if new > old { settings.showing = false } }
        .toolWindow("Convert Video", settingsTitle: "Conversion Settings", width: KanifUI.Width.convert)
    }
}

struct ConversionRow: View {
    @ObservedObject var job: ConversionJob

    var body: some View {
        content
            .contextMenu {
                if case .done(let output) = job.state {
                    Button("Open") { NSWorkspace.shared.open(output) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
                }
                Button("Show Original in Finder") { NSWorkspace.shared.activateFileViewerSelecting([job.source]) }
                if job.isActive {
                    Divider()
                    Button("Cancel") { job.cancel() }
                }
            }
    }

    private var title: String { job.source.lastPathComponent }

    @ViewBuilder private var content: some View {
        switch job.state {
        case .waiting:
            JobRowView(title: title, status: "Waiting · \(job.summary)", dimmed: true) { thumb } action: { cancel }
        case .running:
            JobRowView(title: title, status: "Converting", progress: job.progress ?? 0, indeterminate: job.progress == nil) { thumb } action: { cancel }
        case .done(let output):
            JobRowView(title: title, status: output.lastPathComponent, tone: .done) { FileThumbnail(url: output) } action: {
                SymbolButton(symbol: "folder", help: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
            }
            .onDrag { NSItemProvider(contentsOf: output) ?? NSItemProvider() }
        case .failed(let message):
            JobRowView(title: title, status: message, tone: .failed, dimmed: true) { thumb } action: { retry }
        case .cancelled:
            JobRowView(title: title, status: "Canceled", dimmed: true) { thumb } action: { retry }
        }
    }

    private var thumb: some View { FileThumbnail(url: job.source) }
    private var cancel: some View { SymbolButton(symbol: "xmark.circle", help: "Cancel") { job.cancel() } }
    private var retry: some View {
        Button("Retry") { VideoConverter.shared.retry(job) }.buttonStyle(KanifButtonStyle(prominent: false, minWidth: 64))
    }
}
