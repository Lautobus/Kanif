import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Preferences (Settings…, ⌘,)

enum DownloadKind: String, CaseIterable, Identifiable {
    case video, audio
    var id: String { rawValue }
    var title: String {
        switch self {
        case .video: "Video"
        case .audio: "Audio Only (M4A)"
        }
    }
}

enum DownloadQuality: Int, CaseIterable, Identifiable {
    case best = 0, uhd = 2160, qhd = 1440, fullHD = 1080, hd = 720, sd = 480
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .best: "Best Available"
        case .uhd: "4K (2160p)"
        default: "\(rawValue)p"
        }
    }
}

enum AudioLanguage: String, CaseIterable, Identifiable {
    case original = "", fr, en, es, de, it, nl, pt, ja
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: "Original Language"
        case .fr: "French"
        case .en: "English"
        case .es: "Spanish"
        case .de: "German"
        case .it: "Italian"
        case .nl: "Dutch"
        case .pt: "Portuguese"
        case .ja: "Japanese"
        }
    }
}

/// The subtitle shown when a new video opens; every subtitle is in the file anyway.
enum DefaultSubtitle: String, CaseIterable, Identifiable {
    case en, fr, es, de, it, nl, pt, ja, none = ""
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "None"
        default: languageName(rawValue)
        }
    }
}

enum SubtitleMode: String, CaseIterable, Identifiable {
    case embedded, file
    var id: String { rawValue }
    var title: String {
        switch self {
        case .embedded: "Embedded in the Video"
        case .file: "Separate .srt Files"
        }
    }
}

/// What a new video starts with, until it is changed on its row.
enum DownloadStart: String, CaseIterable, Identifiable {
    case last, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .last: "My Last Choice"
        case .settings: "These Settings"
        }
    }
}

/// Default choices for every download, read when a download starts.
struct DownloadPreferences: Equatable {
    enum Key {
        static let kind = "download.kind"
        static let quality = "download.quality"
        static let compatible = "download.compatible"
        static let language = "download.language"
        static let defaultSubtitle = "download.defaultSubtitle"
        static let autoSubtitles = "download.autoSubtitles"
        static let subtitleMode = "download.subtitleMode"
        static let playlist = "download.playlist"
        static let folder = "download.folder"
        static let start = "download.start"
        static let lastChoice = "download.lastChoice"
        static let keepList = "download.keepList"
    }

    static let defaults: [String: Any] = [
        Key.kind: DownloadKind.video.rawValue,
        Key.quality: DownloadQuality.fullHD.rawValue,
        Key.compatible: true,
        Key.language: AudioLanguage.original.rawValue,
        Key.defaultSubtitle: DefaultSubtitle.en.rawValue,
        Key.autoSubtitles: false,
        Key.subtitleMode: SubtitleMode.embedded.rawValue,
        Key.playlist: false,
        Key.folder: "",
        Key.start: DownloadStart.last.rawValue,
        Key.keepList: true,
    ]

    var kind: DownloadKind
    var quality: DownloadQuality
    var compatible: Bool
    var language: AudioLanguage
    var defaultSubtitle: DefaultSubtitle
    var autoSubtitles: Bool
    var subtitleMode: SubtitleMode
    var wholePlaylist: Bool
    var folderPath: String
    var start: DownloadStart
    var keepList: Bool

    /// Registered once: registering posts UserDefaults.didChangeNotification, so doing it on every
    /// read would loop with any view that re-reads the preferences on that notification.
    private static let registration: Void = UserDefaults.standard.register(defaults: defaults)

    static func current() -> DownloadPreferences {
        _ = registration
        let d = UserDefaults.standard
        return DownloadPreferences(
            kind: DownloadKind(rawValue: d.string(forKey: Key.kind) ?? "") ?? .video,
            quality: DownloadQuality(rawValue: d.integer(forKey: Key.quality)) ?? .fullHD,
            compatible: d.bool(forKey: Key.compatible),
            language: AudioLanguage(rawValue: d.string(forKey: Key.language) ?? "") ?? .original,
            defaultSubtitle: DefaultSubtitle(rawValue: d.string(forKey: Key.defaultSubtitle) ?? "en") ?? .en,
            autoSubtitles: d.bool(forKey: Key.autoSubtitles),
            subtitleMode: SubtitleMode(rawValue: d.string(forKey: Key.subtitleMode) ?? "") ?? .embedded,
            wholePlaylist: d.bool(forKey: Key.playlist),
            folderPath: d.string(forKey: Key.folder) ?? "",
            start: DownloadStart(rawValue: d.string(forKey: Key.start) ?? "") ?? .last,
            keepList: d.bool(forKey: Key.keepList)
        )
    }

