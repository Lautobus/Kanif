import Foundation

// Download Video, per video: what a video offers (qualities, audio languages, subtitles), what goes
// into its file, and the commands that get it there. Foundation only: no window, so the whole
// pipeline can be checked from the command line on real videos.

// MARK: - What a video offers

/// What a video offers, read once from yt-dlp's description of it (`-J`). Kept with the video in
/// the history, so its menus still work after the download.
struct VideoOffer: Codable, Equatable {
    struct Quality: Codable, Equatable, Hashable {
        var height: Int
        /// Estimated size of the picture alone, in bytes.
        var bytes: Int64?
    }

    struct Audio: Codable, Equatable, Hashable {
        enum Kind: String, Codable {
            case standard
            /// The pictures told, for the blind and visually impaired (Arte "audiodescription",
            /// YouTube "descriptive").
            case description
            /// Dialogue made clearer (Arte "confort audio").
            case clearDialogue
        }

        /// One per track, and the same from one video to the next: "en", "fr-ad", "de-clear".
        var key: String
        /// yt-dlp's code ("pt", "en-US"), the one its format filters take.
        var language: String
        var kind: Kind
        var original: Bool
        var bytes: Int64?
    }

    struct Subtitle: Codable, Equatable, Hashable {
        /// One per track, and the same from one video to the next: "fr", "fr-sdh", "fr-forced", "en-auto".
        var key: String
        var language: String
        /// For the deaf and hard of hearing: the sounds are described too.
        var sdh: Bool
        /// Only the passages in another language (a sign, a line in German in a French film).
        var forced: Bool
        /// Made by the site (speech recognition, machine translation).
        var automatic: Bool
    }

    var id: String
    var title: String
    var site: String
    var duration: Double?
    var thumbnail: String?
    /// Highest first.
    var qualities: [Quality]
    /// The original first. Empty when the site doesn't say which language its sound is in.
    var audios: [Audio]
    var subtitles: [Subtitle]

    /// - compatible: estimate sizes on H.264 pictures, what "Prefer compatibility" downloads.
    /// - automatic: languages whose automatic subtitles to offer (besides the original language),
    ///   only where the video has no subtitles of its own in that language. Nil: none.
    init?(info: [String: Any], compatible: Bool, automatic: [String]?) {
        guard let id = info["id"] as? String else { return nil }
        self.id = id
        title = info["title"] as? String ?? id
        site = info["webpage_url_domain"] as? String ?? info["extractor_key"] as? String ?? ""
        duration = (info["duration"] as? NSNumber)?.doubleValue
        thumbnail = info["thumbnail"] as? String
        let formats = info["formats"] as? [[String: Any]] ?? []
        qualities = Self.qualities(formats, duration: duration, compatible: compatible)
        let audios = Self.audios(formats, duration: duration)
        self.audios = audios
        let originals = audios.filter(\.original).map(\.language)
        subtitles = Self.subtitleTracks(info, automatic: automatic.map { $0 + originals }).map(\.track)
    }

    var original: Audio? { audios.first(where: \.original) ?? audios.first }

    func audio(_ key: String) -> Audio? { audios.first { $0.key == key } }

    func subtitle(_ key: String) -> Subtitle? { subtitles.first { $0.key == key } }

    // MARK: Reading yt-dlp's formats

    static func size(_ format: [String: Any], duration: Double?) -> Int64? {
        for key in ["filesize", "filesize_approx"] {
            if let bytes = (format[key] as? NSNumber)?.int64Value, bytes > 0 { return bytes }
        }
        if let kbps = (format["tbr"] as? NSNumber)?.doubleValue, kbps > 0, let duration, duration > 0 {
            return Int64(kbps * 125 * duration)
        }
        return nil
    }

    private static func larger(_ a: Int64?, _ b: Int64?) -> Int64? {
        guard let a else { return b }
        guard let b else { return a }
        return max(a, b)
    }

