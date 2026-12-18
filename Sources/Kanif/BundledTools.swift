import AppKit

/// The command-line tools Kanif carries in Contents/MacOS (see scripts/fetch-tools.sh):
/// nothing is taken from the Mac itself (Homebrew, PATH…).
enum BundledTools {
    struct Missing: LocalizedError {
        let name: String
        var errorDescription: String? { "The “\(name)” tool is missing from the app: run ./build.sh again." }
    }

    /// Kanif.app, also when running from a tool app inside it (Kanif.app/Contents/Helpers/<Tool>.app).
    static var kanifBundleURL: URL {
        let main = Bundle.main.bundleURL
        let parent = main.deletingLastPathComponent()
        if parent.lastPathComponent == "Helpers" {
            return parent.deletingLastPathComponent().deletingLastPathComponent()
        }
        return main
    }

    static func url(_ name: String) -> URL? {
        kanifBundleURL.appendingPathComponent("Contents/MacOS/\(name)")
    }

    static func ffmpeg() throws -> URL { try require("ffmpeg") }
    static func ffprobe() throws -> URL { try require("ffprobe") }

    private static func require(_ name: String) throws -> URL {
        guard let url = url(name), FileManager.default.isExecutableFile(atPath: url.path) else { throw Missing(name: name) }
        return url
    }

    // MARK: yt-dlp

    /// yt-dlp runs from Kanif's own folder in Application Support, so it can update itself
    /// (video sites change often) without touching the signed app.
    static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kanif", isDirectory: true)
    }

    private static var ytDlpCopy: URL { supportDirectory.appendingPathComponent("yt-dlp") }
    private static var ytDlpCopyVersion: URL { supportDirectory.appendingPathComponent("yt-dlp.version") }

    private static func readVersion(_ url: URL?) -> String {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Before any other yt-dlp argument: no configuration file and no plugins, wherever they are, so
    /// nothing but Kanif decides what yt-dlp runs.
    static let ytDlpSafety = YtDlp.safety

    /// The yt-dlp to run: Kanif's copy, refreshed from the app when the app carries a newer one.
    static func ytDlp() throws -> URL {
        let fileManager = FileManager.default
        let bundled = try require("yt-dlp")
        let bundledVersion = readVersion(kanifBundleURL.appendingPathComponent("Contents/Resources/yt-dlp.version"))
        let copyVersion = readVersion(ytDlpCopyVersion)
        // Versions are dates (2026.11.20), so text order is time order.
        if !fileManager.isExecutableFile(atPath: ytDlpCopy.path) || copyVersion < bundledVersion {
            try fileManager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: ytDlpCopy.path) { try fileManager.removeItem(at: ytDlpCopy) }
            try fileManager.copyItem(at: bundled, to: ytDlpCopy)
            try bundledVersion.write(to: ytDlpCopyVersion, atomically: true, encoding: .utf8)
        }
        return ytDlpCopy
    }

    /// Version of the yt-dlp Kanif runs (from its own record, else by asking it).
    static func ytDlpVersion() async -> String {
        guard let executable = try? ytDlp() else { return "not found" }
        let recorded = readVersion(ytDlpCopyVersion)
        if !recorded.isEmpty { return recorded }
        return await Shell.run(executable.path, ytDlpSafety + ["--version"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `yt-dlp -U`. Returns a sentence for the user.
    static func updateYtDlp() async -> String {
        do {
            let executable = try ytDlp()
            let update = await Shell.run(executable.path, ytDlpSafety + ["-U"])
            let version = await Shell.run(executable.path, ytDlpSafety + ["--version"]).output
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !version.isEmpty { try? version.write(to: ytDlpCopyVersion, atomically: true, encoding: .utf8) }
            return update.status == 0
                ? "The video downloader is up to date (version \(version))."
                : "The downloader update didn't go through. Check the connection, then try again."
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: gallery-dl

    /// Before any other gallery-dl argument. `--config-ignore`: none of its configuration files
    /// (/etc/gallery-dl.conf, ~/.config/gallery-dl/config.json, ~/.gallery-dl.conf, gallery-dl.conf
    /// beside the executable), which can run Python code ("globals", extractor modules, `exec`).
    /// `--cache-file :memory:`: its cache in memory, never ~/.cache/gallery-dl/cache.sqlite3, whose
    /// values it unpickles (a planted file could run code).
    static let galleryDlSafety = ["--config-ignore", "--cache-file", ":memory:"]

    /// The environment gallery-dl also needs: when it hands a link to the yt-dlp built into it,
    /// that yt-dlp loads plugins from its folders (~/.config/yt-dlp/plugins…), whatever the
    /// arguments; only this variable stops it. Add it to the process's environment.
    static let galleryDlEnvironment = ["YTDLP_NO_PLUGINS": "1"]

    /// The gallery-dl Kanif carries, run from the app itself. Never pass it `-U` or `--update…`:
    /// it would replace itself inside the signed app.
    static func galleryDl() throws -> URL { try require("gallery-dl") }

    /// Version of the gallery-dl Kanif carries ("1.32.22"; it says "1.32.22:2026.12.05", the
    /// date being the day its build was made).
    static func galleryDlVersion() async -> String {
        guard let executable = try? galleryDl() else { return "not found" }
        let said = await Shell.run(executable.path, galleryDlSafety + ["--version"]).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(said.prefix { $0 != ":" })
    }
}