    static var downloadsFolder: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }

    var folder: URL { folderPath.isEmpty ? Self.downloadsFolder : URL(fileURLWithPath: folderPath, isDirectory: true) }

    var options: DownloadOptions {
        DownloadOptions(compatible: compatible, separateSubtitles: subtitleMode == .file,
                        automaticSubtitles: autoSubtitles ? ["fr", "en"] : nil)
    }

    /// What the settings ask for, before seeing a video.
    var settingsWish: VideoChoice {
        VideoChoice(height: quality == .best ? nil : quality.rawValue,
                    audios: language == .original ? [] : [language.rawValue],
                    subtitle: defaultSubtitle == .none ? nil : defaultSubtitle.rawValue)
    }

    /// The last choice made on a row, in the same terms (an empty audio list: the original sound).
    static var lastChoice: VideoChoice? {
        get { UserDefaults.standard.data(forKey: Key.lastChoice).flatMap { try? JSONDecoder().decode(VideoChoice.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.lastChoice) }
    }

    /// What a new video starts with.
    func startingChoice(for offer: VideoOffer) -> VideoChoice {
        ((start == .last ? Self.lastChoice : nil) ?? settingsWish).fitted(to: offer)
    }
}

// MARK: - Downloads

/// Downloads the videos of web pages with the bundled yt-dlp (and ffmpeg to join picture and
/// sound). Any text with links becomes one job per link; a playlist becomes one job per video.
/// Two downloads run at a time, the others wait their turn in order. Every video starts at once
/// with a default choice (quality, audio languages, subtitles); the menus on its row change it,
/// before, during or after the download (DownloadPipeline.swift). The list is kept between
/// launches until "Clear finished".
@MainActor
final class VideoDownloader: ObservableObject {
    static let shared = VideoDownloader()
    static let parallel = 2

    @Published private(set) var jobs: [DownloadJob] = []
    /// Developer aid: `--history-folder <path>` keeps a check's list away from the real one.
    private let history = DeveloperAids.arguments.firstIndex(of: "--history-folder")
        .flatMap { $0 + 1 < DeveloperAids.arguments.count ? DownloadHistory(folder: URL(fileURLWithPath: DeveloperAids.arguments[$0 + 1])) : nil }
        ?? DownloadHistory.standard
    /// Describing the videos of a playlist ahead of their turn, so their menus show at once.
    private var describing: Task<Void, Never>?

    var hasRunningJobs: Bool { jobs.contains { $0.isActive } }
    var hasFinishedJobs: Bool { jobs.contains { !$0.isActive } }

    private init() {
        if DownloadPreferences.current().keepList {
            jobs = history.load().map(DownloadJob.init(entry:))
            // A video whose file is gone can't change any more: its own folder goes, its row says why.
            jobs.filter { if case .failed = $0.state { true } else { false } }.forEach { history.forget($0.id) }
        } else {
            history.clear()
        }
    }

    // MARK: Links

    /// Only web pages: an http(s) address with a host. Anything else (a file, another scheme, text
    /// starting with "-") never reaches yt-dlp.
    nonisolated static func isWebLink(_ link: String) -> Bool {
        guard let url = URL(string: link), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty else { return false }
        return true
    }

