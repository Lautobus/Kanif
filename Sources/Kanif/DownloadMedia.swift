import AppKit
import SwiftUI
import UniformTypeIdentifiers

// Download Media: links in, files out, one tab per kind of result (MediaWindow). Video and Sound
// download with the bundled yt-dlp (DownloadPipeline), Image with gallery-dl (GalleryJob). A link
// is pasted (Paste Link, ⌘V, a click on the empty zone), dropped on the window, or sent to the Dock
// icon (a text or .webloc file): it goes to the tab on show, which says what to make of it.

// MARK: - Settings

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

/// What every new download reads when it starts, besides its tab's result (in the window's head).
struct DownloadPreferences: Equatable {
    enum Key {
        static let language = "download.language"
        static let defaultSubtitle = "download.defaultSubtitle"
        static let autoSubtitles = "download.autoSubtitles"
        static let subtitleMode = "download.subtitleMode"
        static let playlist = "download.playlist"
        static let folder = "download.folder"
    }

    static let defaults: [String: Any] = [
        Key.language: AudioLanguage.original.rawValue,
        Key.defaultSubtitle: DefaultSubtitle.en.rawValue,
        Key.autoSubtitles: false,
        Key.subtitleMode: SubtitleMode.embedded.rawValue,
        Key.playlist: false,
        Key.folder: "",
    ]

    var language: AudioLanguage
    var defaultSubtitle: DefaultSubtitle
    var autoSubtitles: Bool
    var subtitleMode: SubtitleMode
    var wholePlaylist: Bool
    var folderPath: String

    /// Registered once: registering posts UserDefaults.didChangeNotification, so doing it on every
    /// read would loop with any view that re-reads the preferences on that notification.
    private static let registration: Void = UserDefaults.standard.register(defaults: defaults)

    static func current() -> DownloadPreferences {
        _ = registration
        let d = UserDefaults.standard
        return DownloadPreferences(
            language: AudioLanguage(rawValue: d.string(forKey: Key.language) ?? "") ?? .original,
            defaultSubtitle: DefaultSubtitle(rawValue: d.string(forKey: Key.defaultSubtitle) ?? "en") ?? .en,
            autoSubtitles: d.bool(forKey: Key.autoSubtitles),
            subtitleMode: SubtitleMode(rawValue: d.string(forKey: Key.subtitleMode) ?? "") ?? .embedded,
            wholePlaylist: d.bool(forKey: Key.playlist),
            folderPath: d.string(forKey: Key.folder) ?? ""
        )
    }

    var folder: URL { folderPath.isEmpty ? DownloadDestination.downloads : URL(fileURLWithPath: folderPath, isDirectory: true) }

    func options(compatible: Bool) -> DownloadOptions {
        DownloadOptions(compatible: compatible, separateSubtitles: subtitleMode == .file,
                        automaticSubtitles: autoSubtitles ? ["fr", "en"] : nil)
    }

    /// What the settings ask for, before seeing a video, at most `height` high (0: the best).
    func wish(height: Int) -> VideoChoice {
        VideoChoice(height: height == 0 ? nil : height,
                    audios: language == .original ? [] : [language.rawValue],
                    subtitle: defaultSubtitle == .none ? nil : defaultSubtitle.rawValue)
    }
}

// MARK: - The tool

@MainActor
final class DownloadMedia: ObservableObject, MediaToolModel {
    static let shared = DownloadMedia()

    let tool = MediaTool.download
    let queue = MediaQueue(parallel: 2)
    let history = MediaHistory(.download)

    @Published var tab: MediaKind {
        didSet { if tab != oldValue { MediaTab.set(tab, for: tool) } }
    }
    @Published private var results: [MediaKind: MediaResult]
    /// The link in the clipboard, offered in the empty zone.
    @Published private(set) var clipboardLink: String?

    private static func resultKey(_ tab: MediaKind) -> String { "download.result.\(tab.rawValue)" }
    private static let defaults: [MediaKind: MediaResult] = [
        .video: .download(.mp4, height: 1080), .sound: .sound(.mp3), .image: .images(nil),
    ]