    static func qualities(_ formats: [[String: Any]], duration: Double?, compatible: Bool) -> [Quality] {
        var sizes: [Int: (h264: Bool, h264Bytes: Int64?, bytes: Int64?)] = [:]
        for format in formats {
            let vcodec = format["vcodec"] as? String
            guard vcodec != "none", let height = (format["height"] as? NSNumber)?.intValue, height > 0,
                  format["ext"] as? String != "mhtml" else { continue } // mhtml: storyboards
            let bytes = size(format, duration: duration)
            var entry = sizes[height] ?? (false, nil, nil)
            if let vcodec, vcodec.hasPrefix("avc") || vcodec.hasPrefix("h264") {
                entry.h264 = true
                entry.h264Bytes = larger(entry.h264Bytes, bytes)
            }
            entry.bytes = larger(entry.bytes, bytes)
            sizes[height] = entry
        }
        // Preferring H.264 means its heights only, when there are some: a 4K picture in VP9
        // would never come.
        let h264 = compatible && sizes.values.contains { $0.h264 }
        return sizes.keys.sorted(by: >).compactMap { height in
            let entry = sizes[height]!
            if h264 && !entry.h264 { return nil }
            return Quality(height: height, bytes: h264 ? entry.h264Bytes ?? entry.bytes : entry.bytes)
        }
    }

    /// What kind of sound a format holds, from its name: Arte writes it in its format ids
    /// ("…audio_0-français__audiodescription_", "…__confort_audio_", "…anglais__VO_"), YouTube in
    /// its notes ("English (US) original (default)", "descriptive").
    static func audioKind(_ format: [String: Any]) -> (kind: Audio.Kind, original: Bool) {
        let id = format["format_id"] as? String ?? ""
        let note = (format["format_note"] as? String ?? "").lowercased()
        let lowered = id.lowercased()
        if lowered.contains("audiodescription") || note.contains("audio description") || note.contains("descriptive") {
            return (.description, false)
        }
        if lowered.contains("confort_audio") || note.contains("confort audio") { return (.clearDialogue, false) }
        // Arte names its versions in French: "originale" holds "original".
        return (.standard, id.contains("_VO_") || note.contains("original"))
    }

    static func audios(_ formats: [[String: Any]], duration: Double?) -> [Audio] {
        var order: [String] = []
        var found: [String: (track: Audio, preference: Int)] = [:]
        // Audio alone: no picture, and a sound (Arte doesn't name its codec).
        for format in formats where format["vcodec"] as? String == "none" && format["acodec"] as? String != "none" {
            guard let language = format["language"] as? String, !language.isEmpty else { continue }
            let (kind, original) = audioKind(format)
            let key = language + (kind == .description ? "-ad" : kind == .clearDialogue ? "-clear" : "")
            let preference = (format["language_preference"] as? NSNumber)?.intValue ?? -1
            if found[key] == nil { order.append(key) }
            var entry = found[key] ?? (Audio(key: key, language: language, kind: kind, original: false, bytes: nil), preference)
            entry.preference = max(entry.preference, preference)
            if original { entry.track.original = true }
            if format["ext"] as? String == "m4a" || entry.track.bytes == nil {
                entry.track.bytes = larger(entry.track.bytes, size(format, duration: duration))
            }
            found[key] = entry
        }
        var tracks = order.map { found[$0]!.track }
        let standard = tracks.filter { $0.kind == .standard }
        if standard.count == 1 { tracks = tracks.map { var track = $0; track.original = track.kind == .standard; return track } }
        if tracks.filter(\.original).count != 1 {
            // None said to be original (or several): the standard track the site prefers.
            let best = order.filter { found[$0]!.track.kind == .standard }.max { found[$0]!.preference < found[$1]!.preference }
            for index in tracks.indices { tracks[index].original = tracks[index].key == best }
        }
        return tracks.sorted { a, b in
            if a.original != b.original { return a.original }
            let (nameA, nameB) = (languageName(a.language), languageName(b.language))
            if nameA != nameB { return nameA < nameB }
            return a.kind == .standard && b.kind != .standard
        }
    }