    /// Every http(s) link in a text, in order, without duplicates.
    nonisolated static func links(in text: String) -> [String] {
        let pattern = #"https?://[^\s<>"'()\[\]]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var seen = Set<String>()
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            let link = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
            return seen.insert(link).inserted ? link : nil
        }
    }

    /// The links currently in the clipboard (a link, or any text containing links).
    static func links(in pasteboard: NSPasteboard) -> [String] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] {
            let web = urls.map(\.absoluteString).filter(isWebLink)
            if !web.isEmpty { return web }
        }
        return links(in: pasteboard.string(forType: .string) ?? "")
    }

    /// Links in dropped or opened files: text files, .webloc. Local files only; a .webloc counts
    /// only if it points to a web page.
    nonisolated static func links(inFiles files: [URL]) -> [String] {
        files.filter(\.isFileURL).flatMap { file -> [String] in
            if file.pathExtension.lowercased() == "webloc" {
                guard let plist = NSDictionary(contentsOf: file), let url = plist["URL"] as? String,
                      isWebLink(url) else { return [] }
                return [url]
            }
            return links(in: (try? String(contentsOf: file, encoding: .utf8)) ?? "")
        }
    }

    /// The bundled tools, with the sign-in of the link's site if Download Video has one: its
    /// cookies go to a file for this work only, removed after it.
    private func withTools<T>(for link: String, _ work: (DownloadTools) async throws -> T) async throws -> T {
        var tools = DownloadTools(ytDlp: try BundledTools.ytDlp(), ffmpeg: try BundledTools.ffmpeg())
        let cookies = await SignIns.cookiesFile(for: link)
        defer { if let cookies { try? FileManager.default.removeItem(at: cookies) } }
        if let cookies {
            tools.cookies = cookies
            tools.userAgent = SignIns.userAgent
        }
        return try await work(tools)
    }

    // MARK: Queue

    /// Adds every new link; returns the jobs added.
    @discardableResult
    func add(_ links: [String]) -> [DownloadJob] {
        let known = Set(jobs.filter(\.isActive).map(\.link))
        let fresh = links.filter { Self.isWebLink($0) && !known.contains($0) }.map { DownloadJob(link: $0) }
        for job in fresh {
            jobs.append(job)
            job.task = Task { await resolve(job) }
        }
        return fresh
    }

    /// Asks yt-dlp what the link holds: one video (and what it offers), or a playlist to expand
    /// into one job per video.
    private func resolve(_ job: DownloadJob) async {
        let preferences = DownloadPreferences.current()
        do {
            let info = try await withTools(for: job.link) {
                try await DownloadPipeline.describe(job.link, playlist: preferences.wholePlaylist, tools: $0)
            }
            guard case .resolving = job.state else { return } // cancelled meanwhile
            if info["_type"] as? String == "playlist" {
                expand(job, info: info)
            } else {
                job.described(info, preferences: preferences)
                job.state = .waiting
            }
        } catch is CancellationError {
            return
        } catch {
            guard case .resolving = job.state else { return }
            job.failed(error.localizedDescription)
        }
        pump()
    }

    /// A playlist: its videos take the job's place, in order. Each is described when it starts.
    private func expand(_ job: DownloadJob, info: [String: Any]) {
        let entries = (info["entries"] as? [[String: Any]] ?? []).compactMap { entry -> (String, String)? in
            guard let link = entry["webpage_url"] as? String ?? entry["url"] as? String, Self.isWebLink(link) else { return nil }
            return (link, entry["title"] as? String ?? link)
        }
        guard !entries.isEmpty else {
            job.state = .failed("No video found at this address.")
            return
        }
        let name = info["title"] as? String ?? "Playlist"
        let known = Set(jobs.filter(\.isActive).map(\.link))
        let videos = entries.enumerated().compactMap { index, entry -> DownloadJob? in
            guard !known.contains(entry.0) else { return nil }
            let video = DownloadJob(link: entry.0)
            video.title = "\(name) · \(index + 1) of \(entries.count)"
            video.playlistTitle = entry.1
            video.state = .waiting
            return video
        }
        if let index = jobs.firstIndex(where: { $0 === job }) {
            jobs.replaceSubrange(index...index, with: videos)
        }
        describeAhead()
    }

    /// The waiting videos of a playlist, described one after the other in the background: their
    /// menus show before their turn comes.
    private func describeAhead() {
        guard describing == nil else { return }
        describing = Task {
            while let job = jobs.first(where: { if case .waiting = $0.state { $0.offer == nil && !$0.describeFailed } else { false } }) {
                let preferences = DownloadPreferences.current()
                guard let info = try? await withTools(for: job.link, { try await DownloadPipeline.describe(job.link, playlist: false, tools: $0) }) else {
                    job.describeFailed = true
                    continue
                }
                if job.offer == nil { job.described(info, preferences: preferences) }
            }
            describing = nil
        }
    }

    /// Starts waiting jobs, oldest first, while fewer than two run.
    private func pump() {
        while jobs.filter({ if case .running = $0.state { true } else { false } }).count < Self.parallel,
              let next = jobs.first(where: { if case .waiting = $0.state { true } else { false } }) {
            next.state = .running
            next.task = Task { await download(next) }
        }
        refreshDock()
        if !hasRunningJobs { ToolAppDelegate.workDidFinish() }
    }

    private func download(_ job: DownloadJob) async {
        let preferences = DownloadPreferences.current()
        job.progress = nil
        job.detail = "Starting…"
        do { try await withTools(for: job.link) { tools in
            try? FileManager.default.createDirectory(at: preferences.folder, withIntermediateDirectories: true)
            if preferences.kind == .audio {
                let arguments = YtDlp.audioOnly(job.link, language: preferences.language == .original ? nil : preferences.language.rawValue,
                                                ffmpegFolder: tools.ffmpegFolder,
                                                output: preferences.folder.path + "/%(title).150B [%(id)s].%(ext)s")
                let fetched = try await DownloadPipeline.fetch(arguments, what: nil, tools: tools, report: job.reporter)
                job.state = .done(fetched.file)
            } else {
                // Described again if it has been waiting long: the site's addresses expire.
                if job.info == nil || job.describedAt.map({ Date().timeIntervalSince($0) > 600 }) ?? true {
                    job.described(try await DownloadPipeline.describe(job.link, playlist: false, tools: tools), preferences: preferences)
                }
                guard let info = job.info, let offer = job.offer, let choice = job.choice else {
                    throw DownloadFailure(message: "No video found at this address.")
                }
                let video = try await DownloadPipeline.download(link: job.link, info: info, offer: offer, choice: choice,
                                                                options: preferences.options, destination: preferences.folder,
                                                                folder: history.videoFolder(job.id), tools: tools, report: job.reporter)
                job.finished(video, wanted: choice)
                noteMissingSubtitle(job, wanted: choice, got: video)
            }
        } } catch {
            if job.restarting {
                job.restarting = false
                job.state = .waiting
            } else if !(error is CancellationError), case .running = job.state {
                job.failed(error.localizedDescription)
            }
        }
        job.task = nil
        save()
        pump()
        // A change made during the download.
        if let wanted = job.choice, let video = job.video, wanted != video.choice { update(job) }
    }

    // MARK: Choices

    /// A menu of the row changed the choice. Before the download, it is simply what will come;
    /// during it, a new quality starts over and the rest waits for the end; after it, the file is
    /// written again, fetching only what is missing.
    func change(_ job: DownloadJob, to choice: VideoChoice) {
        guard let offer = job.offer, choice != job.choice else { return }
        let before = job.choice
        job.choice = choice
        remember(choice, offer: offer)
        switch job.state {
        case .running where choice.height != before?.height:
            job.restarting = true
            job.task?.cancel()
        case .done:
            update(job)
        default:
            break // waiting: comes as chosen; running or updating: applied when it ends
        }
    }

    /// "My last choice": the choice, in terms that fit the next video. Its own sound (the
    /// original, whatever its language) is kept as "the original".
    private func remember(_ choice: VideoChoice, offer: VideoOffer) {
        var last = choice
        if choice.audios == offer.original.map({ [$0.key] }) { last.audios = [] }
        DownloadPreferences.lastChoice = last
    }

    private func update(_ job: DownloadJob) {
        guard case .done(let file) = job.state, let video = job.video, let wanted = job.choice else { return }
        let options = DownloadPreferences.current().options
        job.state = .updating(file)
        job.progress = nil
        job.detail = "Updating…"
        job.note = nil
        job.task = Task {
            do {
                let changed = try await withTools(for: video.link) {
                    try await DownloadPipeline.change(video, to: wanted, options: options, tools: $0, report: job.reporter)
                }
                job.finished(changed, wanted: wanted)
                noteMissingSubtitle(job, wanted: wanted, got: changed)
            } catch {
                job.state = .done(video.file)
                if job.choice == wanted { job.choice = video.choice }
                if !(error is CancellationError) { job.note = error.localizedDescription }
            }
            job.task = nil
            save()
            refreshDock()
            // Changed again meanwhile.
            if case .done = job.state, let again = job.choice, let now = job.video, again != now.choice, again != wanted { update(job) }
        }
        refreshDock()
    }

    /// The subtitle asked to show couldn't be fetched (the site failed, or yt-dlp couldn't read it).
    private func noteMissingSubtitle(_ job: DownloadJob, wanted: VideoChoice, got video: DownloadedVideo) {
        guard let key = wanted.subtitle, video.choice.subtitle == nil else { return }
        job.note = "\(video.offer.subtitle(key)?.name ?? key) subtitles unavailable"
    }

    func cancel(_ job: DownloadJob) {
        switch job.state {
        case .updating(let file):
            // The file stays as it was.
            job.task?.cancel()
            job.state = .done(file)
            job.choice = job.video?.choice
        default:
            guard job.isActive else { return }
            job.state = .cancelled
            job.task?.cancel()
        }
        pump()
    }

    /// One finished video leaves the list (its file stays where it is).
    func remove(_ job: DownloadJob) {
        guard !job.isActive else { return }
        history.forget(job.id)
        jobs.removeAll { $0 === job }
        save()
    }

    /// After signing in: the video is looked for again, and downloads if it can.
    func retry(_ job: DownloadJob) {
        guard case .failed = job.state else { return }
        job.signInHelps = false
        job.describeFailed = false
        job.state = .resolving
        job.task = Task { await resolve(job) }
    }

    func clearFinished() {
        jobs.filter { !$0.isActive }.forEach { history.forget($0.id) }
        jobs.removeAll { !$0.isActive }
        save()
    }

    func cancelAll() { jobs.filter(\.isActive).forEach { cancel($0) } }

    /// The finished videos, kept for the next launch.
    private func save() {
        guard DownloadPreferences.current().keepList else { return }
        history.save(jobs.compactMap(\.entry))
    }

    private func refreshDock() {
        objectWillChange.send() // the status line counts the jobs by state
        let active = jobs.filter(\.isActive)
        let running = jobs.compactMap { job -> Double? in
            switch job.state {
            case .running, .updating: job.progress ?? 0
            default: nil
            }
        }
        let failed = jobs.contains { if case .failed = $0.state { true } else { false } }
        DockProgress.update(fraction: running.isEmpty ? (active.isEmpty ? nil : 0) : running.reduce(0, +) / Double(running.count),
                            remaining: active.count, failed: failed)
    }
}

