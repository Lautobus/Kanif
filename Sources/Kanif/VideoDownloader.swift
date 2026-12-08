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
    var short: String {
        switch self {
        case .best: "Best"
        case .uhd: "4K"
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
    var short: String { self == .original ? "Original audio" : rawValue.uppercased() }
}

enum SubtitleLanguages: String, CaseIterable, Identifiable {
    case fr = "fr.*", en = "en.*", frEn = "fr.*,en.*", all = "all"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fr: "French"
        case .en: "English"
        case .frEn: "French and English"
        case .all: "All Languages"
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

/// Default choices for every download, read when a download starts.
struct DownloadPreferences: Equatable {
    enum Key {
        static let kind = "download.kind"
        static let quality = "download.quality"
        static let compatible = "download.compatible"
        static let language = "download.language"
        static let subtitles = "download.subtitles"
        static let subtitleLanguages = "download.subtitleLanguages"
        static let autoSubtitles = "download.autoSubtitles"
        static let subtitleMode = "download.subtitleMode"
        static let playlist = "download.playlist"
        static let folder = "download.folder"
    }

    static let defaults: [String: Any] = [
        Key.kind: DownloadKind.video.rawValue,
        Key.quality: DownloadQuality.fullHD.rawValue,
        Key.compatible: true,
        Key.language: AudioLanguage.original.rawValue,
        Key.subtitles: false,
        Key.subtitleLanguages: SubtitleLanguages.fr.rawValue,
        Key.autoSubtitles: false,
        Key.subtitleMode: SubtitleMode.embedded.rawValue,
        Key.playlist: false,
        Key.folder: "",
    ]

    var kind: DownloadKind
    var quality: DownloadQuality
    var compatible: Bool
    var language: AudioLanguage
    var subtitles: Bool
    var subtitleLanguages: SubtitleLanguages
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
            kind: DownloadKind(rawValue: d.string(forKey: Key.kind) ?? "") ?? .video,
            quality: DownloadQuality(rawValue: d.integer(forKey: Key.quality)) ?? .fullHD,
            compatible: d.bool(forKey: Key.compatible),
            language: AudioLanguage(rawValue: d.string(forKey: Key.language) ?? "") ?? .original,
            subtitles: d.bool(forKey: Key.subtitles),
            subtitleLanguages: SubtitleLanguages(rawValue: d.string(forKey: Key.subtitleLanguages) ?? "") ?? .fr,
            autoSubtitles: d.bool(forKey: Key.autoSubtitles),
            subtitleMode: SubtitleMode(rawValue: d.string(forKey: Key.subtitleMode) ?? "") ?? .embedded,
            wholePlaylist: d.bool(forKey: Key.playlist),
            folderPath: d.string(forKey: Key.folder) ?? ""
        )
    }

    static var downloadsFolder: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }

    var folder: URL { folderPath.isEmpty ? Self.downloadsFolder : URL(fileURLWithPath: folderPath, isDirectory: true) }

    /// One line shown at the bottom of the window ("1080p · H.264 · VO").
    var summary: String {
        if kind == .audio { return "Audio M4A · \(language.short)" }
        var parts = [quality.short]
        if compatible { parts.append("H.264") }
        parts.append(language.short)
        if subtitles { parts.append("subtitles") }
        return parts.joined(separator: " · ")
    }

    func arguments(for link: String, helpers: URL) -> [String] {
        var arguments = BundledTools.ytDlpSafety + [
            "--ffmpeg-location", helpers.path,
            "--no-mtime", "--no-colors", "--newline", "--progress",
            "--progress-template", "download:KANIF-PROGRESS %(progress._percent_str)s|%(progress._eta_str)s",
            "--print", "before_dl:KANIF-TITLE %(title)s",
            "--print", "before_dl:KANIF-THUMB %(thumbnail)s",
            "--print", "after_move:KANIF-FILE %(filepath)s",
            "--no-playlist", // playlists are expanded into one job per video beforehand
        ]
        let lang = language.rawValue
        let audio = lang.isEmpty ? "ba" : "ba[language^=\(lang)]"
        switch kind {
        case .audio:
            arguments += ["-f", "\(audio)/ba/b", "-x", "--audio-format", "m4a"]
        case .video:
            arguments += ["-f", "bv*+\(audio)/bv*+ba/b"]
            var sort: [String] = []
            if compatible { sort.append("vcodec:h264") }
            sort.append(quality == .best ? "res" : "res:\(quality.rawValue)")
            if compatible { sort.append("acodec:m4a") }
            arguments += ["-S", sort.joined(separator: ","), "--merge-output-format", "mp4"]
            if subtitles {
                arguments += ["--write-subs", "--sub-langs", subtitleLanguages.rawValue]
                if autoSubtitles { arguments.append("--write-auto-subs") }
                arguments += subtitleMode == .embedded ? ["--embed-subs"] : ["--convert-subs", "srt"]
            }
        }
        // "--": the link can never be read as an option.
        arguments += ["-o", folder.path + "/%(title).150B [%(id)s].%(ext)s", "--", link]
        return arguments
    }
}