    /// The video's subtitles, one entry per track with yt-dlp's entries for it (its formats). A
    /// standard track and its SDH version stay apart even where the site files them under one code
    /// (Arte: "en" holds both, "fr-acc" is French SDH).
    static func subtitleTracks(_ info: [String: Any], automatic: [String]?) -> [(track: Subtitle, entries: [[String: Any]])] {
        var groups: [String: (track: Subtitle, entries: [[String: Any]])] = [:]
        let manual = info["subtitles"] as? [String: [[String: Any]]] ?? [:]
        for (code, entries) in manual where !["live_chat", "danmaku", "rechat", "comments"].contains(code) {
            let accessible = code.hasSuffix("-acc")
            let forced = code.hasSuffix("-forced") // Arte
            let language = accessible ? String(code.dropLast(4)) : forced ? String(code.dropLast(7)) : code
            for entry in entries {
                let sdh = !forced && (accessible || isSDH(entry))
                let key = language + (sdh ? "-sdh" : forced ? "-forced" : "")
                groups[key, default: (Subtitle(key: key, language: language, sdh: sdh, forced: forced, automatic: false), [])].entries.append(entry)
            }
        }
        if let automatic {
            let mine = Set(groups.values.map { primary($0.track.language) })
            let wanted = Set(automatic.map(primary))
            let captions = info["automatic_captions"] as? [String: [[String: Any]]] ?? [:]
            for (code, entries) in captions where wanted.contains(primary(code)) && !mine.contains(primary(code)) {
                // YouTube offers the original speech ("en-orig") and translations of it ("en"): one per language.
                if captions.keys.contains(code + "-orig") { continue }
                let language = code.hasSuffix("-orig") ? String(code.dropLast(5)) : code
                let key = language + "-auto"
                groups[key] = (Subtitle(key: key, language: language, sdh: false, forced: false, automatic: true), entries)
            }
        }
        return groups.values.sorted { a, b in
            if a.track.automatic != b.track.automatic { return !a.track.automatic }
            let (nameA, nameB) = (languageName(a.track.language), languageName(b.track.language))
            if nameA != nameB { return nameA < nameB }
            // Standard, then SDH, then forced.
            func rank(_ track: Subtitle) -> Int { track.forced ? 2 : track.sdh ? 1 : 0 }
            return rank(a.track) < rank(b.track)
        }
    }

