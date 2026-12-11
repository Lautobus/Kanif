import Foundation

// Download Video's steps: describe a link, download a video as chosen, change its file later.
// Foundation only (see DownloadOffer.swift): the window calls these, and so can a check from the
// command line on real videos.

struct DownloadTools: Sendable {
    var ytDlp: URL
    var ffmpeg: URL
    /// A site's sign-in (SignIns.swift): its cookies file, and the browser they came from.
    var cookies: URL? = nil
    var userAgent: String? = nil
    var ffmpegFolder: String { ffmpeg.deletingLastPathComponent().path }

    /// yt-dlp's arguments with the sign-in, if any, right after `YtDlp.safety`.
    func withSignIn(_ arguments: [String]) -> [String] {
        guard let cookies else { return arguments }
        var signIn = ["--cookies", cookies.path]
        if let userAgent { signIn += ["--user-agent", userAgent] }
        var result = arguments
        result.insert(contentsOf: signIn, at: min(YtDlp.safety.count, result.count))
        return result
    }
}

/// The settings a download reads when it starts.
struct DownloadOptions: Sendable {
    /// H.264 and AAC when there is a choice.
    var compatible = true
    /// Subtitles as .srt files next to the video, not in it.
    var separateSubtitles = false
    /// Languages whose automatic subtitles to offer; nil: none.
    var automaticSubtitles: [String]? = nil
}

struct DownloadFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Where a download stands, for its row.
enum DownloadStage: Sendable, Equatable {
    /// Reading the video.
    case preparing
    /// What is coming ("720p", "German audio"; nil: the video itself) and how far (0…1, if known).
    case downloading(String?, Double?)
    /// Joining picture, sound and subtitles into the file.
    case finishing
}

/// A video Kanif downloaded, and what its file holds: what it takes to change the file later.
struct DownloadedVideo: Codable, Equatable {
    var link: String
    var offer: VideoOffer
    /// What the file holds: its picture's height, its audio tracks in stream order, the subtitle shown.
    var choice: VideoChoice
    /// The subtitles in the file (or next to it, as .srt), in order.
    var subtitlesInFile: [String]
    var file: URL
    /// Kanif's own folder for this video: its subtitles, the pieces fetched for a change.
    var folder: URL
    /// Subtitles as .srt files next to the video, not in it.
    var separateSubtitles: Bool

    init(link: String, offer: VideoOffer, choice: VideoChoice, subtitlesInFile: [String], file: URL, folder: URL,
         separateSubtitles: Bool) {
        self.link = link
        self.offer = offer
        self.choice = choice
        self.subtitlesInFile = subtitlesInFile
        self.file = file
        self.folder = folder
        self.separateSubtitles = separateSubtitles
    }

    private enum CodingKeys: String, CodingKey { case link, offer, choice, subtitlesInFile, file, folder, separateSubtitles }
    private struct FirstTrial: Decodable { var subtitles: [String]? }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        link = try container.decode(String.self, forKey: .link)
        offer = try container.decode(VideoOffer.self, forKey: .offer)
        choice = try container.decode(VideoChoice.self, forKey: .choice)
        // The first trial (December 11, 2026) put only the chosen subtitles in the file.
        subtitlesInFile = try container.decodeIfPresent([String].self, forKey: .subtitlesInFile)
            ?? container.decode(FirstTrial.self, forKey: .choice).subtitles ?? []
        file = try container.decode(URL.self, forKey: .file)
        folder = try container.decode(URL.self, forKey: .folder)
        separateSubtitles = try container.decode(Bool.self, forKey: .separateSubtitles)
    }
}

enum DownloadPipeline {
    // MARK: Describing a link