// MARK: - Downloads

/// Downloads the videos of web pages with the bundled yt-dlp (and ffmpeg to join picture and
/// sound). Any text with links becomes one job per link; a playlist becomes one job per video.
/// Two downloads run at a time, the others wait their turn in order.
@MainActor
final class VideoDownloader: ObservableObject {
    static let shared = VideoDownloader()
    static let parallel = 2

    @Published private(set) var jobs: [DownloadJob] = []

    var hasRunningJobs: Bool { jobs.contains { $0.isActive } }
    var hasFinishedJobs: Bool { jobs.contains { !$0.isActive } }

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

    // MARK: Queue

    /// Adds every new link; returns how many were added.
    @discardableResult
    func add(_ links: [String]) -> Int {
        let known = Set(jobs.map(\.link))
        let fresh = links.filter { Self.isWebLink($0) && !known.contains($0) }
        for link in fresh {
            let job = DownloadJob(link: link)
            jobs.append(job)
            Task { await resolve(job) }
        }
        return fresh.count
    }

    /// Asks yt-dlp what the link holds: one video, or a playlist to expand into one job per video.
    private func resolve(_ job: DownloadJob) async {
        let preferences = DownloadPreferences.current()
        guard let ytDlp = try? BundledTools.ytDlp() else {
            job.state = .failed("The downloader is missing from Kanif.")
            return
        }
        let result = await Shell.runCapturing(ytDlp.path, BundledTools.ytDlpSafety + [
            "--flat-playlist", "--no-warnings", "--no-colors",
            preferences.wholePlaylist ? "--yes-playlist" : "--no-playlist",
            "--print", "%(webpage_url,url)s\t%(title,id)s\t%(playlist_title,playlist|)s",
            "--", job.link,
        ])
        guard case .resolving = job.state else { return } // cancelled meanwhile
        let entries = result.output.split(separator: "\n").map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
            .filter { $0.count >= 2 && Self.isWebLink($0[0]) }
        if entries.isEmpty {
            job.state = .failed(DownloadJob.explain(result.error))
        } else if entries.count == 1 {
            job.title = entries[0][1]
            job.state = .waiting
        } else {
            // A playlist: its videos take the job's place, in order.
            let name = entries[0].count > 2 && !entries[0][2].isEmpty && entries[0][2] != "NA" ? entries[0][2] : "Playlist"
            let known = Set(jobs.map(\.link))
            let videos = entries.enumerated().compactMap { index, entry -> DownloadJob? in
                guard !known.contains(entry[0]) else { return nil }
                let video = DownloadJob(link: entry[0])
                video.title = "\(name) · \(index + 1) of \(entries.count)"
                video.playlistTitle = entry[1]
                video.state = .waiting
                return video
            }
            if let index = jobs.firstIndex(where: { $0 === job }) {
                jobs.replaceSubrange(index...index, with: videos)
            }
        }
        pump()
    }

    /// Starts waiting jobs, oldest first, while fewer than two run.
    private func pump() {
        while jobs.filter({ if case .running = $0.state { true } else { false } }).count < Self.parallel,
              let next = jobs.first(where: { if case .waiting = $0.state { true } else { false } }) {
            start(next)
        }
        refreshDock()
        if !hasRunningJobs { ToolAppDelegate.workDidFinish() }
    }