    /// Arte's SDH tracks ("…_st_SM-ANG_…", "…_st_VF-MAL_…"), or a name saying so.
    static func isSDH(_ entry: [String: Any]) -> Bool {
        let url = entry["url"] as? String ?? ""
        if url.range(of: #"_st_SM-|-MAL[_.]"#, options: .regularExpression) != nil { return true }
        let name = (entry["name"] as? String ?? "").lowercased()
        return name.range(of: #"\b(sdh|cc)\b|hard of hearing|malentendants|hörgeschädigte"#, options: .regularExpression) != nil
    }
}

// MARK: - Languages

/// "pt-BR" → "pt".
func primary(_ language: String) -> String {
    String(language.split(separator: "-").first ?? Substring(language)).lowercased()
}

/// "pt" → "Portuguese", "pt-BR" → "Portuguese (Brazil)". In English, like Kanif.
func languageName(_ code: String) -> String {
    Locale(identifier: "en").localizedString(forIdentifier: code) ?? code
}

/// The three-letter code a video file carries ("fra"), "und" when unknown.
func languageCode3(_ code: String) -> String {
    Locale.Language(identifier: code).languageCode?.identifier(.alpha3) ?? "und"
}

extension VideoOffer.Subtitle {
    /// "French", "English SDH", "French (forced)", "German (automatic)".
    var name: String {
        languageName(language) + (sdh ? " SDH" : "") + (forced ? " (forced)" : "") + (automatic ? " (automatic)" : "")
    }

    /// For a narrow button: "French", "French SDH".
    var shortName: String { languageName(primary(language)) + (sdh ? " SDH" : "") + (forced ? " (forced)" : "") }
}

extension VideoOffer.Audio {
    /// "English (original)", "French (audio description)", "German (clear dialogue)".
    var name: String {
        switch kind {
        case .standard: languageName(language) + (original ? " (original)" : "")
        case .description: languageName(language) + " (audio description)"
        case .clearDialogue: languageName(language) + " (clear dialogue)"
        }
    }

    /// For a narrow button: "English", "French AD".
    var shortName: String {
        languageName(primary(language)) + (kind == .description ? " AD" : kind == .clearDialogue ? " (clear)" : "")
    }

    /// yt-dlp's selector for this track and no other: a standard track leaves the described and
    /// clearer versions of its language out.
    var selector: String {
        let audio = "ba[language=\(language)]"
        switch kind {
        case .standard: return audio + "[format_id!*=?audiodescription][format_id!*=?confort_audio][format_note!*=?descriptive]"
        case .description: return "(\(audio)[format_id*=audiodescription]/\(audio)[format_note*=descriptive])"
        case .clearDialogue: return audio + "[format_id*=confort_audio]"
        }
    }
}

// MARK: - What goes into the file

/// What goes into a video's file, besides every subtitle (they weigh nothing, they all come in):
/// its picture, its sound, and which subtitle shows when it opens. Written in terms that carry over
/// from one video to the next (a height, track keys), so a choice made for one video can start the
/// next one.
struct VideoChoice: Codable, Equatable {
    /// The highest picture wanted; nil: the best there is.
    var height: Int?
    /// Audio tracks ("en", "fr-ad"), in order. Empty: the video's own sound, whatever its language.
    var audios: [String]
    /// The subtitle shown when the video opens ("fr", "en-sdh"); nil: none.
    var subtitle: String?

    init(height: Int?, audios: [String], subtitle: String?) {
        self.height = height
        self.audios = audios
        self.subtitle = subtitle
    }

    private enum CodingKeys: String, CodingKey { case height, audios, subtitle, subtitles }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        height = try container.decodeIfPresent(Int.self, forKey: .height)
        audios = try container.decodeIfPresent([String].self, forKey: .audios) ?? []
        // The first trial (December 11, 2026) kept the subtitles put in the file: the first showed.
        subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
            ?? container.decodeIfPresent([String].self, forKey: .subtitles)?.first
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(height, forKey: .height)
        try container.encode(audios, forKey: .audios)
        try container.encodeIfPresent(subtitle, forKey: .subtitle)
    }

    /// The same wish, made for this video: what it actually offers.
    func fitted(to offer: VideoOffer) -> VideoChoice {
        let heights = offer.qualities.map(\.height)
        let height = self.height.flatMap { wanted in heights.first { $0 <= wanted } ?? heights.last } ?? heights.first

        var audios: [String] = []
        for wanted in self.audios {
            // The same track, else the same kind in the same language ("en" for "en-US"), else the
            // language's standard track.
            let kind: VideoOffer.Audio.Kind = wanted.hasSuffix("-ad") ? .description : wanted.hasSuffix("-clear") ? .clearDialogue : .standard
            let same = offer.audios.filter { primary($0.language) == primary(wanted) }
            let match = offer.audios.first { $0.key.lowercased() == wanted.lowercased() }
                ?? same.first { $0.kind == kind } ?? same.first { $0.kind == .standard }
            if let match, !audios.contains(match.key) { audios.append(match.key) }
        }
        if audios.isEmpty, let original = offer.original { audios = [original.key] }

        return VideoChoice(height: height, audios: audios, subtitle: subtitle.flatMap(offer.subtitleMatching))
    }
}

extension VideoChoice {
    /// For the file's name, in words: "1080p, French", "720p, French audio description"; "720p"
    /// when the sound's language is unknown.
    func label(_ offer: VideoOffer) -> String {
        var parts: [String] = []
        if let height { parts.append("\(height)p") }
        let sounds = audios.compactMap { offer.audio($0) }.map { track in
            languageName(primary(track.language))
                + (track.kind == .description ? " audio description" : track.kind == .clearDialogue ? " clear dialogue" : "")
        }
        if !sounds.isEmpty { parts.append(sounds.joined(separator: " + ")) }
        return parts.joined(separator: ", ")
    }
}

extension VideoOffer {
    /// The track for a subtitle wish: the same key, else the same language under another code
    /// ("fr-FR") and of the same kind (SDH, forced, automatic), else that language's plain track.
    func subtitleMatching(_ wanted: String) -> String? {
        if let same = subtitles.first(where: { $0.key.lowercased() == wanted.lowercased() }) { return same.key }
        let sdh = wanted.hasSuffix("-sdh"), forced = wanted.hasSuffix("-forced"), automatic = wanted.hasSuffix("-auto")
        let same = subtitles.filter { primary($0.language) == primary(wanted) }
        return (same.first { $0.sdh == sdh && $0.forced == forced && $0.automatic == automatic }
                ?? same.first { !$0.automatic && !$0.forced } ?? same.first { !$0.forced })?.key
    }
}

// MARK: - Commands

/// yt-dlp's arguments for each step. Every call starts with `YtDlp.safety`, every link comes after `--`.
enum YtDlp {
    /// Before any other yt-dlp argument: no configuration file and no plugins, wherever they are, so
    /// nothing on the Mac can change what Kanif's yt-dlp runs.
    static let safety = ["--ignore-config", "--no-plugin-dirs"]