@MainActor
final class DownloadJob: ObservableObject, Identifiable {
    enum State {
        case resolving
        case waiting
        case running
        /// The file is being written again after a change (it stays as it was until then).
        case updating(URL)
        case done(URL)
        case failed(String)
        case cancelled
    }

    let id: UUID
    let link: String
    @Published var title: String
    /// For a video of a playlist: its own title (the row shows « Playlist · 2 of 12 »).
    @Published var playlistTitle: String?
    @Published var thumbnail: URL?
    @Published var progress: Double?
    @Published var detail = "Downloading ·"
    @Published var state: State = .resolving
    /// What the video offers, once described.
    @Published private(set) var offer: VideoOffer?
    /// What the file will hold (or holds, once done).
    @Published var choice: VideoChoice?
    /// A word on the last change ("Vietnamese subtitles unavailable").
    @Published var note: String?
    /// The downloaded video, what its file holds.
    private(set) var video: DownloadedVideo?
    private(set) var info: [String: Any]?
    private(set) var describedAt: Date?
    var task: Task<Void, Never>?
    /// Cancelled to start over with another quality.
    var restarting = false
    /// Couldn't be described ahead of its turn: tried again when it starts.
    var describeFailed = false
    /// Failed for want of an account on the site: the row offers to sign in.
    @Published var signInHelps = false