    private func start(_ job: DownloadJob) {
        job.state = .running
        do {
            let ytDlp = try BundledTools.ytDlp()
            let helpers = try BundledTools.ffmpeg().deletingLastPathComponent()
            let preferences = DownloadPreferences.current()
            job.summary = preferences.summary
            try? FileManager.default.createDirectory(at: preferences.folder, withIntermediateDirectories: true)
            let process = LineProcess(ytDlp, preferences.arguments(for: job.link, helpers: helpers),
                                      onLine: { [weak self, weak job] line, isError in
                                          job?.handle(line, isError: isError)
                                          self?.refreshDock()
                                      },
                                      onExit: { [weak self, weak job] status in
                                          job?.finish(status)
                                          self?.pump()
                                      })
            job.process = process
            try process.start()
        } catch {
            job.state = .failed(error.localizedDescription)
            pump()
        }
    }

    func cancel(_ job: DownloadJob) {
        job.cancel()
        pump()
    }

    func clearFinished() { jobs.removeAll { !$0.isActive } }
    func cancelAll() { jobs.filter(\.isActive).forEach { $0.cancel() } }

    private func refreshDock() {
        let active = jobs.filter(\.isActive)
        let running = jobs.compactMap { job -> Double? in
            if case .running = job.state { return job.progress ?? 0 } else { return nil }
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
        case done(URL)
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let link: String
    @Published var title: String
    /// For a video of a playlist: its own title (the row shows « Playlist · 2 of 12 »).
    @Published var playlistTitle: String?
    @Published var thumbnail: URL?
    @Published var progress: Double?
    @Published var detail = "Downloading ·"
    @Published var state: State = .resolving
    var summary = ""
    var process: LineProcess?
    private var file: URL?
    private var lastError: String?

    var isActive: Bool {
        switch state {
        case .resolving, .waiting, .running: true
        default: false
        }
    }

    init(link: String) {
        self.link = link
        title = URL(string: link)?.host ?? link
    }

    func handle(_ line: String, isError: Bool) {
        if line.hasPrefix("KANIF-TITLE ") {
            let found = String(line.dropFirst("KANIF-TITLE ".count))
            if playlistTitle == nil { title = found } else { playlistTitle = found }
        } else if line.hasPrefix("KANIF-THUMB ") {
            thumbnail = URL(string: String(line.dropFirst("KANIF-THUMB ".count)))
        } else if line.hasPrefix("KANIF-FILE ") {
            file = URL(fileURLWithPath: String(line.dropFirst("KANIF-FILE ".count)))
        } else if line.hasPrefix("KANIF-PROGRESS ") {
            let parts = line.dropFirst("KANIF-PROGRESS ".count).split(separator: "|", omittingEmptySubsequences: false)
            if let percent = parts.first.map({ $0.filter { "0123456789.".contains($0) } }).flatMap(Double.init) {
                progress = percent / 100
            }
            detail = "Downloading ·"
        } else if line.contains("[Merger]") || line.contains("[ExtractAudio]") || line.contains("[EmbedSubtitle]") {
            progress = nil
            detail = "Finishing…"
        } else if isError, line.hasPrefix("ERROR:") {
            lastError = String(line.dropFirst("ERROR:".count)).trimmingCharacters(in: .whitespaces)
        }
    }

    func finish(_ status: Int32) {
        process = nil
        if case .cancelled = state { return }
        if status == 0, let file {
            state = .done(file)
        } else {
            state = .failed(Self.explain(lastError))
        }
    }

    func cancel() {
        guard isActive else { return }
        state = .cancelled
        process?.interrupt()
    }

    static func explain(_ error: String?) -> String {
        guard let error, !error.isEmpty else { return "No video found at this address." }
        if error.contains("Unsupported URL") { return "No video found at this address." }
        if error.localizedCaseInsensitiveContains("sign in") || error.localizedCaseInsensitiveContains("login") {
            return "This video requires being signed in to the site."
        }
        if error.localizedCaseInsensitiveContains("private") { return "This video is private." }
        let message = error.replacingOccurrences(of: #"^(ERROR:\s*)?\[[^\]]+\]\s*[^:]*:\s*"#, with: "", options: .regularExpression)
        return message.isEmpty ? "The download failed." : message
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
        let running = jobs.filter { if case .running = $0.state { true } else { false } }.count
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
                    if VideoDownloader.shared.add(links) == 0 { NSSound.beep() }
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

struct DownloadRow: View {
    @ObservedObject var job: DownloadJob

    var body: some View {
        content
            .contextMenu {
                if case .done(let file) = job.state {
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
                }
            }
    }

    private var cancel: (symbol: String, help: String, run: () -> Void) {
        ("xmark.circle.fill", "Cancel", { VideoDownloader.shared.cancel(job) })
    }

    @ViewBuilder private var content: some View {
        switch job.state {
        case .resolving:
            JobRowView(title: job.title, status: "Looking for the video…", indeterminate: true, action: cancel) { thumb }
        case .waiting:
            JobRowView(title: job.title, status: job.playlistTitle.map { "Waiting · \($0)" } ?? "Waiting", action: cancel) { thumb }
        case .running:
            if let progress = job.progress {
                JobRowView(title: job.title, status: job.detail, progress: progress, action: cancel) { thumb }
            } else {
                JobRowView(title: job.title, status: job.detail == "Finishing…" ? "Finishing…" : "Starting…",
                           indeterminate: true, action: cancel) { thumb }
            }
        case .done(let file):
            JobRowView(title: job.title, status: "Saved to \(FileManager.default.displayName(atPath: file.deletingLastPathComponent().path))",
                       tone: .done, action: ("magnifyingglass", "Show in Finder", { NSWorkspace.shared.activateFileViewerSelecting([file]) })) { thumb }
                .onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() }
        case .failed(let message):
            JobRowView(title: job.title, status: message, tone: .failed) { thumb }
        case .cancelled:
            JobRowView(title: job.title, status: "Canceled") { thumb }
        }
    }

    private var thumb: some View { RemoteThumbnail(url: job.thumbnail) }
}

// MARK: - Settings

/// Download Video's settings, in its window (the gear or ⌘,).
struct DownloadSettings: View {
    private typealias Key = DownloadPreferences.Key
    @AppStorage(Key.kind) private var kind: DownloadKind = .video
    @AppStorage(Key.quality) private var quality: DownloadQuality = .fullHD
    @AppStorage(Key.compatible) private var compatible = true
    @AppStorage(Key.language) private var language: AudioLanguage = .original
    @AppStorage(Key.subtitles) private var subtitles = false
    @AppStorage(Key.subtitleLanguages) private var subtitleLanguages: SubtitleLanguages = .fr
    @AppStorage(Key.autoSubtitles) private var autoSubtitles = false
    @Environment(\.pageOnScreen) private var onScreen
    @AppStorage(Key.subtitleMode) private var subtitleMode: SubtitleMode = .embedded
    @AppStorage(Key.playlist) private var playlist = false
    @AppStorage(Key.folder) private var folderPath = ""
    @State private var ytDlpVersion = "…"
    @State private var updating = false
    @State private var updateMessage: String?

    private var folder: URL {
        folderPath.isEmpty ? DownloadPreferences.downloadsFolder : URL(fileURLWithPath: folderPath, isDirectory: true)
    }

    var body: some View {
        VStack(spacing: 0) {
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
                SettingRow("Download subtitles") {
                    Toggle("Download subtitles", isOn: $subtitles).toggleStyle(.switch).controlSize(.small)
                }
                Group {
                    RowDivider()
                    SettingRow("Languages") {
                        Picker("Languages", selection: $subtitleLanguages) {
                            ForEach(SubtitleLanguages.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    RowDivider()
                    SettingRow("Include automatic subtitles", detail: "Generated by the site when there are no others.") {
                        Toggle("Include automatic subtitles", isOn: $autoSubtitles).toggleStyle(.switch).controlSize(.small)
                    }
                    RowDivider()
                    SettingRow("Format") {
                        Picker("Format", selection: $subtitleMode) {
                            ForEach(SubtitleMode.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                .disabled(!subtitles)
            }
            .disabled(kind == .audio)

            SettingSection("Saving")
            SettingRow("Folder", detail: (folder.path as NSString).abbreviatingWithTildeInPath) {
                Button("Choose…", action: chooseFolder).controlSize(.small)
            }
            RowDivider()
            SettingRow("Whole playlist",
                       detail: "When the link is part of a playlist. Otherwise only the linked video is downloaded.") {
                Toggle("Whole playlist", isOn: $playlist).toggleStyle(.switch).controlSize(.small)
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
