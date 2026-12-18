import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The one engine of the Media tools (Convert Media, Download Media): what they make (MediaKind, one
// tab each), the results they make, as data (MediaResult and its formats and sizes), a list of
// work and its queue (MediaJob, MediaQueue), and the list kept between launches (MediaHistory).
// A tool's own options are variants of these, never an engine of its own: a fix here reaches
// every tool and every tab.

// MARK: - The tabs

/// One tab of a Media tool's window: what you get.
enum MediaKind: String, CaseIterable, Identifiable, Codable {
    case video, sound, image

    var id: String { rawValue }

    var title: String {
        switch self {
        case .video: "Video"
        case .sound: "Sound"
        case .image: "Image"
        }
    }

    /// "a video", in a sentence.
    var noun: String {
        switch self {
        case .video: "video"
        case .sound: "sound"
        case .image: "image"
        }
    }

    /// What a file is, from its type: the tab it belongs to; nil for none of them. An audio file
    /// (M4A, MP3) is a sound, a film with or without sound a video, a GIF an image.
    nonisolated static func of(_ file: URL) -> MediaKind? {
        guard let type = (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType
                ?? UTType(filenameExtension: file.pathExtension) else { return nil }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .audio) { return .sound }
        if type.conforms(to: .movie) || type.conforms(to: .audiovisualContent) { return .video }
        return nil
    }
}

/// The Media tools, as the panel and the tool apps know them.
enum MediaTool: String {
    case convert = "convert-media"
    case download = "download-media"

    var name: String {
        switch self {
        case .convert: "Convert Media"
        case .download: "Download Media"
        }
    }

    /// What each tab makes, until it is changed in the tab's head.
    var defaultResults: [MediaKind: MediaResult] {
        switch self {
        case .convert: [.video: .video(.h264, height: 0), .sound: .sound(.mp3), .image: .image(.jpeg, side: 0)]
        case .download: [.video: .download(.mp4, height: 1080), .sound: .sound(.mp3), .image: .images(nil)]
        }
    }

    /// Where it saves: a folder chosen in its settings, or else next to each original (Convert) or
    /// in Downloads (Download).
    var folder: MediaFolder {
        switch self {
        case .convert: MediaFolder(key: "convert.folder", byDefault: .nextToOriginal)
        case .download: MediaFolder(key: "download.folder", byDefault: .downloads)
        }
    }

    /// The beginning of its keys in Kanif's preferences.
    var preferences: String {
        switch self {
        case .convert: "convert"
        case .download: "download"
        }
    }

    /// Kanif's own folder for the tool, in Application Support: its list, its pieces of work.
    var supportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kanif/\(name)", isDirectory: true)
    }
}

/// Developer aid: `--tab sound` opens a Media tool on that tab, without changing the one kept.
enum MediaTab {
    static var developerTab: MediaKind? {
        let arguments = DeveloperAids.arguments
        guard let index = arguments.firstIndex(of: "--tab"), index + 1 < arguments.count else { return nil }
        return MediaKind(rawValue: arguments[index + 1])
    }
}

/// Where a Media tool saves its files: one setting, one menu (FolderSetting), for every tool. Empty,
/// it means the tool's default.
struct MediaFolder {
    enum Default { case nextToOriginal, downloads }
    let key: String
    let byDefault: Default

    static var downloads: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }

    /// The folder chosen in the settings, if any.
    var chosen: URL? {
        let path = UserDefaults.standard.string(forKey: key) ?? ""
        return path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
    }

    /// Where files go; nil: next to each original.
    var url: URL? { chosen ?? (byDefault == .downloads ? Self.downloads : nil) }

    /// The default, in words.
    var defaultName: String { byDefault == .downloads ? FileManager.default.displayName(atPath: Self.downloads.path) : "Next to the original" }

    var name: String { chosen.map { FileManager.default.displayName(atPath: $0.path) } ?? defaultName }
}

// MARK: - Results, as data