    static let progress = "KANIF-PROGRESS "
    static let file = "KANIF-FILE "
    static let height = "KANIF-HEIGHT "
    /// The file a download is about to write, to clean up after it if it stops halfway.
    static let target = "KANIF-TARGET "

    /// A link's description, as JSON: one video, or a playlist and its entries (not described).
    static func describe(_ link: String, playlist: Bool) -> [String] {
        safety + ["-J", "--flat-playlist", "--no-warnings", "--no-colors",
                  playlist ? "--yes-playlist" : "--no-playlist", "--", link]
    }

    private static func downloading(ffmpegFolder: String) -> [String] {
        safety + ["--ffmpeg-location", ffmpegFolder,
                  "--no-mtime", "--no-colors", "--newline", "--progress", "--no-playlist",
                  "--progress-template", "download:\(progress)%(progress._percent_str)s|%(progress._eta_str)s",
                  "--print", "before_dl:\(target)%(filename)s",
                  "--print", "after_move:\(file)%(filepath)s", "--print", "after_move:\(height)%(height)s"]
    }

    private static func sort(_ height: Int?, compatible: Bool) -> [String] {
        var fields: [String] = []
        if compatible { fields.append("vcodec:h264") }
        fields.append(height.map { "res:\($0)" } ?? "res")
        if compatible { fields.append("acodec:m4a") }
        return ["-S", fields.joined(separator: ",")]
    }

    /// Picture and sound as the choice says, in one MP4. The subtitles come apart (see `subtitles`).
    static func video(_ link: String, choice: VideoChoice, offer: VideoOffer, compatible: Bool, ffmpegFolder: String,
                      output: String) -> [String] {
        let chosen = choice.audios.compactMap { offer.audio($0)?.selector }
        let sounds = chosen.isEmpty ? ["ba"] : chosen
        var arguments = downloading(ffmpegFolder: ffmpegFolder)
            + ["-f", "bv*+\(sounds.joined(separator: "+"))/bv*+ba/b"]
            + sort(choice.height, compatible: compatible)
            + ["--merge-output-format", "mp4", "--remux-video", "mp4"]
        if sounds.count > 1 { arguments.append("--audio-multistreams") }
        return arguments + ["-o", output, "--", link]
    }

    /// The picture alone, for a change of quality after the download.
    static func picture(_ link: String, height: Int?, compatible: Bool, ffmpegFolder: String, output: String) -> [String] {
        downloading(ffmpegFolder: ffmpegFolder) + ["-f", "bv*/b"] + sort(height, compatible: compatible)
            + ["-o", output, "--", link]
    }

    /// One audio track alone, added after the download. That track or nothing: another one would
    /// come under its name.
    static func sound(_ link: String, track: VideoOffer.Audio, compatible: Bool, ffmpegFolder: String, output: String) -> [String] {
        downloading(ffmpegFolder: ffmpegFolder) + ["-f", track.selector] + sort(nil, compatible: compatible)
            + ["-o", output, "--", link]
    }

    /// Audio only, as M4A (the "Audio Only" setting). The preferred language as the settings give
    /// it ("en" finds "en-US").
    static func audioOnly(_ link: String, language: String?, ffmpegFolder: String, output: String) -> [String] {
        let wanted = language.map { "ba[language^=\($0)]/" } ?? ""
        return downloading(ffmpegFolder: ffmpegFolder) + ["-f", "\(wanted)ba/b", "-x", "--audio-format", "m4a",
                                                          "-o", output, "--", link]
    }

