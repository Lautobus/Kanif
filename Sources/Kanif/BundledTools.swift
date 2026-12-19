import AppKit

/// A tool Kanif runs: an executable and the arguments that always come first (a Python tool: the
/// Python, its flags and the tool). Run through Shell.run, the one runner.
struct ToolCommand: Sendable {
    let path: String
    let leading: [String]

    func run(_ arguments: [String], environment: [String: String] = [:], stop: Shell.Stop = .interrupt,
             onLine: (@Sendable (_ line: String, _ isError: Bool) -> Void)? = nil) async -> Shell.Result {
        await Shell.run(path, leading + arguments, environment: environment, stop: stop, onLine: onLine)
    }
}

/// The command-line tools Kanif carries (see scripts/fetch-tools.sh): ffmpeg and ffprobe in
/// Contents/MacOS, and one Python in Contents/Resources/python for yt-dlp and gallery-dl. Nothing is
/// taken from the Mac itself (Homebrew, PATH…).
enum BundledTools {
    struct Missing: LocalizedError {
        let name: String
        var errorDescription: String? { "The “\(name)” tool is missing from the app: run ./build.sh again." }
    }

    /// Kanif.app (a development build: the folder of its executable).
    static var kanifBundleURL: URL { Bundle.main.bundleURL }

    static func url(_ name: String) -> URL? {
        kanifBundleURL.appendingPathComponent("Contents/MacOS/\(name)")
    }

    static func ffmpeg() throws -> URL { try require("ffmpeg") }
    static func ffprobe() throws -> URL { try require("ffprobe") }

    private static func require(_ name: String) throws -> URL {
        guard let url = url(name), FileManager.default.isExecutableFile(atPath: url.path) else { throw Missing(name: name) }
        return url
    }

    // MARK: Python

    /// The Python yt-dlp and gallery-dl share. `-I`: nothing from the environment or the user's
    /// folders (PYTHONPATH, PYTHONSTARTUP, the user's site-packages). `-B`: it never writes bytecode,
    /// so never into the signed app (its own comes compiled).
    private static func python(_ leading: [String]) throws -> ToolCommand {
        let python = kanifBundleURL.appendingPathComponent("Contents/Resources/python/bin/python3.14")
        guard FileManager.default.isExecutableFile(atPath: python.path) else { throw Missing(name: "python3.14") }
        return ToolCommand(path: python.path, leading: ["-I", "-B"] + leading)
    }

    // MARK: yt-dlp

    /// Kanif's own folder in Application Support: yt-dlp's copy, the Media tools' lists and work.
    /// yt-dlp (its official zip, run by Kanif's Python) runs from there, so it can update itself
    /// (video sites change often) without touching the signed app. Developer aid:
    /// `--support-folder <path>` puts it elsewhere, so a development build never touches the
    /// installed Kanif's.
    static var supportDirectory: URL {
        if let folder = DeveloperAids.value(after: "--support-folder") { return URL(fileURLWithPath: folder, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Kanif", isDirectory: true)
    }

    private static var ytDlpCopy: URL { supportDirectory.appendingPathComponent("yt-dlp.zip") }
    /// Where versions before the shared Python kept yt-dlp, as a program of its own (36 MB).
    private static var formerYtDlpCopy: URL { supportDirectory.appendingPathComponent("yt-dlp") }
    private static var ytDlpCopyVersion: URL { supportDirectory.appendingPathComponent("yt-dlp.version") }

    private static func readVersion(_ url: URL?) -> String {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Before any other yt-dlp argument: no configuration file and no plugins, wherever they are, so
    /// nothing but Kanif decides what yt-dlp runs.
    static let ytDlpSafety = YtDlp.safety

    /// Kanif's copy of yt-dlp, refreshed from the app when the app carries a newer one.
    private static func ytDlpZip() throws -> URL {
        let fileManager = FileManager.default
        let bundled = kanifBundleURL.appendingPathComponent("Contents/Resources/yt-dlp.zip")
        guard fileManager.fileExists(atPath: bundled.path) else { throw Missing(name: "yt-dlp") }
        let bundledVersion = readVersion(kanifBundleURL.appendingPathComponent("Contents/Resources/yt-dlp.version"))
        let copyVersion = readVersion(ytDlpCopyVersion)
        // Versions are dates (2026.11.20), so text order is time order.
        if !fileManager.fileExists(atPath: ytDlpCopy.path) || copyVersion < bundledVersion {
            try fileManager.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: ytDlpCopy.path) { try fileManager.removeItem(at: ytDlpCopy) }
            // The file itself, never a link to it (a development build links to vendor/): -U
            // rewrites the copy.
            try fileManager.copyItem(at: bundled.resolvingSymlinksInPath(), to: ytDlpCopy)
            try bundledVersion.write(to: ytDlpCopyVersion, atomically: true, encoding: .utf8)
        }
        try? fileManager.removeItem(at: formerYtDlpCopy)
        return ytDlpCopy
    }

    /// The yt-dlp to run: Kanif's copy, by Kanif's Python.
    static func ytDlp() throws -> ToolCommand { try python([ytDlpZip().path]) }

    /// Version of the yt-dlp Kanif runs (from its own record, else by asking it).
    static func ytDlpVersion() async -> String {
        guard let ytDlp = try? ytDlp() else { return "not found" }
        let recorded = readVersion(ytDlpCopyVersion)
        if !recorded.isEmpty { return recorded }
        return await ytDlp.run(ytDlpSafety + ["--version"]).output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `yt-dlp -U`: it replaces its zip in Application Support. Returns a sentence for the user.
    static func updateYtDlp() async -> String {
        do {
            let ytDlp = try ytDlp()
            let update = await ytDlp.run(ytDlpSafety + ["-U"])
            let version = await ytDlp.run(ytDlpSafety + ["--version"]).output
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !version.isEmpty { try? version.write(to: ytDlpCopyVersion, atomically: true, encoding: .utf8) }
            if update.status == -1, !update.error.isEmpty { return "The video downloader couldn't start: \(update.error)" }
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

    /// The environment gallery-dl also needs: when it hands a link to yt-dlp, that yt-dlp loads
    /// plugins from its folders (~/.config/yt-dlp/plugins…), whatever the arguments; only this
    /// variable stops it. Add it to the process's environment.
    static let galleryDlEnvironment = ["YTDLP_NO_PLUGINS": "1"]

    /// The gallery-dl Kanif carries, a package of Kanif's Python. The links it hands to yt-dlp
    /// (some posts' videos) go to Kanif's own copy of yt-dlp, the one that updates itself: added to
    /// Python's path last, after gallery-dl's own packages. Never pass it `-U` or `--update…`.
    static func galleryDl() throws -> ToolCommand {
        try python(["-c", "import sys; sys.path.append(sys.argv.pop(1)); from gallery_dl import main; sys.exit(main())",
                    ytDlpZip().path])
    }

    /// Version of the gallery-dl Kanif carries ("1.32.22").
    static func galleryDlVersion() async -> String {
        guard let galleryDl = try? galleryDl() else { return "not found" }
        let said = await galleryDl.run(galleryDlSafety + ["--version"]).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(said.prefix { $0 != ":" })
    }
}

