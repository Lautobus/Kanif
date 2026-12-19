import AppKit
import CryptoKit
import Security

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

    /// Kanif's copies of yt-dlp, each named by its SHA-256 ("<sha256>.zip"). A download keeps the
    /// file it started with to the end: an update, or a newer yt-dlp in the app, comes as another
    /// file beside it, never by rewriting one in use (Python reads a zip again as it imports).
    private static var ytDlpFolder: URL { supportDirectory.appendingPathComponent("yt-dlp", isDirectory: true) }
    private static let ytDlpLock = NSLock()

    private static func readVersion(_ url: URL?) -> String {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Before any other yt-dlp argument: no configuration file and no plugins, wherever they are, so
    /// nothing but Kanif decides what yt-dlp runs.
    static let ytDlpSafety = YtDlp.safety

    /// The copy of yt-dlp to run, checked first: it runs as Kanif, with Kanif's permissions (Screen
    /// Recording), from a folder any program can write to. It must be the one Kanif accepted last
    /// (YtDlpSeal: its SHA-256 and version), else the app's own is put back. The app's is taken too
    /// when it is newer (versions are dates, 2026.11.20: text order is time order).
    private static func ytDlpZip() throws -> URL {
        try ytDlpLock.withLock {
            let bundled = kanifBundleURL.appendingPathComponent("Contents/Resources/yt-dlp.zip").resolvingSymlinksInPath()
            guard FileManager.default.fileExists(atPath: bundled.path) else { throw Missing(name: "yt-dlp") }
            let bundledVersion = readVersion(kanifBundleURL.appendingPathComponent("Contents/Resources/yt-dlp.version"))
            removeFormerCopies()
            if let accepted = YtDlpSeal.read(), accepted.version >= bundledVersion {
                let copy = ytDlpFolder.appendingPathComponent(accepted.sha256 + ".zip")
                if (try? sha256(copy)) == accepted.sha256 { return copy }
            }
            let hash = try sha256(bundled)
            let copy = try place(bundled, sha256: hash, moving: false)
            YtDlpSeal.write(.init(sha256: hash, version: bundledVersion))
            return copy
        }
    }

    /// Puts `file` among the copies under its SHA-256, through a temporary name: a name Kanif runs
    /// never points to a half-written file. `moving`: the file is Kanif's own (an update), else a copy.
    private static func place(_ file: URL, sha256: String, moving: Bool) throws -> URL {
        let fileManager = FileManager.default
        let destination = ytDlpFolder.appendingPathComponent(sha256 + ".zip")
        try fileManager.createDirectory(at: ytDlpFolder, withIntermediateDirectories: true)
        let temporary = ytDlpFolder.appendingPathComponent(".\(UUID().uuidString).zip")
        if moving { try fileManager.moveItem(at: file, to: temporary) } else { try fileManager.copyItem(at: file, to: temporary) }
        guard rename(temporary.path, destination.path) == 0 else {
            try? fileManager.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
        return destination
    }

    /// Versions of Kanif before the copies by SHA-256 kept yt-dlp as "yt-dlp" (a program of its
    /// own, 36 MB) and its version as "yt-dlp.version": both go.
    private static func removeFormerCopies() {
        let former = supportDirectory.appendingPathComponent("yt-dlp")
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: former.path, isDirectory: &isFolder), !isFolder.boolValue {
            try? FileManager.default.removeItem(at: former)
        }
        try? FileManager.default.removeItem(at: supportDirectory.appendingPathComponent("yt-dlp.version"))
    }

    /// At launch, before any download: the copies Kanif no longer runs go.
    static func removeOldYtDlpCopies() {
        ytDlpLock.withLock {
            let kept = YtDlpSeal.read().map { $0.sha256 + ".zip" }
            let names = (try? FileManager.default.contentsOfDirectory(atPath: ytDlpFolder.path)) ?? []
            for name in names where name != kept && name.hasSuffix(".zip") {
                try? FileManager.default.removeItem(at: ytDlpFolder.appendingPathComponent(name))
            }
        }
    }

    static func sha256(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }

    /// The yt-dlp to run: Kanif's checked copy, by Kanif's Python.
    static func ytDlp() throws -> ToolCommand { try python([ytDlpZip().path]) }

    /// Version of the yt-dlp Kanif runs.
    static func ytDlpVersion() async -> String {
        guard (try? ytDlpZip()) != nil, let accepted = YtDlpSeal.read() else { return "not found" }
        return accepted.version
    }

    /// `yt-dlp -U`, on a copy of its own: downloads at work keep reading theirs. Once updated (yt-dlp
    /// checks what it downloads against the release's SHA-256 list), it becomes the copy Kanif runs.
    /// Returns a sentence for the user.
    static func updateYtDlp() async -> String {
        do {
            let current = try ytDlpZip()
            let python = try python([])
            let trial = ytDlpFolder.appendingPathComponent(".update-\(UUID().uuidString).zip")
            try FileManager.default.copyItem(at: current, to: trial)
            defer { try? FileManager.default.removeItem(at: trial) }
            let update = await python.run([trial.path] + ytDlpSafety + ["-U"])
            if update.status == -1, !update.error.isEmpty { return "The video downloader couldn't start: \(update.error)" }
            let version = await python.run([trial.path] + ytDlpSafety + ["--version"]).output
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard update.status == 0, !version.isEmpty else {
                return "The downloader update didn't go through. Check the connection, then try again."
            }
            try ytDlpLock.withLock {
                let hash = try sha256(trial)
                _ = try place(trial, sha256: hash, moving: true)
                YtDlpSeal.write(.init(sha256: hash, version: version))
            }
            return "The video downloader is up to date (version \(version))."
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

/// The yt-dlp Kanif accepted last: its SHA-256 and version. Kept in Kanif's keychain, which no
/// other program can change without macOS asking the user. A development build keeps it in a file
/// of its support folder instead: the keychain would take each build for another app, and ask.
enum YtDlpSeal {
    struct Accepted: Equatable { let sha256: String; let version: String }

    private static let service = "com.lautobus.kanif.yt-dlp"
    private static let account = "accepted"
    private static var file: URL { BundledTools.supportDirectory.appendingPathComponent("yt-dlp.accepted") }

    static func read() -> Accepted? {
        let text: String?
        if DeveloperAids.enabled {
            text = try? String(contentsOf: file, encoding: .utf8)
        } else {
            var result: CFTypeRef?
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                        kSecAttrAccount as String: account, kSecReturnData as String: true]
            text = SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
                ? (result as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil
        }
        let parts = (text ?? "").split(separator: " ").map(String.init)
        guard parts.count == 2, parts[0].count == 64 else { return nil }
        return Accepted(sha256: parts[0], version: parts[1])
    }

    static func write(_ accepted: Accepted) {
        let data = Data("\(accepted.sha256) \(accepted.version)".utf8)
        if DeveloperAids.enabled {
            try? FileManager.default.createDirectory(at: BundledTools.supportDirectory, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return
        }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        if SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = "Kanif: yt-dlp"
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}