    private init() {
        _ = DownloadPreferences.current() // registers the defaults, once
        tab = MediaTab.developerTab ?? MediaTab.current(.download)
        results = Dictionary(uniqueKeysWithValues: MediaKind.allCases.map { tab in
            let saved = UserDefaults.standard.data(forKey: Self.resultKey(tab)).flatMap { try? JSONDecoder().decode(MediaResult.self, from: $0) }
            return (tab, saved ?? Self.defaults[tab]!)
        })
        let history = history
        queue.save = { jobs in history.save(jobs.compactMap(\.entry)) }
        queue.show(history.load().compactMap { data -> MediaJob? in
            DownloadJob(entry: data, history: history) ?? GalleryJob(entry: data)
        })
        MediaTab.follow(.download) { [weak self] kind in
            if self?.tab != kind { self?.tab = kind }
        }
        readClipboard()
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DownloadMedia.shared.readClipboard() }
        }
    }

    private func readClipboard() {
        let link = Self.links(in: .general).first
        if link != clipboardLink { clipboardLink = link }
    }

    // MARK: Results

    func result(for tab: MediaKind) -> MediaResult {
        let saved = results[tab] ?? Self.defaults[tab]!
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

    let addTitle = "Paste Link"

    func add(in tab: MediaKind) { paste(in: tab) }

    /// The links in the clipboard: a link, or any text with links in it.
    func paste(in tab: MediaKind) {
        let links = Self.links(in: .general)
        if links.isEmpty { NSSound.beep() } else { add(links, in: tab) }
    }

    let dropTypes: [UTType] = [.url, .fileURL, .plainText]

    func take(_ providers: [NSItemProvider], in tab: MediaKind) -> Bool {
        let add: @Sendable ([String]) -> Void = { links in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if DownloadMedia.shared.add(links, in: tab).isEmpty { NSSound.beep() }
                }
            }
        }
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                    if let url = (object as? NSURL) as URL? { add(Self.links(inFiles: [url])) }
                }
            } else if provider.canLoadObject(ofClass: NSURL.self) {
                _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                    if let text = (object as? NSURL)?.absoluteString { add(Self.links(in: text)) }
                }
            } else if provider.canLoadObject(ofClass: NSString.self) {
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    if let text = object as? NSString { add(Self.links(in: text as String)) }
                }
            }
        }
        return !providers.isEmpty
    }

    /// Link files dropped on the Dock icon: to the tab the tool is on.
    func open(_ files: [URL]) { add(Self.links(inFiles: files), in: tab) }

    /// Every new link becomes a job of the tab, with the tab's result.
    @discardableResult
    func add(_ links: [String], in tab: MediaKind) -> [MediaJob] {
        let known = Set(queue.jobs.filter { $0.isActive && $0.tab == tab }.compactMap(\.link))
        let fresh = links.filter { Self.isWebLink($0) && !known.contains($0) }.map { link -> MediaJob in
            tab == .image ? GalleryJob(link: link, result: result(for: .image))
                : DownloadJob(link: link, tab: tab, result: result(for: tab))
        }
        queue.add(fresh)
        return fresh
    }

    // MARK: Links

    /// Only web pages: an http(s) address with a host. Anything else (a file, another scheme, text
    /// starting with "-") never reaches yt-dlp or gallery-dl.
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

    /// The bundled tools, with the sign-in of the link's site if Download Media has one: its
    /// cookies go to a file for this work only, removed after it.
    func withTools<T>(for link: String, _ work: (DownloadTools) async throws -> T) async throws -> T {
        var tools = DownloadTools(ytDlp: try BundledTools.ytDlp(), ffmpeg: try BundledTools.ffmpeg())
        let cookies = await SignIns.cookiesFile(for: link)
        defer { if let cookies { try? FileManager.default.removeItem(at: cookies) } }
        if let cookies {
            tools.cookies = cookies
            tools.userAgent = SignIns.userAgent
        }
        return try await work(tools)
    }

    // MARK: The window's words

    let emptySymbol = "link"

    func emptyTitle(_ tab: MediaKind) -> String { "Drop or paste links here" }

    func emptyMessage(_ tab: MediaKind) -> String {
        guard let link = clipboardLink else { return "Copy a link, then click here." }
        let shown = link.count > 48 ? String(link.prefix(47)) + "…" : link
        return "Click to paste the copied link:\n\(shown)"
    }

    func folderName(_ tab: MediaKind) -> String { FileManager.default.displayName(atPath: DownloadPreferences.current().folder.path) }
    func folderURL(_ tab: MediaKind) -> URL? { DownloadPreferences.current().folder }

    let settingsTitle = "Download Settings"

    func settings() -> some View { DownloadSettings() }

    /// A video's sizes as its site offers them: what each weighs, and once it is downloaded, what a
    /// change would fetch.
    func sizes(for job: MediaJob) -> [(Int, String)]? {
        guard let job = job as? DownloadJob, let offer = job.offer, !offer.qualities.isEmpty else { return nil }
        let downloaded = job.downloaded?.choice
        return offer.qualities.map { quality in
            let size = quality.bytes.map { "≈ " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
            if let downloaded {
                if downloaded.height == quality.height { return (quality.height, "\(quality.height)p · downloaded") }
                return (quality.height, "\(quality.height)p · downloads " + (size ?? "the picture again"))
            }
            return (quality.height, ["\(quality.height)p", size].compactMap { $0 }.joined(separator: " · "))
        }
    }

    @ViewBuilder func extras(_ job: MediaJob) -> some View {
        if let job = job as? DownloadJob { DownloadChoices(job: job) }
    }

    @ViewBuilder func below(_ job: MediaJob) -> some View {
        if let job = job as? DownloadJob { SignInLine(job: job) }
        if let job = job as? GalleryJob { SignInLine(job: job) }
    }
}