    func failed(_ message: String) {
        state = .failed(message)
        signInHelps = SignIns.helps(message)
    }

    var isActive: Bool {
        switch state {
        case .resolving, .waiting, .running, .updating: true
        default: false
        }
    }

    var file: URL? {
        switch state {
        case .done(let file), .updating(let file): file
        default: nil
        }
    }

    init(link: String) {
        id = UUID()
        self.link = link
        title = URL(string: link)?.host ?? link
    }

    init(entry: DownloadHistory.Entry) {
        id = entry.id
        link = entry.link
        title = entry.title
        thumbnail = entry.thumbnail.flatMap(URL.init(string:))
        video = entry.video
        offer = entry.video?.offer
        choice = entry.video?.choice
        state = FileManager.default.fileExists(atPath: entry.file.path) ? .done(entry.file) : .failed("The video is no longer in its folder.")
    }

    var entry: DownloadHistory.Entry? {
        guard let file else { return nil }
        return DownloadHistory.Entry(id: id, title: playlistTitle ?? title, thumbnail: thumbnail?.absoluteString, link: link,
                                     file: video?.file ?? file, video: video)
    }

    /// yt-dlp's description of the video: what it offers, and the choice it starts with.
    func described(_ info: [String: Any], preferences: DownloadPreferences) {
        self.info = info
        describedAt = Date()
        guard let offer = VideoOffer(info: info, compatible: preferences.compatible,
                                     automatic: preferences.options.automaticSubtitles) else { return }
        self.offer = offer
        if playlistTitle == nil { title = offer.title } else { playlistTitle = offer.title }
        thumbnail = offer.thumbnail.flatMap(URL.init(string:))
        // A choice made on the row before this (re)description stays, fitted to what is offered.
        choice = choice?.fitted(to: offer) ?? preferences.startingChoice(for: offer)
    }

    /// The file holds `video.choice`: what was `wanted`, less what the site couldn't give. A
    /// choice changed meanwhile stays, to apply next.
    func finished(_ video: DownloadedVideo, wanted: VideoChoice) {
        self.video = video
        if choice == nil || choice == wanted { choice = video.choice }
        state = .done(video.file)
        progress = nil
    }

    /// Where the download stands, from the pipeline's threads.
    nonisolated var reporter: @Sendable (DownloadStage) -> Void {
        { [weak self] stage in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(stage) } }
        }
    }

    private func show(_ stage: DownloadStage) {
        let updating = if case .updating = state { true } else { false }
        switch stage {
        case .preparing:
            progress = nil
            detail = updating ? "Updating…" : "Starting…"
        case .downloading(let what, let fraction):
            progress = fraction
            let thing = what.map { "Downloading \($0)" } ?? "Downloading"
            detail = (updating ? "Updating · " + thing.lowercased() : thing) + " ·"
        case .finishing:
            progress = nil
            detail = updating ? "Updating…" : "Finishing…"
        }
    }
}

// MARK: - Window

struct DownloaderWindow: View {
    @ObservedObject private var downloader = VideoDownloader.shared
    @ObservedObject private var settings = ToolSettings.shared
    @State private var text = ""
    @State private var autoFilled: String?
    @State private var targeted = false
    @State private var preferences = DownloadPreferences.current()
    @FocusState private var fieldFocused: Bool
    /// The head's band, empty while the settings show (see BandStage).
    @State private var band = BandStage(empty: ToolSettings.shared.showing)

    private var links: [String] { VideoDownloader.links(in: text) }

