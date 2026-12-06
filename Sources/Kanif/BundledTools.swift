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
    static let ytDlpSafety = ["--ignore-config", "--no-plugin-dirs"]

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
}

/// Runs a tool and hands each line it prints (stdout and stderr) to the main actor.
final class LineProcess {
    let process = Process()
    private var buffers: [ObjectIdentifier: Data] = [:]
    private let lock = NSLock()

    init(_ executable: URL, _ arguments: [String],
         onLine: @escaping @MainActor (String, _ isError: Bool) -> Void,
         onExit: @escaping @MainActor (Int32) -> Void) {
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        watch(out.fileHandleForReading, isError: false, onLine: onLine)
        watch(err.fileHandleForReading, isError: true, onLine: onLine)
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            // Let the last lines arrive first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                MainActor.assumeIsolated { onExit(status) }
            }
        }
    }

    func start() throws { try process.run() }
    func interrupt() { if process.isRunning { process.interrupt() } }

    private func watch(_ handle: FileHandle, isError: Bool, onLine: @escaping @MainActor (String, Bool) -> Void) {
        let key = ObjectIdentifier(handle)
        handle.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let self else { return }
            self.lock.lock()
            var buffer = self.buffers[key, default: Data()]
            buffer.append(data)
            var lines: [String] = []
            while let newline = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
                let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...newline)
                if !line.isEmpty { lines.append(line) }
            }
            self.buffers[key] = buffer
            self.lock.unlock()
            if !lines.isEmpty {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { lines.forEach { onLine($0, isError) } }
                }
            }
        }
    }
}