/// A job that may need an account on its site.
@MainActor
protocol SignInHelped: MediaJob {
    var signInHelps: Bool { get }
}

/// Under a row that failed for want of an account: sign in, then it is tried again.
struct SignInLine<Job: SignInHelped>: View {
    @ObservedObject var job: Job

    var body: some View {
        if case .failed = job.state, job.signInHelps, let link = job.link, let site = SignIns.site(of: link) {
            Button("Sign In to \(site)…") {
                SignIns.open(link) { DownloadMedia.shared.queue.retry(job) }
            }
            .buttonStyle(KanifButtonStyle())
            .padding(.leading, 60 + KanifUI.Space.m)
            .padding(.bottom, KanifUI.Space.m)
        }
    }
}

// MARK: - A video, or its sound

/// A link of the Video or Sound tab: looked at first (what the video offers, or a playlist to
/// expand), then downloaded as its result says. A video comes with every subtitle it offers; a
/// sound alone is made by the same engine as Convert's (MediaEncoding), in the Sound tab's format.
@MainActor
final class DownloadJob: MediaJob, SignInHelped {
    private let address: String
    /// For a video of a playlist: its own title (the row shows « Playlist · 2 of 12 »).
    var playlistTitle: String?
    /// What the video offers, once described.
    @Published private(set) var offer: VideoOffer?
    /// Its picture's height, its sound, the subtitle shown: what the file will hold, or holds.
    @Published var choice: VideoChoice?
    /// The video downloaded, what its file holds (nil for a sound).
    private(set) var downloaded: DownloadedVideo?
    private var info: [String: Any]?
    private var describedAt: Date?
    /// The choice of the last download or change, to know if a newer one is waiting.
    private var lastAttempt: VideoChoice?
    /// Whether the video downloaded was asked for in MP4 (H.264 and AAC).
    private var madeCompatible: Bool?
    @Published var signInHelps = false

    init(link: String, tab: MediaKind, result: MediaResult) {
        address = link
        super.init(tab: tab, title: URL(string: link)?.host ?? link, result: result)
        detail = "Looking for the video…"
    }

    override var link: String? { address }
    override var needsPreparing: Bool { offer == nil }
    override var doneText: String { file?.lastPathComponent ?? "" }

    private var history: MediaHistory { DownloadMedia.shared.history }
    private var preferences: DownloadPreferences { DownloadPreferences.current() }
    private var compatible: Bool {
        if case .download(let format, _) = result { return format.compatible }
        return true
    }

    override func failed(_ message: String) {
        var message = message
        if message == "No video found at this address." || message.localizedCaseInsensitiveContains("no video") {
            message = tab == .video ? "No video here: if it holds images, paste it in Image." : "No sound here."
            refused = true
        }
        state = .failed(message)
        signInHelps = SignIns.helps(message)
    }

    // MARK: Looking at the link