    var body: some View {
        VStack(spacing: 0) {
            HeadStrip(stage: band) {
                HStack(spacing: 8) {
                    field
                    Button(links.count > 1 ? "Download \(links.count)" : "Download", action: submit)
                        .buttonStyle(KanifButtonStyle())
                        .keyboardShortcut(.defaultAction)
                        .disabled(links.isEmpty)
                        .opacity(links.isEmpty ? 0.45 : 1)
                }
            }
            SettingsSwap(showing: settings.showing, band: $band) {
                CappedScroll(maxHeight: 520) { DownloadSettings() }
            } content: {
                list
            }
        }
        .frame(width: KanifUI.width)
        .background(KanifUI.bodyColor)
        .background(KanifWindowStyle())
        .toolbar { ToolbarItem(placement: .primaryAction) { GearButton() } }
        .onDrop(of: [.url, .fileURL, .plainText], isTargeted: $targeted, perform: receive)
        // New links (typed, dropped, sent to the Dock icon): back from the settings to the list.
        .onChange(of: downloader.jobs.count) { old, new in if new > old { settings.showing = false } }
        .onAppear(perform: fillFromClipboard)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            fillFromClipboard()
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            let latest = DownloadPreferences.current()
            if latest != preferences { preferences = latest }
        }
    }

    /// The links at work, or the instructions while there are none.
    @ViewBuilder private var list: some View {
        if downloader.jobs.isEmpty {
            EmptyDropState(symbol: "arrow.down.circle", title: "Paste a link above",
                           message: "One link, a list of links or a playlist. You can also drop links or a text file here, or on this tool's Dock icon.",
                           linkTitle: "Paste from the Clipboard", targeted: targeted) { pasteFromClipboard() }
                .padding(.vertical, 12)
        } else {
            CappedScroll(maxHeight: 392) {
                GlideList(items: downloader.jobs) { DownloadRow(job: $0) }
                    .padding(.vertical, 8)
            }
            StatusLine(text: statusText, actionTitle: downloader.hasFinishedJobs ? "Clear finished" : nil) {
                downloader.clearFinished()
            }
        }
    }

    private var field: some View {
        HStack(spacing: 6) {
            TextField("Paste one or more video links", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($fieldFocused)
                .onSubmit(submit)
            if let tag {
                Text(tag)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(KanifUI.hover))
                    .fixedSize()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(KanifUI.bodyColor))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .strokeBorder(fieldFocused ? Color.primary.opacity(0.35) : KanifUI.lineColor, lineWidth: 1))
        .animation(KanifUI.fast, value: fieldFocused)
    }

    private var tag: String? {
        if links.count > 1 { return "\(links.count) links" }
        if let autoFilled, text == autoFilled, !text.isEmpty { return "From clipboard" }
        return nil
    }

    private var statusText: String {
        let jobs = downloader.jobs
        let running = jobs.filter { switch $0.state { case .running, .updating: true; default: false } }.count
        let waiting = jobs.filter { switch $0.state { case .waiting, .resolving: true; default: false } }.count
        var parts = [counted(jobs.count, "video")]
        if running > 0 { parts.append("\(running) downloading") }
        if waiting > 0 { parts.append("\(waiting) waiting") }
        if running == 0 && waiting == 0 {
            parts.append("saved to \(FileManager.default.displayName(atPath: preferences.folder.path))")
        }
        return parts.joined(separator: " · ")
    }

    /// Offers the copied link(s), without overwriting what the user typed.
    private func fillFromClipboard() {
        let copied = VideoDownloader.links(in: .general)
        guard !copied.isEmpty else { return }
        let joined = copied.joined(separator: " ")
        if text.isEmpty || text == autoFilled {
            text = joined
            autoFilled = joined
        }
    }

    private func pasteFromClipboard() {
        let copied = VideoDownloader.links(in: .general)
        if copied.isEmpty { NSSound.beep() } else { downloader.add(copied) }
    }

    private func submit() {
        guard !links.isEmpty else { return }
        downloader.add(links)
        text = ""
        autoFilled = nil
    }

    private func receive(_ providers: [NSItemProvider]) -> Bool {
        let add: @Sendable ([String]) -> Void = { links in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if VideoDownloader.shared.add(links).isEmpty { NSSound.beep() }
                }
            }
        }
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                    if let url = (object as? NSURL) as URL? { add(VideoDownloader.links(inFiles: [url])) }
                }
            } else if provider.canLoadObject(ofClass: NSURL.self) {
                _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                    if let text = (object as? NSURL)?.absoluteString { add(VideoDownloader.links(in: text)) }
                }
            } else if provider.canLoadObject(ofClass: NSString.self) {
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    if let text = object as? NSString { add(VideoDownloader.links(in: text as String)) }
                }
            }
        }
        return !providers.isEmpty
    }
}

/// One video: its state, and under it, as soon as the video is described, the menus of its
/// choices (quality, subtitles, audio), before, during and after the download.
struct DownloadRow: View {
    @ObservedObject var job: DownloadJob

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            if case .failed = job.state, job.signInHelps, let site = SignIns.site(of: job.link) {
                Button("Sign In to \(site)…") {
                    SignIns.open(job.link) { VideoDownloader.shared.retry(job) }
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
                .padding(.leading, 68)
                .padding(.bottom, 10)
            }
            if showsChoices {
                ChoiceBar(job: job)
                    .padding(.leading, 68) // under the title: thumbnail 56 + 12
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
        }
        .animation(KanifUI.moderate, value: showsChoices)
        .contextMenu {
            if let file = job.file {
                Button("Open") { NSWorkspace.shared.open(file) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                Divider()
            }
            Button("Copy Link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(job.link, forType: .string)
            }
            if job.isActive {
                Button("Cancel") { VideoDownloader.shared.cancel(job) }
            } else {
                if case .failed = job.state, let site = SignIns.site(of: job.link) {
                    Button("Sign In to \(site)…") { SignIns.open(job.link) { VideoDownloader.shared.retry(job) } }
                }
                Button("Remove from List") { VideoDownloader.shared.remove(job) }
            }
        }
    }

    private var showsChoices: Bool {
        guard job.offer != nil, job.choice != nil else { return false }
        switch job.state {
        case .failed, .cancelled: return false
        default: return true
        }
    }

    private var cancel: (symbol: String, help: String, run: () -> Void) {
        ("xmark.circle.fill", "Cancel", { VideoDownloader.shared.cancel(job) })
    }

    /// The same cross once it's over: the row leaves the list, the file stays.
    private var remove: (symbol: String, help: String, run: () -> Void) {
        ("xmark.circle.fill", "Remove from List", { VideoDownloader.shared.remove(job) })
    }

    @ViewBuilder private var content: some View {
        switch job.state {
        case .resolving:
            JobRowView(title: job.title, status: "Looking for the video…", indeterminate: true, action: cancel) { thumb }
        case .waiting:
            JobRowView(title: job.title, status: job.playlistTitle.map { "Waiting · \($0)" } ?? "Waiting", action: cancel) { thumb }
        case .running, .updating:
            if let progress = job.progress {
                JobRowView(title: job.title, status: job.detail, progress: progress, action: cancel) { thumb }
            } else {
                JobRowView(title: job.title, status: job.detail, indeterminate: true, action: cancel) { thumb }
            }
        case .done(let file):
            JobRowView(title: job.title, status: job.note ?? "Saved to \(FileManager.default.displayName(atPath: file.deletingLastPathComponent().path))",
                       tone: job.note == nil ? .done : .normal, action: remove) { thumb }
                .onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() }
        case .failed(let message):
            JobRowView(title: job.title, status: message, tone: .failed, action: remove) { thumb }
        case .cancelled:
            JobRowView(title: job.title, status: "Canceled", action: remove) { thumb }
        }
    }