/// A sound file's format: one list for every Media tool, its Sound tab and the "Sound only" of its
/// Video tab alike. ffmpeg makes them all (MediaEncoding.sound): LAME for MP3 (compiled into
/// Kanif's ffmpeg), Apple's AAC encoder for M4A, plain PCM for WAV.
enum SoundFormat: String, CaseIterable, Codable, Identifiable {
    case mp3, m4a, wav

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
    var fileExtension: String { rawValue }

    var hint: String {
        switch self {
        case .mp3: "Plays everywhere."
        case .m4a: "Apple's format: a little smaller at the same quality."
        case .wav: "Uncompressed, for editing. Very large."
        }
    }

    var ffmpegArguments: [String] {
        switch self {
        case .mp3: ["-c:a", "libmp3lame", "-q:a", "2", "-id3v2_version", "3"]
        case .m4a: ["-c:a", "aac_at", "-b:a", "192k", "-movflags", "+faststart"]
        case .wav: ["-c:a", "pcm_s16le"]
        }
    }
}

/// A video file Convert makes. Their encoders: Apple's hardware ones where possible (VideoToolbox,
/// AudioToolbox), ffmpeg's ProRes, and a GIF drawn with its own palette.
enum VideoFormat: String, CaseIterable, Codable, Identifiable {
    case h264, hevc, prores, gif

    var id: String { rawValue }

    var title: String {
        switch self {
        case .h264: "MP4 · H.264"
        case .hevc: "MP4 · HEVC"
        case .prores: "MOV · ProRes"
        case .gif: "GIF"
        }
    }

    var hint: String {
        switch self {
        case .h264: "Plays everywhere: browsers, messaging apps, social networks."
        case .hevc: "Same quality, about half the size. Plays on recent Apple devices."
        case .prores: "For editing: very large, but visually lossless."
        case .gif: "A silent loop, for a ticket, a document or a chat. Choose a small size."
        }
    }

    var fileExtension: String {
        switch self {
        case .h264, .hevc: "mp4"
        case .prores: "mov"
        case .gif: "gif"
        }
    }
}

/// The video Download asks the site for.
enum DownloadFormat: String, CaseIterable, Codable, Identifiable {
    case mp4, best

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mp4: "MP4"
        case .best: "Best Available"
        }
    }

    var hint: String {
        switch self {
        case .mp4: "Plays everywhere (H.264 and AAC). May limit YouTube videos to 1080p."
        case .best: "The site's best picture and sound, whatever their format."
        }
    }

    /// H.264 and AAC when the site offers a choice.
    var compatible: Bool { self == .mp4 }
}

/// An image file Convert makes (macOS's ImageIO), or Download's images turned into JPEG.
enum ImageFormat: String, CaseIterable, Codable, Identifiable {
    case jpeg, png, heic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .heic: "HEIC"
        }
    }

    var hint: String {
        switch self {
        case .jpeg: "Opens everywhere: web, Midjourney, messaging apps. Light files."
        case .png: "Lossless, keeps transparency. Larger files."
        case .heic: "Apple's format: about half the size of JPEG, but not accepted everywhere on the web."
        }
    }

    var type: UTType {
        switch self {
        case .jpeg: .jpeg
        case .png: .png
        case .heic: .heic
        }
    }

    var fileExtension: String { self == .jpeg ? "jpg" : rawValue }

    /// Compression quality for the lossy formats (nil: lossless).
    var quality: Double? {
        switch self {
        case .jpeg: 0.9
        case .heic: 0.85
        case .png: nil
        }
    }
}

/// The sizes a menu offers, only ever smaller than the original: a picture's height for a video,
/// the longest side for an image. 0: as it is.
enum MediaSizes {
    static let video = [0, 2160, 1080, 720, 480]
    static let image = [0, 4096, 2048, 1024]

    static func title(_ pixels: Int, of kind: MediaKind, download: Bool = false) -> String {
        if pixels == 0 { return download ? "Best Available" : "Original size" }
        if kind == .image { return "\(pixels) px" }
        return pixels == 2160 ? "4K (2160p)" : "\(pixels)p"
    }
}