    override func prepare() async {
        detail = "Looking for the video…"
        signInHelps = false
        do {
            let info = try await DownloadMedia.shared.withTools(for: address) {
                try await DownloadPipeline.describe(address, playlist: preferences.wholePlaylist, tools: $0)
            }
            guard state == .preparing else { return } // cancelled meanwhile
            if info["_type"] as? String == "playlist" {
                expand(info)
            } else {
                described(info)
                detail = ""
                state = .waiting
            }
        } catch is CancellationError {
            return
        } catch {
            guard state == .preparing else { return }
            failed(error.localizedDescription)
        }
    }

    /// A playlist: its videos take the job's place, in order, described one after the other.
    private func expand(_ info: [String: Any]) {
        let entries = (info["entries"] as? [[String: Any]] ?? []).compactMap { entry -> (String, String)? in
            guard let link = entry["webpage_url"] as? String ?? entry["url"] as? String, DownloadMedia.isWebLink(link) else { return nil }
            return (link, entry["title"] as? String ?? link)
        }
        guard !entries.isEmpty else {
            failed("No video found at this address.")
            return
        }
        let name = info["title"] as? String ?? "Playlist"
        let videos = entries.enumerated().map { index, entry -> DownloadJob in
            let video = DownloadJob(link: entry.0, tab: tab, result: result)
            video.title = "\(name) · \(index + 1) of \(entries.count)"
            video.playlistTitle = entry.1
            video.detail = entry.1
            return video
        }
        queue?.replace(self, with: videos)
        // Each is looked at in turn, so their menus show before their turn.
        Task {
            for video in videos where video.state == .waiting && video.offer == nil {
                video.state = .preparing
                await video.prepare()
                if video.state == .preparing { video.state = .waiting }
                if video.state == .waiting { video.detail = video.playlistTitle ?? "" }
                video.queue?.pump()
            }
        }
    }

    /// yt-dlp's description of the video: what it offers, and the choice it starts with.
    private func described(_ info: [String: Any]) {
        self.info = info
        describedAt = Date()
        guard let offer = VideoOffer(info: info, compatible: compatible,
                                     automatic: preferences.options(compatible: compatible).automaticSubtitles) else { return }
        self.offer = offer
        if playlistTitle == nil { title = offer.title } else { playlistTitle = offer.title }
        if let thumbnail = offer.thumbnail.flatMap(URL.init(string:)) { picture = .web(thumbnail) }
        // A choice made on the row before this (re)description stays, fitted to what is offered.
        let height = if case .download(_, let height) = result { height } else { 0 }
        choice = choice?.fitted(to: offer) ?? preferences.wish(height: height).fitted(to: offer)
        if case .download(let format, _) = result { result = .download(format, height: choice?.height ?? 0) }
    }

    // MARK: Downloading

    override func work() async throws -> URL {
        signInHelps = false
        detail = "Starting…"
        return try await DownloadMedia.shared.withTools(for: address) { tools in
            // Described again if it has been waiting long: the site's addresses expire.
            if info == nil || describedAt.map({ Date().timeIntervalSince($0) > 600 }) ?? true {
                described(try await DownloadPipeline.describe(address, playlist: false, tools: tools))
            }
            guard let info, let offer, let choice else { throw MediaFailure("No video found at this address.") }
            lastAttempt = choice
            if case .sound(let format) = result {
                return try await sound(format, offer: offer, choice: choice, tools: tools)
            }
            let video = try await DownloadPipeline.download(link: address, info: info, offer: offer, choice: choice,
                                                            options: preferences.options(compatible: compatible),
                                                            destination: preferences.folder, folder: history.itemFolder(id),
                                                            tools: tools, report: reporter)
            finished(video, wanted: choice)
            return video.file
        }
    }