    private var thumb: some View { RemoteThumbnail(url: job.thumbnail) }
}

/// The menus of a video's row: quality, subtitles, audio. What the video offers, its sizes,
/// and once downloaded, what a change would fetch.
struct ChoiceBar: View {
    @ObservedObject var job: DownloadJob

    var body: some View {
        if let offer = job.offer, let choice = job.choice {
            HStack(spacing: 6) {
                if !offer.qualities.isEmpty { quality(offer, choice) }
                if !offer.subtitles.isEmpty { subtitles(offer, choice) }
                audio(offer, choice)
            }
            .controlSize(.small)
            .font(.system(size: 11.5))
        }
    }

    private var downloaded: VideoChoice? {
        if case .done = job.state { return job.video?.choice }
        if case .updating = job.state { return job.video?.choice }
        return nil
    }

    private func change(_ edit: (inout VideoChoice) -> Void) {
        guard var choice = job.choice else { return }
        edit(&choice)
        VideoDownloader.shared.change(job, to: choice)
    }

    // MARK: Quality

    private func quality(_ offer: VideoOffer, _ choice: VideoChoice) -> some View {
        Menu {
            ForEach(offer.qualities, id: \.height) { quality in
                Toggle(isOn: Binding(get: { choice.height == quality.height },
                                     set: { if $0 { change { $0.height = quality.height } } })) {
                    Text(label(quality))
                }
            }
        } label: {
            Text(choice.height.map { "\($0)p" } ?? "Best")
        }
        .accessibilityLabel("Quality")
        .menuStyle(.button)
        .fixedSize()
        .help("Quality")
    }

    /// "1080p · ≈ 1.2 GB" before the download; after it, what a change would fetch.
    private func label(_ quality: VideoOffer.Quality) -> String {
        let size = quality.bytes.map { "≈ " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        if let downloaded {
            if downloaded.height == quality.height { return "\(quality.height)p · downloaded" }
            return "\(quality.height)p · downloads " + (size ?? "the picture again")
        }
        return ["\(quality.height)p", size].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Subtitles

    /// Every subtitle is in the file: the menu picks the one shown when the video opens.
    private func subtitles(_ offer: VideoOffer, _ choice: VideoChoice) -> some View {
        Menu {
            Toggle(isOn: Binding(get: { choice.subtitle == nil }, set: { if $0 { change { $0.subtitle = nil } } })) {
                Text("None Shown")
            }
            Divider()
            ForEach(offer.subtitles, id: \.key) { track in
                Toggle(isOn: Binding(get: { choice.subtitle == track.key }, set: { if $0 { change { $0.subtitle = track.key } } })) {
                    Text(track.name)
                }
            }
        } label: {
            Label(choice.subtitle.flatMap { offer.subtitle($0)?.shortName } ?? "Off", systemImage: "captions.bubble")
                .labelStyle(.titleAndIcon)
        }
        .menuStyle(.button)
        .fixedSize()
        .help("Shown when the video opens. All \(offer.subtitles.count) subtitles are in the file, to pick in the player.")
        .accessibilityLabel("Subtitles shown")
    }


    // MARK: Audio

    /// One sound in the file, chosen like the quality.
    @ViewBuilder private func audio(_ offer: VideoOffer, _ choice: VideoChoice) -> some View {
        if offer.audios.count > 1 {
            Menu {
                ForEach(offer.audios, id: \.key) { track in
                    Toggle(isOn: Binding(get: { choice.audios == [track.key] },
                                         set: { if $0 { change { $0.audios = [track.key] } } })) {
                        Text(track.name)
                    }
                }
            } label: {
                Label(audioTitle(offer, choice), systemImage: "speaker.wave.2")
                    .labelStyle(.titleAndIcon)
            }
            .menuStyle(.button)
            .fixedSize()
            .help("Audio")
            .accessibilityLabel("Audio")
        } else if let only = offer.audios.first {
            Label(only.shortName, systemImage: "speaker.wave.2")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.secondary)
                .help("The only audio track")
        }
    }

    /// "English", "French AD"; "3 tracks" for a file from the first trial, which allowed several.
    private func audioTitle(_ offer: VideoOffer, _ choice: VideoChoice) -> String {
        let tracks = choice.audios.compactMap { offer.audio($0) }
        return tracks.count == 1 ? tracks[0].shortName : "\(tracks.count) tracks"
    }
}

// MARK: - Settings

/// Download Video's settings, in its window (the gear or ⌘,).
struct DownloadSettings: View {
    private typealias Key = DownloadPreferences.Key
    @AppStorage(Key.kind) private var kind: DownloadKind = .video
    @AppStorage(Key.quality) private var quality: DownloadQuality = .fullHD
    @AppStorage(Key.compatible) private var compatible = true
    @AppStorage(Key.language) private var language: AudioLanguage = .original
    @AppStorage(Key.defaultSubtitle) private var defaultSubtitle: DefaultSubtitle = .en
    @AppStorage(Key.autoSubtitles) private var autoSubtitles = false
    @Environment(\.pageOnScreen) private var onScreen
    @AppStorage(Key.subtitleMode) private var subtitleMode: SubtitleMode = .embedded
    @AppStorage(Key.playlist) private var playlist = false
    @AppStorage(Key.folder) private var folderPath = ""
    @AppStorage(Key.start) private var start: DownloadStart = .last
    @AppStorage(Key.keepList) private var keepList = true
    @State private var ytDlpVersion = "…"
    @State private var updating = false
    @State private var updateMessage: String?