/// What one piece of work makes. Every tab's head shows one, every row has one, and one menu
/// changes either (ResultMenu).
enum MediaResult: Codable, Hashable {
    /// Convert: a video, its picture at most `height` high.
    case video(VideoFormat, height: Int)
    /// Download: a video as the site gives it, at most `height` high.
    case download(DownloadFormat, height: Int)
    /// A sound alone: a sound file converted, or the sound of a video ("Sound only").
    case sound(SoundFormat)
    /// Convert: an image, its longest side at most `side`.
    case image(ImageFormat, side: Int)
    /// Download: the images of a post or a board, as published (nil) or as JPEG.
    case images(ImageFormat?)

    var title: String {
        switch self {
        case .video(let format, let height):
            format.title + " · " + MediaSizes.title(height, of: .video)
        case .download(let format, let height):
            format.title + " · " + MediaSizes.title(height, of: .video, download: true)
        case .sound(let format):
            format.title
        case .image(let format, let side):
            format.title + " · " + MediaSizes.title(side, of: .image)
        case .images(let format):
            format?.title ?? "Original Format"
        }
    }

    /// On a row of the Video tab: a sound made from a video says so.
    func title(in tab: MediaKind) -> String {
        if tab == .video, case .sound(let format) = self { return "Sound only · \(format.title)" }
        return title
    }

    /// The extension of the file it makes (Download's images keep their own).
    var fileExtension: String {
        switch self {
        case .video(let format, _): format.fileExtension
        case .download: "mp4"
        case .sound(let format): format.fileExtension
        case .image(let format, _): format.fileExtension
        case .images(let format): format?.fileExtension ?? ""
        }
    }

    var hint: String {
        switch self {
        case .video(let format, _): format.hint
        case .download(let format, _): format.hint
        case .sound(let format): format.hint
        case .image(let format, _): format.hint
        case .images(let format): format == nil ? "Each image as the site publishes it (often JPEG or WebP)." : "Every image as JPEG."
        }
    }
}

/// The menu of a result, built in one place: the same in a tab's head and on each row, for every
/// tool. A Video tab offers its formats, then "Sound only" (the sound format of the Sound tab),
/// then the sizes; a Sound tab its formats; an Image tab its formats, then its sizes.
enum ResultMenu {
    /// `sizes`: the heights a row can have, when its source says which (a video site's offer, with
    /// their labels); else the usual ones.
    static func lines(for current: MediaResult, in tab: MediaKind, of tool: MediaTool, sound: SoundFormat,
                      sizes: [(Int, String)]? = nil, choose: @escaping (MediaResult) -> Void) -> [MenuLine] {
        let videoSizes: (Bool) -> [(Int, String)] = { download in
            sizes ?? MediaSizes.video.map { ($0, MediaSizes.title($0, of: .video, download: download)) }
        }
        switch (tool, tab) {
        case (.convert, .video):
            var height = 0
            var format: VideoFormat?
            if case .video(let chosen, let chosenHeight) = current { (format, height) = (chosen, chosenHeight) }
            var lines: [MenuLine] = [.header("Format")]
            for option in VideoFormat.allCases {
                lines.append(.choice(option.title, chosen: option == format) { choose(.video(option, height: height)) })
            }
            lines += soundOnly(current, sound: sound, choose: choose)
            lines += [.divider, .header("Size")]
            for (pixels, label) in videoSizes(false) {
                lines.append(.choice(label, chosen: format != nil && pixels == height) { choose(.video(format ?? .h264, height: pixels)) })
            }
            return lines
        case (.download, .video):
            var height = 0
            var format: DownloadFormat?
            if case .download(let chosen, let chosenHeight) = current { (format, height) = (chosen, chosenHeight) }
            var lines: [MenuLine] = [.header("Format")]
            for option in DownloadFormat.allCases {
                lines.append(.choice(option.title, chosen: option == format) { choose(.download(option, height: height)) })
            }
            lines += soundOnly(current, sound: sound, choose: choose)
            lines += [.divider, .header("Size")]
            for (pixels, label) in videoSizes(true) {
                lines.append(.choice(label, chosen: format != nil && pixels == height) { choose(.download(format ?? .mp4, height: pixels)) })
            }
            return lines
        case (_, .sound):
            return SoundFormat.allCases.map { option in
                MenuLine.choice(option.title, chosen: current == .sound(option)) { choose(.sound(option)) }
            }
        case (.convert, .image):
            var side = 0
            var format = ImageFormat.jpeg
            if case .image(let chosen, let chosenSide) = current { (format, side) = (chosen, chosenSide) }
            var lines: [MenuLine] = [.header("Format")]
            for option in ImageFormat.allCases {
                lines.append(.choice(option.title, chosen: option == format) { choose(.image(option, side: side)) })
            }
            lines += [.divider, .header("Size")]
            for pixels in MediaSizes.image {
                lines.append(.choice(MediaSizes.title(pixels, of: .image), chosen: pixels == side) { choose(.image(format, side: pixels)) })
            }
            return lines
        case (.download, .image):
            return [.choice("Original Format", chosen: current == .images(nil)) { choose(.images(nil)) },
                    .choice("JPEG", chosen: current == .images(.jpeg)) { choose(.images(.jpeg)) }]
        }
    }