    /// The sound alone: the track chosen (the video's own, else the language in the settings),
    /// fetched into Kanif's folder for this job, then made into the Sound format by MediaEncoding.
    private func sound(_ format: SoundFormat, offer: VideoOffer, choice: VideoChoice, tools: DownloadTools) async throws -> URL {
        let folder = history.itemFolder(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let track = choice.audios.first.flatMap(offer.audio) ?? offer.original
        let fetched = try await DownloadPipeline.fetch(YtDlp.soundAlone(address, selector: track?.selector, ffmpegFolder: tools.ffmpegFolder,
                                                                        output: folder.path + "/sound.%(ext)s"),
                                                       what: nil, tools: tools, report: reporter)
        defer { try? FileManager.default.removeItem(at: fetched.file) }
        try FileManager.default.createDirectory(at: preferences.folder, withIntermediateDirectories: true)
        let name = Self.fileName(offer.title)
        let output = MediaEncoding.freeName(name, format.fileExtension, in: preferences.folder)
        reporter(.finishing)
        try await MediaEncoding.make(.sound(format), from: fetched.file, to: output) { _ in }
        downloaded = nil
        return output
    }

    /// After a change on its row: a video's file written again with what is missing (another
    /// quality, a language), or downloaded again (another format); a sound made again, from the
    /// video already there when there is one.
    override func remake() async throws -> URL {
        if case .sound(let format) = result, let video = downloaded, FileManager.default.fileExists(atPath: video.file.path) {
            detail = "Taking the sound…"
            let output = MediaEncoding.freeName(Self.fileName(video.offer.title), format.fileExtension, in: video.file.deletingLastPathComponent())
            try await MediaEncoding.make(.sound(format), from: video.file, to: output, report: reportProgress)
            downloaded = nil
            return output
        }
        if case .download = result, let video = downloaded, let choice, madeCompatible == compatible {
            lastAttempt = choice
            let changed = try await DownloadMedia.shared.withTools(for: address) {
                try await DownloadPipeline.change(video, to: choice, options: preferences.options(compatible: compatible),
                                                  tools: $0, report: reporter)
            }
            finished(changed, wanted: choice)
            noteMissingSubtitle(wanted: choice, got: changed)
            return changed.file
        }
        return try await work()
    }

    /// Its result changed on its row: a video's size is the height it fetches.
    override func change(to new: MediaResult) {
        if case .download(_, let height) = new { choice?.height = height == 0 ? nil : height }
        super.change(to: new)
    }

    /// A change of its subtitles or its sound, on its row: before the download it is simply what
    /// will come; during it, applied at its end; after it, the file is written again.
    func changeChoice(_ new: VideoChoice) {
        guard new != choice else { return }
        choice = new
        if case .done = state { queue?.changed(self) }
        queue?.persist()
    }

    override var needsRemake: Bool { choice != nil && lastAttempt != nil && choice != lastAttempt }

    /// The file holds `video.choice`: what was `wanted`, less what the site couldn't give. A choice
    /// changed meanwhile stays, to apply next.
    private func finished(_ video: DownloadedVideo, wanted: VideoChoice) {
        downloaded = video
        madeCompatible = compatible
        if choice == nil || choice == wanted { choice = video.choice }
        lastAttempt = choice == video.choice ? video.choice : wanted
    }

    /// The subtitle asked to show couldn't be fetched (the site failed, or yt-dlp couldn't read it).
    private func noteMissingSubtitle(wanted: VideoChoice, got video: DownloadedVideo) {
        guard let key = wanted.subtitle, video.choice.subtitle == nil else { return }
        note = "\(video.offer.subtitle(key)?.name ?? key) subtitles unavailable"
    }

    /// A title as a file name: no slash nor colon, not too long.
    static func fileName(_ title: String) -> String {
        let clean = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "Download" : String(clean.prefix(150))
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
            detail = updating ? "Updating · " + thing.lowercased() : thing
        case .finishing:
            progress = nil
            detail = updating ? "Updating…" : "Finishing…"
        }
    }

    override func forget() { history.forget(id) }

    // MARK: Kept between launches

    private struct Entry: Codable {
        var kind = "download"
        var id: UUID
        var tab: MediaKind
        var title: String
        var thumbnail: String?
        var link: String
        var result: MediaResult
        var file: SavedFile
        var video: DownloadedVideo?
        var compatible: Bool?
    }

    override var entry: Data? {
        guard let file else { return nil }
        var thumbnail: String?
        if case .web(let url) = picture { thumbnail = url.absoluteString }
        return try? JSONEncoder().encode(Entry(id: id, tab: tab, title: playlistTitle ?? title, thumbnail: thumbnail, link: address,
                                               result: result, file: SavedFile(downloaded?.file ?? file), video: downloaded,
                                               compatible: madeCompatible))
    }