    /// yt-dlp's description of a link: one video, or a playlist whose entries are not described.
    static func describe(_ link: String, playlist: Bool, tools: DownloadTools) async throws -> [String: Any] {
        let result = await Shell.runCapturing(tools.ytDlp.path, tools.withSignIn(YtDlp.describe(link, playlist: playlist)))
        try Task.checkCancellation()
        guard result.status == 0, let data = result.output.data(using: .utf8),
              let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw DownloadFailure(message: explain(lastError(in: result.error)))
        }
        return info
    }

    // MARK: Downloading

    /// Downloads a video as `choice` says, into `destination`, with every subtitle it offers: they
    /// come into `folder` while the video downloads, then into the file (or next to it).
    static func download(link: String, info: [String: Any], offer: VideoOffer, choice: VideoChoice,
                         options: DownloadOptions, destination: URL, folder: URL, tools: DownloadTools,
                         report: @escaping @Sendable (DownloadStage) -> Void) async throws -> DownloadedVideo {
        report(.preparing)
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try manager.createDirectory(at: destination, withIntermediateDirectories: true)
        async let subtitlesFetched: Void = fetchSubtitles(info: info, keys: offer.subtitles.map(\.key), options: options,
                                                         original: offer.original?.language, folder: folder, tools: tools)
        // "Title (1080p FR) [id].mp4": what the file holds, in its name.
        let label = choice.label(offer)
        let output = destination.path + "/%(title).150B" + (label.isEmpty ? "" : " (\(label))") + " [%(id)s].%(ext)s"
        let fetched = try await fetch(YtDlp.video(link, choice: choice, offer: offer, compatible: options.compatible,
                                                  ffmpegFolder: tools.ffmpegFolder, output: output),
                                      what: nil, tools: tools, report: report)
        report(.finishing)
        await subtitlesFetched
        // The file as yt-dlp wrote it: the picture it found, the chosen sound, no subtitles yet.
        let written = DownloadedVideo(link: link, offer: offer,
                                      choice: VideoChoice(height: fetched.height ?? choice.height, audios: choice.audios, subtitle: nil),
                                      subtitlesInFile: [], file: fetched.file, folder: folder,
                                      separateSubtitles: options.separateSubtitles)
        var target = choice
        target.height = written.choice.height
        return try await change(written, to: target, options: options, tools: tools, report: report)
    }

    /// Writes the video's file again so that it holds `choice`, with every subtitle kept. Fetches
    /// only what is missing (the picture for another quality, an added language) and copies the
    /// rest as it is, without re-encoding. The old file stays until the new one replaces it.
    static func change(_ video: DownloadedVideo, to choice: VideoChoice, options: DownloadOptions,
                       tools: DownloadTools, report: @escaping @Sendable (DownloadStage) -> Void) async throws -> DownloadedVideo {
        let manager = FileManager.default
        guard manager.fileExists(atPath: video.file.path) else {
            throw DownloadFailure(message: "The video is no longer in its folder.")
        }
        try manager.createDirectory(at: video.folder, withIntermediateDirectories: true)
        var result = video
        var pieces: [URL] = []
        defer { pieces.forEach { try? manager.removeItem(at: $0) } }

        // Another quality: the picture alone, the sound and subtitles stay.
        var picture: URL?
        if choice.height != video.choice.height {
            let fetched = try await fetch(YtDlp.picture(video.link, height: choice.height, compatible: options.compatible,
                                                        ffmpegFolder: tools.ffmpegFolder, output: video.folder.path + "/picture.%(ext)s"),
                                          what: choice.height.map { "\($0)p" }, tools: tools, report: report)
            picture = fetched.file
            pieces.append(fetched.file)
            result.choice.height = fetched.height ?? choice.height
        }
        // Added tracks: each sound alone.
        var sounds: [String: String] = [:]
        for key in choice.audios where !video.choice.audios.contains(key) {
            guard let track = video.offer.audio(key) else { continue }
            let fetched = try await fetch(YtDlp.sound(video.link, track: track, compatible: options.compatible,
                                                      ffmpegFolder: tools.ffmpegFolder, output: video.folder.path + "/sound-\(key).%(ext)s"),
                                          what: "\(track.name) audio", tools: tools, report: report)
            sounds[key] = fetched.file.path
            pieces.append(fetched.file)
        }
        // Every subtitle there is on disk, in the offer's order; the one to show among them.
        let onDisk = subtitleFiles(in: video.folder)
        let subtitles = video.offer.subtitles.map(\.key).filter { onDisk[$0] != nil }
        let shown = choice.subtitle.flatMap { subtitles.contains($0) ? $0 : nil }
        try Task.checkCancellation()

        report(.finishing)
        let soundChanged = picture != nil || choice.audios != video.choice.audios
        if video.separateSubtitles {
            if soundChanged { try await compose(video, picture: picture, sounds: sounds, audios: choice.audios, subtitles: [], shown: nil, tools: tools) }
            if subtitles != video.subtitlesInFile {
                try await writeSubtitleFiles(for: video, keys: subtitles, removing: video.subtitlesInFile, files: onDisk, tools: tools)
            }
        } else if soundChanged || subtitles != video.subtitlesInFile || shown != video.choice.subtitle {
            let embedded = subtitles.map { key in
                let track = video.offer.subtitle(key)
                return (file: onDisk[key]!.path, language: track?.language ?? key, name: track?.name ?? key)
            }
            try await compose(video, picture: picture, sounds: sounds, audios: choice.audios, subtitles: embedded,
                              shown: shown.flatMap { subtitles.firstIndex(of: $0) }, tools: tools)
        }
        result.choice.audios = choice.audios
        result.choice.subtitle = shown
        result.subtitlesInFile = subtitles
        result.file = renamed(result.file, from: video.choice.label(video.offer), to: result.choice.label(video.offer),
                              subtitles: result.separateSubtitles ? subtitles : [])
        return result
    }

    /// The file's name follows what it holds: "Title (432p, French) [id].mp4" becomes "Title (720p,
    /// English) [id].mp4", its .srt files with it. The name stays if the new one is taken.
    static func renamed(_ file: URL, from old: String, to new: String, subtitles: [String]) -> URL {
        guard old != new else { return file }
        let name = file.deletingPathExtension().lastPathComponent
        guard let id = name.range(of: #" \[[^\[\]]+\]$"#, options: .regularExpression) else { return file }
        var title = String(name[..<id.lowerBound])
        // The label it had, whatever its wording ("(1080p, French)", earlier "(1080p EN+FR)"):
        // parentheses that start with a height. A title's own ones ("(1/3)") stay.
        if let label = title.range(of: #" \(\d{3,4}p[^()]*\)$"#, options: .regularExpression) { title.removeSubrange(label) }
        let stem = title + (new.isEmpty ? "" : " (\(new))") + name[id]
        let folder = file.deletingLastPathComponent()
        let target = folder.appendingPathComponent(stem).appendingPathExtension(file.pathExtension)
        let manager = FileManager.default
        guard !manager.fileExists(atPath: target.path), (try? manager.moveItem(at: file, to: target)) != nil else { return file }
        for key in subtitles {
            try? manager.moveItem(at: folder.appendingPathComponent("\(name).\(key).srt"),
                                  to: folder.appendingPathComponent("\(stem).\(key).srt"))
        }
        return target
    }

    // MARK: Steps

    /// Runs yt-dlp for one download: reports the progress, returns the file it wrote (and the
    /// height of its picture, when it says).
    static func fetch(_ arguments: [String], what: String?, tools: DownloadTools,
                      report: @escaping @Sendable (DownloadStage) -> Void) async throws -> (file: URL, height: Int?) {
        final class Found: @unchecked Sendable {
            let lock = NSLock()
            var file: String?
            var height: Int?
            var error: String?
            /// The files yt-dlp writes to, to remove what is left of them if it stops halfway.
            var destinations: [String] = []
        }
        let found = Found()
        let status = await Shell.stream(tools.ytDlp.path, tools.withSignIn(arguments)) { line, isError in
            if line.hasPrefix(YtDlp.file) {
                found.lock.withLock { found.file = String(line.dropFirst(YtDlp.file.count)) }
            } else if line.hasPrefix(YtDlp.height) {
                found.lock.withLock { found.height = Int(line.dropFirst(YtDlp.height.count)) }
            } else if line.hasPrefix(YtDlp.progress) {
                let percent = line.dropFirst(YtDlp.progress.count).prefix { $0 != "|" }.filter { "0123456789.".contains($0) }
                report(.downloading(what, Double(percent).map { min(max($0 / 100, 0), 1) }))
            } else if line.hasPrefix(YtDlp.target) {
                found.lock.withLock { found.destinations.append(String(line.dropFirst(YtDlp.target.count))) }
            } else if line.contains("[Merger]") || line.contains("[ExtractAudio]") || line.contains("[VideoRemuxer]") {
                report(.finishing)
            } else if isError, line.hasPrefix("ERROR:") {
                found.lock.withLock { found.error = line }
            }
        }
        let (file, height, error, destinations) = found.lock.withLock { (found.file, found.height, found.error, found.destinations) }
        if Task.isCancelled || status != 0 || file == nil { removePartial(destinations) }
        try Task.checkCancellation()
        guard status == 0, let file else { throw DownloadFailure(message: explain(error)) }
        return (URL(fileURLWithPath: file), height)
    }

    /// What a stopped download leaves next to the file it was making ("Title [id].mp4"): its pieces
    /// ("….mp4.part", "….f137.mp4.part-Frag12.part", "….ytdl") and the streams not joined yet
    /// ("….f137.mp4"). Never the file itself: one already there (downloaded before) stays.
    private static func removePartial(_ targets: [String]) {
        let manager = FileManager.default
        for target in targets {
            let url = URL(fileURLWithPath: target)
            let name = url.lastPathComponent
            let stem = url.deletingPathExtension().lastPathComponent + "."
            let folder = url.deletingLastPathComponent()
            let names = (try? manager.contentsOfDirectory(atPath: folder.path)) ?? []
            for other in names where other != name && other.hasPrefix(stem) {
                let rest = other.dropFirst(stem.count)
                let piece = rest.contains(".part") || rest.hasSuffix(".ytdl") || (rest.hasPrefix("f") && rest.contains("."))
                if piece { try? manager.removeItem(at: folder.appendingPathComponent(other)) }
            }
        }
    }

    /// Fetches subtitle tracks into the video's folder ("subtitles/s.<key>.vtt"). A track that
    /// fails is simply missing: the video comes anyway.
    static func fetchSubtitles(info: [String: Any], keys: [String], options: DownloadOptions, original: String?,
                               folder: URL, tools: DownloadTools) async {
        guard !keys.isEmpty else { return }
        let manager = FileManager.default
        let subtitles = folder.appendingPathComponent("subtitles", isDirectory: true)
        try? manager.createDirectory(at: subtitles, withIntermediateDirectories: true)
        let description = folder.appendingPathComponent("description.json")
        let rewritten = YtDlp.subtitleInfo(info, automatic: options.automaticSubtitles, original: original)
        guard let data = try? JSONSerialization.data(withJSONObject: rewritten), (try? data.write(to: description)) != nil else { return }
        defer { try? manager.removeItem(at: description) } // the site's addresses, of no use later
        // yt-dlp can stop on a track it can't read (TED's Vietnamese, December 2026), whatever
        // --ignore-errors says: that track is left out, and the others are asked again.
        var remaining = keys
        for _ in 0..<5 where !remaining.isEmpty && !Task.isCancelled {
            let status = await Shell.stream(tools.ytDlp.path, tools.withSignIn(YtDlp.subtitles(infoFile: description.path, keys: remaining,
                                                                                                folder: subtitles.path))) { _, _ in }
            let broken = removePieces(in: subtitles)
            let onDisk = subtitleFiles(in: folder)
            remaining = remaining.filter { onDisk[$0] == nil && !broken.contains($0) }
            if status == 0 || broken.isEmpty { break }
        }
    }

    /// Removes what yt-dlp left of the tracks it was writing when it stopped; returns their keys.
    private static func removePieces(in subtitles: URL) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: subtitles.path)) ?? []
        var keys = Set<String>()
        for name in names where name.hasPrefix("s.") && (name.contains(".part") || name.hasSuffix(".ytdl")) {
            if let key = name.dropFirst(2).split(separator: ".").first { keys.insert(String(key)) }
            try? FileManager.default.removeItem(at: subtitles.appendingPathComponent(name))
        }
        return keys
    }

    /// The subtitle files kept for a video, by key.
    static func subtitleFiles(in folder: URL) -> [String: URL] {
        let subtitles = folder.appendingPathComponent("subtitles", isDirectory: true)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: subtitles.path)) ?? []
        var files: [String: URL] = [:]
        for name in names where name.hasPrefix("s.") {
            // "s.<key>.<ext>"; yt-dlp's pieces while it works end otherwise (".part", ".ytdl").
            let parts = name.dropFirst(2).split(separator: ".")
            guard parts.count == 2, ["vtt", "srt", "ass", "ttml"].contains(parts[1]) else { continue }
            files[String(parts[0])] = subtitles.appendingPathComponent(name)
        }
        return files
    }

    /// Writes the file again from its own picture and sound (or a new picture, added sounds), with
    /// these subtitles, then puts it in the old one's place.
    private static func compose(_ video: DownloadedVideo, picture: URL?, sounds: [String: String], audios keys: [String],
                                subtitles: [(file: String, language: String, name: String)], shown: Int?,
                                tools: DownloadTools) async throws {
        let folder = video.file.deletingLastPathComponent()
        let temporary = folder.appendingPathComponent(".\(video.file.deletingPathExtension().lastPathComponent).kanif-\(UUID().uuidString.prefix(8)).mp4")
        let composition = Composition(base: video.file.path, baseAudios: video.choice.audios, picture: picture?.path,
                                      sounds: sounds, audios: keys.compactMap { video.offer.audio($0) },
                                      subtitles: subtitles, shown: shown, output: temporary.path)
        let result = await Shell.runCapturing(tools.ffmpeg.path, composition.arguments)
        guard result.status == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw DownloadFailure(message: "The video couldn't be written again. \(lastError(in: result.error) ?? "")"
                .trimmingCharacters(in: .whitespaces))
        }
        _ = try FileManager.default.replaceItemAt(video.file, withItemAt: temporary)
    }

    /// Separate subtitles: "<video>.<key>.srt" next to the video, for each key; the others removed.
    private static func writeSubtitleFiles(for video: DownloadedVideo, keys: [String], removing old: [String],
                                           files: [String: URL], tools: DownloadTools) async throws {
        let base = video.file.deletingPathExtension().path
        for key in old where !keys.contains(key) {
            try? FileManager.default.removeItem(atPath: "\(base).\(key).srt")
        }
        for key in keys {
            guard let source = files[key] else { continue }
            _ = await Shell.runCapturing(tools.ffmpeg.path, ["-v", "error", "-y", "-i", source.path, "-f", "srt", "\(base).\(key).srt"])
        }
    }

    // MARK: Errors

    static func lastError(in text: String) -> String? {
        text.split(separator: "\n").last { $0.hasPrefix("ERROR:") }.map(String.init)
            ?? text.split(separator: "\n").last.map(String.init)
    }

    static let signInMessage = "This video requires being signed in to the site."
    static let privateMessage = "This video is private."

    /// yt-dlp's error, as a sentence for the row.
    static func explain(_ error: String?) -> String {
        guard let error, !error.isEmpty else { return "No video found at this address." }
        if error.contains("Unsupported URL") { return "No video found at this address." }
        if ["sign in", "login", "logged-in", "log in"].contains(where: error.localizedCaseInsensitiveContains) {
            return signInMessage
        }
        if error.localizedCaseInsensitiveContains("private") { return privateMessage }
        let message = error.replacingOccurrences(of: #"^(ERROR:\s*)?\[[^\]]+\]\s*[^:]*:\s*"#, with: "", options: .regularExpression)
        return message.isEmpty ? "The download failed." : message
    }
}