    private static func soundOnly(_ current: MediaResult, sound: SoundFormat, choose: @escaping (MediaResult) -> Void) -> [MenuLine] {
        let chosen = if case .sound = current { true } else { false }
        let format = if case .sound(let format) = current { format } else { sound }
        return [.choice("Sound only · \(format.title)", chosen: chosen) { choose(.sound(format)) }]
    }
}

// MARK: - A piece of work

/// Where a piece of work stands. Every row of every Media tool reads these.
enum MediaState: Equatable {
    /// Looking at what a link holds (Download).
    case preparing
    case waiting
    case running
    /// Made again after a change; its file stays as it was until then.
    case updating(URL)
    case done(URL)
    case failed(String)
    case cancelled
}

/// The picture of a row: the file itself, or the site's.
enum MediaPicture: Equatable {
    case none
    case file(URL)
    case web(URL)
}

/// One piece of work in a Media tool's list: a file to convert, a link to download. Each tool's
/// work is a subclass that says how to prepare it (`prepare`, if it needs to), how to do it
/// (`work`) and what it makes; the queue (MediaQueue) runs them all the same way.
@MainActor
class MediaJob: ObservableObject, Identifiable {
    let id: UUID
    /// The tab it is listed in.
    let tab: MediaKind
    @Published var title: String
    @Published var picture: MediaPicture
    @Published var state: MediaState
    /// 0…1 while it works, nil while the length is unknown.
    @Published var progress: Double?
    /// What it is doing, while it works ("Converting", "Downloading 720p").
    @Published var detail = ""
    /// A word on the last change ("Vietnamese subtitles unavailable"), shown once it is done.
    @Published var note: String?
    /// What it makes. Changed on its row (`change`), never by the tab's head after it has started.
    @Published var result: MediaResult
    /// What its file holds, once there is one: the result it goes back to if a change fails.
    var madeResult: MediaResult?
    weak var queue: MediaQueue?
    var task: Task<Void, Never>?
    /// Stopped to start over (a change while it worked): it waits for its turn again.
    var restarting = false

    init(id: UUID = UUID(), tab: MediaKind, title: String, picture: MediaPicture = .none, state: MediaState = .waiting,
         result: MediaResult) {
        self.id = id
        self.tab = tab
        self.title = title
        self.picture = picture
        self.state = state
        self.result = result
    }

    var isActive: Bool {
        switch state {
        case .preparing, .waiting, .running, .updating: true
        default: false
        }
    }

    var isRunning: Bool {
        switch state {
        case .running, .updating: true
        default: false
        }
    }

    var file: URL? {
        switch state {
        case .done(let file), .updating(let file): file
        default: nil
        }
    }

    // What each tool says (overridden)