    /// A kept download; nil once its file has gone (thrown away: nothing left to show).
    convenience init?(entry data: Data, history: MediaHistory) {
        guard let entry = try? JSONDecoder().decode(Entry.self, from: data), entry.kind == "download",
              let file = entry.file.current else { return nil }
        self.init(link: entry.link, tab: entry.tab, result: entry.result, id: entry.id)
        title = entry.title
        if let thumbnail = entry.thumbnail.flatMap(URL.init(string:)) { picture = .web(thumbnail) }
        if var video = entry.video {
            video.file = file
            downloaded = video
            offer = video.offer
            choice = video.choice
            lastAttempt = video.choice
            madeCompatible = entry.compatible ?? true
        }
        state = .done(file)
        detail = ""
    }

    private init(link: String, tab: MediaKind, result: MediaResult, id: UUID) {
        address = link
        super.init(id: id, tab: tab, title: link, result: result)
    }
}

/// The menus of a downloaded video's row besides its result: the subtitle shown and the sound; for
/// a sound alone, its language.
struct DownloadChoices: View {
    @ObservedObject var job: DownloadJob

    var body: some View {
        if let offer = job.offer, let choice = job.choice {
            HStack(spacing: KanifUI.Space.l) {
                if case .download = job.result, !offer.subtitles.isEmpty { subtitles(offer, choice) }
                audio(offer, choice)
            }
        }
    }

    private func change(_ edit: (inout VideoChoice) -> Void) {
        guard var choice = job.choice else { return }
        edit(&choice)
        job.changeChoice(choice)
    }

    /// Every subtitle is in the file: the menu picks the one shown when the video opens.
    private func subtitles(_ offer: VideoOffer, _ choice: VideoChoice) -> some View {
        let title = choice.subtitle.flatMap { offer.subtitle($0)?.shortName } ?? "Off"
        return MenuValue(label: "Subtitles shown", text: title, symbol: "captions.bubble", size: KanifUI.Size.secondary, edge: .leading,
                         help: "Shown when the video opens. All \(offer.subtitles.count) subtitles are in the file, to pick in the player.") {
            [.choice("None Shown", chosen: choice.subtitle == nil) { change { $0.subtitle = nil } }, .divider]
                + offer.subtitles.map { track in
                    .choice(track.name, chosen: choice.subtitle == track.key) { change { $0.subtitle = track.key } }
                }
        }
        .fixedSize()
    }