    /// Subtitle files from a description rewritten by `subtitleInfo`: "s.<key>.vtt" in `folder`,
    /// where yt-dlp also keeps its pieces while it works. One track that fails leaves the others.
    static func subtitles(infoFile: String, keys: [String], folder: String) -> [String] {
        safety + ["--no-colors", "--no-warnings", "--ignore-errors", "--load-info-json", infoFile,
                  "--skip-download", "--write-subs", "--sub-langs", keys.joined(separator: ","),
                  "--sub-format", "vtt/srt/best", "--concurrent-fragments", "4",
                  "--paths", folder, "-o", "s.%(ext)s"]
    }

    /// The description with its subtitles filed one track per key (`VideoOffer.subtitleTracks`),
    /// automatic ones included, so yt-dlp fetches exactly the tracks the menus show.
    static func subtitleInfo(_ info: [String: Any], automatic: [String]?, original: String?) -> [String: Any] {
        var copy = info
        let tracks = VideoOffer.subtitleTracks(info, automatic: automatic.map { $0 + (original.map { [$0] } ?? []) })
        copy["subtitles"] = Dictionary(uniqueKeysWithValues: tracks.map { ($0.track.key, $0.entries) })
        copy["automatic_captions"] = [String: Any]()
        copy["requested_subtitles"] = nil
        return copy
    }
}

/// ffmpeg's arguments to write a video's file again without downloading it: its picture and sound
/// copied as they are (no re-encoding), audio languages and subtitles added or removed.
struct Composition {
    /// The file as it is.
    var base: String
    /// The tracks of its audio streams (keys), in order. Empty: unknown, all are kept.
    var baseAudios: [String]
    /// A new picture, to use instead of the base's.
    var picture: String?
    /// Fetched audio files, by key.
    var sounds: [String: String] = [:]
    /// The audio tracks wanted, in order.
    var audios: [VideoOffer.Audio]
    /// Subtitle files to embed, in order.
    var subtitles: [(file: String, language: String, name: String)]
    /// The one among them shown when the video opens; nil: none.
    var shown: Int? = nil
    var output: String

    var arguments: [String] {
        var arguments = ["-v", "error", "-y", "-i", base]
        var next = 1
        var pictureInput = 0
        if let picture {
            arguments += ["-i", picture]
            pictureInput = next
            next += 1
        }
        var audioMaps: [String] = []
        var audioTracks: [VideoOffer.Audio] = []
        for track in audios {
            if let index = baseAudios.firstIndex(of: track.key) {
                audioMaps.append("0:a:\(index)")
            } else if let file = sounds[track.key] {
                arguments += ["-i", file]
                audioMaps.append("\(next):a:0")
                next += 1
            } else {
                continue
            }
            audioTracks.append(track)
        }
        var subtitleInputs: [Int] = []
        for subtitle in subtitles {
            arguments += ["-i", subtitle.file]
            subtitleInputs.append(next)
            next += 1
        }

        arguments += ["-map", "\(pictureInput):v:0"]
        if audioMaps.isEmpty {
            arguments += ["-map", "0:a?"] // languages unknown: the sound as it is
        } else {
            audioMaps.forEach { arguments += ["-map", $0] }
        }
        subtitleInputs.forEach { arguments += ["-map", "\($0):0"] }

        arguments += ["-map_metadata", "0", "-c", "copy", "-c:s", "mov_text"]
        for (index, track) in audioTracks.enumerated() {
            arguments += ["-metadata:s:a:\(index)", "language=\(languageCode3(track.language))",
                          "-metadata:s:a:\(index)", "title=\(track.name)",
                          "-metadata:s:a:\(index)", "handler_name=\(track.name)",
                          "-disposition:a:\(index)", index == 0 ? "default" : "0"]
        }
        for (index, subtitle) in subtitles.enumerated() {
            arguments += ["-metadata:s:s:\(index)", "language=\(languageCode3(subtitle.language))",
                          "-metadata:s:s:\(index)", "title=\(subtitle.name)",
                          "-metadata:s:s:\(index)", "handler_name=\(subtitle.name)",
                          "-disposition:s:\(index)", index == shown ? "default" : "0"]
        }
        return arguments + ["-f", "mp4", output]
    }
}