    /// The web address it comes from (Copy Link).
    var link: String? { nil }
    /// The file it was made from, when there is one (Convert).
    var original: URL? { nil }
    /// Refused by its tab (it holds something else): its row only says where it goes.
    var refused = false
    /// Whether its row shows what it makes: not for what was refused.
    var showsResult: Bool { !refused }
    /// Whether it has to be looked at before it can wait for its turn.
    var needsPreparing: Bool { false }
    /// On the row once done: where it went, or what it holds.
    var doneText: String { file.map { $0.lastPathComponent } ?? "" }
    /// Whether its result can still change (its original, or its link, is there).
    var canChange: Bool { !refused }
    /// A change besides its result is waiting (Download: a video's subtitle or sound).
    var needsRemake: Bool { false }
    /// For the list kept between launches; nil: not kept.
    var entry: Data? { nil }

    /// How far the work is (0…1, nil: unknown), from the engine's threads.
    nonisolated var reportProgress: @Sendable (Double?) -> Void {
        { [weak self] value in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.progress = value } }
        }
    }

    /// Looks at what it is (Download: what the link holds). Ends waiting, failed, or replaced.
    func prepare() async {}
    /// Does the work (`result` into a file), reporting through `progress` and `detail`; throws a
    /// sentence for its row. Cancelled, it stops and leaves nothing half made.
    func work() async throws -> URL { throw MediaFailure("Nothing to do.") }
    /// Makes the result again after a change on a finished row; the previous file is replaced by the
    /// new one only once it is there. By default, the work again from the start.
    func remake() async throws -> URL { try await work() }
    /// When it leaves the list: anything Kanif kept for it (Download's subtitles).
    func forget() {}
    /// A sentence of `work`, kept on the row after a failure, for a button under it (Sign In).
    func failed(_ message: String) { state = .failed(message) }
    /// Its tab doesn't take it (it holds something else): the row says where it goes, and nothing more.
    func refuse(_ message: String) {
        state = .failed(message)
        refused = true
    }

    /// A change on its row: before its turn, it is simply what will come; while it works, it starts
    /// over; once done, it is made again, the file staying as it was until then.
    func change(to new: MediaResult) {
        guard new != result else { return }
        result = new
        queue?.changed(self)
    }
}

struct MediaFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - The queue

/// A Media tool's list and its queue: jobs listed in their tabs in the order they came, run in that
/// order, `parallel` at a time; looked at first if they need it (all at once, Download's links);
/// changed, cancelled, retried and removed the same way, whatever they are. The finished ones are
/// kept between launches (MediaHistory), until Clear finished.
@MainActor
final class MediaQueue: ObservableObject {
    @Published private(set) var jobs: [MediaJob] = []
    let tool: MediaTool
    let parallel: Int
    /// Writes the list kept between launches (set by the tool, which knows its jobs).
    var save: ([MediaJob]) -> Void = { _ in }

    /// Every Media tool's queue: the Dock icon sums them up.
    private static var all: [MediaQueue] = []
    /// What a tool has at work, for its row in the panel (set by Kanif).
    static var tell: (MediaTool, ToolWork) -> Void = { _, _ in }
    /// Whether any Media tool is at work, and stopping them all: before Kanif quits.
    static var anyRunning: Bool { all.contains(where: \.hasRunningJobs) }
    static func stopAll() { all.forEach { $0.cancelAll() } }

    init(tool: MediaTool, parallel: Int) {
        self.tool = tool
        self.parallel = parallel
        Self.all.append(self)
    }

    func jobs(in tab: MediaKind) -> [MediaJob] { jobs.filter { $0.tab == tab } }
    var hasRunningJobs: Bool { jobs.contains(where: \.isActive) }
    func hasFinishedJobs(in tab: MediaKind) -> Bool { jobs.contains { $0.tab == tab && !$0.isActive } }

    /// Developer aid (see DemoLists), and the list read back at launch: shown as they are.
    func show(_ jobs: [MediaJob]) {
        for job in jobs {
            job.queue = self
            if case .done = job.state, job.madeResult == nil { job.madeResult = job.result }
        }
        self.jobs = jobs
    }

    func add(_ new: [MediaJob]) {
        for job in new {
            job.queue = self
            jobs.append(job)
            if job.needsPreparing, job.state == .waiting { prepare(job) }
        }
        pump()
        persist()
    }