// MARK: - History

/// Download Video's list, kept between launches until "Clear finished": each video's file, what it
/// holds, and its own folder (subtitles kept) in Application Support.
struct DownloadHistory {
    struct Entry: Codable {
        var id: UUID
        var title: String
        var thumbnail: String?
        var link: String
        var file: URL
        /// Finds the file again after a move (same disk).
        var bookmark: Data?
        /// Nil for audio-only downloads: nothing to change.
        var video: DownloadedVideo?
    }

    let folder: URL

    static var standard: DownloadHistory {
        DownloadHistory(folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kanif/Download Video", isDirectory: true))
    }

    private var list: URL { folder.appendingPathComponent("history.json") }

    func videoFolder(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString, isDirectory: true) }

    func load() -> [Entry] {
        guard let data = try? Data(contentsOf: list), var entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        for index in entries.indices {
            guard let bookmark = entries[index].bookmark else { continue }
            var stale = false
            if let moved = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale), moved != entries[index].file {
                entries[index].file = moved
                entries[index].video?.file = moved
            }
        }
        return entries
    }

    func save(_ entries: [Entry]) {
        var entries = entries
        for index in entries.indices {
            entries[index].bookmark = try? entries[index].file.bookmarkData()
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: list, options: .atomic) }
    }

    /// A video's own folder, when it leaves the list (its file stays where it is).
    func forget(_ id: UUID) { try? FileManager.default.removeItem(at: videoFolder(id)) }

    /// Everything, when the list isn't kept between launches.
    func clear() { try? FileManager.default.removeItem(at: folder) }
}