    /// One sound in the file, chosen like the quality.
    @ViewBuilder private func audio(_ offer: VideoOffer, _ choice: VideoChoice) -> some View {
        if offer.audios.count > 1 {
            MenuValue(label: "Audio", text: audioTitle(offer, choice), symbol: "speaker.wave.2", size: KanifUI.Size.secondary, edge: .leading, help: "Audio") {
                offer.audios.map { track in
                    .choice(track.name, chosen: choice.audios == [track.key]) { change { $0.audios = [track.key] } }
                }
            }
            .fixedSize()
        } else if let only = offer.audios.first {
            ValueLabel(text: only.shortName, symbol: "speaker.wave.2", size: KanifUI.Size.secondary, opens: false)
                .fixedSize()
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

/// Download Media's settings, in its window (the gear or ⌘,): the languages of new videos, and the
/// rest. What each tab makes is in the window's head. The two tabs have the same height, so the
/// window stays still.
struct DownloadSettings: View {
    private typealias Key = DownloadPreferences.Key

    private enum Page: String, CaseIterable {
        case languages, general
        var title: String {
            switch self {
            case .languages: "Languages"
            case .general: "General"
            }
        }
    }

    @State private var page = Page.allCases.first { DeveloperAids.arguments.contains("--page-\($0.rawValue)") } ?? .languages
    @AppStorage(Key.language) private var language: AudioLanguage = .original
    @AppStorage(Key.defaultSubtitle) private var defaultSubtitle: DefaultSubtitle = .en
    @AppStorage(Key.autoSubtitles) private var autoSubtitles = false
    @Environment(\.pageOnScreen) private var onScreen
    @AppStorage(Key.subtitleMode) private var subtitleMode: SubtitleMode = .embedded
    @AppStorage(Key.playlist) private var playlist = false
    @AppStorage(Key.folder) private var folderPath = ""
    @State private var ytDlpVersion = "…"
    @State private var galleryDlVersion = "…"
    @State private var updating = false
    @State private var updateMessage: String?

    private var folder: URL {
        folderPath.isEmpty ? DownloadDestination.downloads : URL(fileURLWithPath: folderPath, isDirectory: true)
    }

    var body: some View {
        VStack(spacing: 0) {
            SegmentTabs(tabs: Page.allCases, selection: page, title: \.title) { page = $0 }
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.top, KanifUI.Space.s)
                .padding(.bottom, KanifUI.Space.m)
            SameHeightPages(pages: Page.allCases, showing: page) { page in
                switch page {
                case .languages: languages
                case .general: general
                }
            }
        }
        .padding(.bottom, KanifUI.Space.l)
        .onExitCommand { ToolSettings.shared.showing = false }
        .task(id: onScreen) {
            guard onScreen else { return }
            ytDlpVersion = await BundledTools.ytDlpVersion()
            galleryDlVersion = await BundledTools.galleryDlVersion()
        }
    }

    @ViewBuilder private var languages: some View {
        SettingRow("Audio track", detail: "Of a video or a sound, if it has it; otherwise its own.") {
            ValuePicker("Audio track", selection: $language, options: AudioLanguage.allCases, title: \.title)
        }
        RowDivider()
        SettingSection("Subtitles of a video")
        SettingRow("Shown by default", detail: "All available subtitles are kept.") {
            ValuePicker("Shown by default", selection: $defaultSubtitle, options: DefaultSubtitle.allCases, title: \.title)
        }
        SwitchRow("Include automatic subtitles", detail: "If none exist, use French, English and the original language.",
                  isOn: $autoSubtitles)
        SettingRow("Format") {
            ValuePicker("Format", selection: $subtitleMode, options: SubtitleMode.allCases, title: \.title)
        }
    }

    @ViewBuilder private var general: some View {
        HStack(spacing: KanifUI.Space.m) {
            Text("Save to").font(.system(size: KanifUI.Size.body))
            Text((folder.path as NSString).abbreviatingWithTildeInPath)
                .font(.system(size: KanifUI.Size.secondary))
                .foregroundStyle(KanifUI.secondaryColor)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(folder.path)
            Spacer(minLength: KanifUI.Space.xs)
            Button("Choose…", action: chooseFolder).buttonStyle(KanifButtonStyle(prominent: false))
        }
        .padding(.horizontal, KanifUI.Space.margin)
        .frame(height: KanifUI.Space.row)
        SwitchRow("Whole playlist", detail: "When the link is part of one. Off: only its video.", isOn: $playlist)
        RowDivider()
        SignInsSettings()
        RowDivider()
        SettingRow("yt-dlp \(ytDlpVersion)", detail: updateMessage) {
            HStack(spacing: KanifUI.Space.s) {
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
                .buttonStyle(KanifButtonStyle(prominent: false))
                .disabled(updating)
            }
        }
        SettingRow("gallery-dl \(galleryDlVersion)", detail: "For images. Comes with each version of Kanif.") { EmptyView() }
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

// MARK: - The app

struct DownloadMediaApp: App {
    @NSApplicationDelegateAdaptor(ToolAppDelegate.self) private var delegate

    init() {
        let model = DownloadMedia.shared
        ToolAppDelegate.hasRunningWork = { model.queue.hasRunningJobs }
        ToolAppDelegate.stopAllWork = { model.queue.cancelAll() }
        ToolAppDelegate.openFiles = { model.open($0) }
        model.queue.changeFirstWhenDone { model.tab }
        DemoLists.fillIfAsked(.download)
        // Developer aid: `--download <links>` adds links at launch, to the tab on show.
        let arguments = DeveloperAids.arguments
        if let index = arguments.firstIndex(of: "--download"), index + 1 < arguments.count {
            let text = arguments[(index + 1)...].joined(separator: " ")
            DispatchQueue.main.async { MainActor.assumeIsolated { _ = model.add(DownloadMedia.links(in: text), in: model.tab) } }
        }
    }

    var body: some Scene {
        Window("Download Media", id: "main") {
            MediaWindow(model: DownloadMedia.shared).fitsWindow()
        }
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unifiedCompact)
        .commands { MediaCommands(model: DownloadMedia.shared) }
    }
}