    /// A job that turned out to be several (a playlist): they take its place, in order, and are
    /// looked at one after the other, ahead of their turn, so their rows say what they are.
    func replace(_ job: MediaJob, with new: [MediaJob]) {
        guard let index = jobs.firstIndex(where: { $0 === job }) else { return }
        new.forEach { $0.queue = self }
        jobs.replaceSubrange(index...index, with: new)
        pump()
        Task {
            for next in new where next.state == .waiting && next.needsPreparing {
                prepare(next)
                await next.task?.value
            }
        }
    }

    private func prepare(_ job: MediaJob) {
        job.state = .preparing
        job.task = Task {
            await job.prepare()
            if job.state == .preparing { job.state = .waiting }
            job.task = nil
            pump()
        }
    }

    /// Starts the waiting jobs, oldest first, while fewer than `parallel` run.
    func pump() {
        while jobs.filter({ $0.state == .running }).count < parallel,
              let next = jobs.first(where: { $0.state == .waiting }) {
            next.state = .running
            next.progress = nil
            next.note = nil
            next.task = Task { await run(next) }
        }
        refresh()
    }

    private func run(_ job: MediaJob) async {
        let made = job.result
        do {
            let file = try await job.work()
            job.state = .done(file)
            job.madeResult = made
        } catch {
            finish(job, error)
        }
        job.progress = nil
        job.task = nil
        persist()
        pump()
        // Changed while it worked, in a way that didn't stop it: made again now.
        if case .done = job.state, job.result != made || job.needsRemake { remake(job) }
    }

    private func finish(_ job: MediaJob, _ error: Error) {
        if job.restarting {
            job.restarting = false
            job.state = .waiting
        } else if error is CancellationError || Task.isCancelled {
            if job.isActive { job.state = .cancelled }
        } else if job.isActive {
            job.failed(error.localizedDescription)
        }
    }

    /// A row's result changed (MediaJob.change).
    func changed(_ job: MediaJob) {
        switch job.state {
        case .running:
            job.restarting = true
            job.task?.cancel()
        case .done:
            remake(job)
        case .failed, .cancelled:
            retry(job)
        default:
            break // preparing or waiting: comes as chosen; updating: made again once it ends
        }
        persist()
    }

    /// Makes a finished job again, beside the queue: its file stays until the new one is there.
    private func remake(_ job: MediaJob) {
        guard case .done(let old) = job.state, job.canChange else { return }
        let wanted = job.result
        job.state = .updating(old)
        job.progress = nil
        job.note = nil
        job.task = Task {
            do {
                let file = try await job.remake()
                if file != old, FileManager.default.fileExists(atPath: file.path) {
                    try? FileManager.default.trashItem(at: old, resultingItemURL: nil)
                }
                job.state = .done(file)
                job.madeResult = wanted
            } catch {
                // The file stays as it was, and so does what its row says it holds.
                job.state = .done(old)
                if job.result == wanted, let made = job.madeResult { job.result = made }
                if !(error is CancellationError) { job.note = error.localizedDescription }
            }
            job.progress = nil
            job.task = nil
            persist()
            refresh()
            if case .done = job.state, job.result != wanted || job.needsRemake { remake(job) }
        }
        refresh()
    }

    func cancel(_ job: MediaJob) {
        switch job.state {
        case .updating(let file):
            job.task?.cancel()
            job.state = .done(file)
        default:
            guard job.isActive else { return }
            job.state = .cancelled
            job.task?.cancel()
        }
        pump()
        persist()
    }

    /// A job that failed or was canceled, again: looked at again if it needs it.
    func retry(_ job: MediaJob) {
        switch job.state {
        case .failed, .cancelled: break
        default: return
        }
        job.note = nil
        job.state = .waiting
        if job.needsPreparing { prepare(job) }
        pump()
    }

    /// One finished job leaves the list (its file stays where it is).
    func remove(_ job: MediaJob) {
        guard !job.isActive else { return }
        job.forget()
        jobs.removeAll { $0 === job }
        persist()
    }