    private var folder: URL {
        folderPath.isEmpty ? DownloadPreferences.downloadsFolder : URL(fileURLWithPath: folderPath, isDirectory: true)
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingSection("New Videos")
            SettingRow("Start with", detail: "What a new video uses, until you change it on its row.") {
                Picker("Start with", selection: $start) {
                    ForEach(DownloadStart.allCases) { Text($0.title).tag($0) }
                }
            }

            SettingSection("Video")
            SettingRow("Download") {
                Picker("Download", selection: $kind) {
                    ForEach(DownloadKind.allCases) { Text($0.title).tag($0) }
                }
            }
            RowDivider()
            Group {
                SettingRow("Maximum quality") {
                    Picker("Maximum quality", selection: $quality) {
                        ForEach(DownloadQuality.allCases) { Text($0.title).tag($0) }
                    }
                }
                RowDivider()
                SettingRow("Prefer compatibility",
                           detail: "H.264 and AAC, which play everywhere. On YouTube this often caps quality at 1080p.") {
                    Toggle("Prefer compatibility", isOn: $compatible).toggleStyle(.switch).controlSize(.small)
                }
            }
            .disabled(kind == .audio)

            SettingSection("Audio")
            SettingRow("Preferred language",
                       detail: "When the video offers several audio tracks; otherwise the only track is kept.") {
                Picker("Preferred language", selection: $language) {
                    ForEach(AudioLanguage.allCases) { Text($0.title).tag($0) }
                }
            }

            SettingSection("Subtitles")
            Group {
                SettingRow("Shown by default",
                           detail: "Every subtitle of the video comes in its file; this one shows when it opens.") {
                    Picker("Shown by default", selection: $defaultSubtitle) {
                        ForEach(DefaultSubtitle.allCases) { Text($0.title).tag($0) }
                    }
                }
                RowDivider()
                SettingRow("Include automatic subtitles",
                           detail: "Generated by the site, in French, English and the original language, when it has no others.") {
                    Toggle("Include automatic subtitles", isOn: $autoSubtitles).toggleStyle(.switch).controlSize(.small)
                }
                RowDivider()
                SettingRow("Format") {
                    Picker("Format", selection: $subtitleMode) {
                        ForEach(SubtitleMode.allCases) { Text($0.title).tag($0) }
                    }
                }
            }
            .disabled(kind == .audio)

            SettingSection("Sign-ins")
            SignInsSettings()

            SettingSection("Saving")
            SettingRow("Folder", detail: (folder.path as NSString).abbreviatingWithTildeInPath) {
                Button("Choose…", action: chooseFolder).controlSize(.small)
            }
            RowDivider()
            SettingRow("Whole playlist",
                       detail: "When the link is part of a playlist. Otherwise only the linked video is downloaded.") {
                Toggle("Whole playlist", isOn: $playlist).toggleStyle(.switch).controlSize(.small)
            }
            RowDivider()
            SettingRow("Keep the list", detail: "To change a video later, even after quitting.") {
                Picker("Keep the list", selection: $keepList) {
                    Text("Until I Clear It").tag(true)
                    Text("Until the App Quits").tag(false)
                }
            }

            SettingSection("Downloader")
            SettingRow("yt-dlp \(ytDlpVersion)", detail: updateMessage) {
                HStack(spacing: 8) {
                    if updating { ProgressView().controlSize(.small) }
                    Button("Check for Updates") {
                        updating = true
                        updateMessage = nil
                        Task {
                            updateMessage = await BundledTools.updateYtDlp()
                            ytDlpVersion = await BundledTools.ytDlpVersion()
                            updating = false
                        }
                    }
                    .controlSize(.small)
                    .disabled(updating)
                }
            }
        }
        .padding(.bottom, 8)
        .task(id: onScreen) {
            guard onScreen else { return }
            ytDlpVersion = await BundledTools.ytDlpVersion()
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.directoryURL = folder
        if panel.runModal() == .OK, let url = panel.url { folderPath = url.path }
    }
}