    func clearFinished(in tab: MediaKind) {
        let gone = jobs.filter { $0.tab == tab && !$0.isActive }
        gone.forEach { $0.forget() }
        jobs.removeAll { job in gone.contains { $0 === job } }
        persist()
    }

    func cancelAll() { jobs.filter(\.isActive).forEach { cancel($0) } }

    func persist() { save(jobs) }

    /// The tool's row in the panel (ToolWork) and Kanif's Dock icon, for all the tools together:
    /// how many are left, how far along, whether one failed.
    func refresh() {
        objectWillChange.send()
        Self.tell(tool, work(of: jobs))
        let all = Self.all.flatMap(\.jobs)
        let running = all.filter(\.isRunning).map { $0.progress ?? 0 }
        let active = all.filter(\.isActive)
        DockProgress.update(fraction: running.isEmpty ? (active.isEmpty ? nil : 0) : running.reduce(0, +) / Double(running.count),
                            remaining: active.count, failed: all.contains { if case .failed = $0.state { $0.canChange } else { false } })
    }

    private func work(of jobs: [MediaJob]) -> ToolWork {
        let running = jobs.filter(\.isRunning).map { $0.progress ?? 0 }
        return ToolWork(remaining: jobs.filter(\.isActive).count,
                        fraction: running.isEmpty ? nil : running.reduce(0, +) / Double(running.count),
                        failed: jobs.contains { if case .failed = $0.state { $0.canChange } else { false } })
    }
}

// MARK: - The list kept between launches

/// A file of a kept list, found again after a move (same disk).
struct SavedFile: Codable, Equatable {
    var url: URL
    var bookmark: Data?

    init(_ url: URL) {
        self.url = url
        bookmark = try? url.bookmarkData()
    }

    /// Where it is now, nil if it is gone.
    var current: URL? {
        if let bookmark {
            var stale = false
            if let moved = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale),
               FileManager.default.fileExists(atPath: moved.path) { return moved }
        }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

/// A Media tool's list, kept between launches in its folder of Application Support (MediaTool):
/// what each finished job holds, as the tool writes it, and a folder per job for what Kanif keeps
/// for it. Developer aid: `--history-folder <path>` keeps a check's list away from the real one.
struct MediaHistory {
    let folder: URL

    init(_ tool: MediaTool) {
        let arguments = DeveloperAids.arguments
        if let index = arguments.firstIndex(of: "--history-folder"), index + 1 < arguments.count {
            folder = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
        } else {
            folder = tool.supportFolder
        }
    }

    init(folder: URL) { self.folder = folder }

    private var list: URL { folder.appendingPathComponent("history.json") }

    func itemFolder(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString, isDirectory: true) }

    func load() -> [Data] {
        guard let data = try? Data(contentsOf: list),
              let entries = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return entries.compactMap { try? JSONSerialization.data(withJSONObject: $0) }
    }

    func save(_ entries: [Data]) {
        let objects = entries.compactMap { try? JSONSerialization.jsonObject(with: $0) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: objects) { try? data.write(to: list, options: .atomic) }
    }

    func forget(_ id: UUID) { try? FileManager.default.removeItem(at: itemFolder(id)) }
}

extension MediaQueue {
    /// Developer aid: `--change '<result as JSON>'` changes the first job of the tab on show as its
    /// row's menu would, once it is done: `{"sound":{"_0":"m4a"}}`, `{"video":{"_0":"gif","height":240}}`.
    func changeFirstWhenDone(in tab: @escaping @MainActor () -> MediaKind) {
        let arguments = DeveloperAids.arguments
        guard let index = arguments.firstIndex(of: "--change"), index + 1 < arguments.count,
              let result = try? JSONDecoder().decode(MediaResult.self, from: Data(arguments[index + 1].utf8)) else { return }
        Task { @MainActor in
            for _ in 0..<600 {
                try? await Task.sleep(for: .milliseconds(500))
                if let job = jobs(in: tab()).first, case .done = job.state {
                    job.change(to: result)
                    return
                }
            }
        }
    }
}
