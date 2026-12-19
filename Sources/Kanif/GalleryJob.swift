import AppKit
import Foundation

/// A link of Download's Image tab: the images of a post, a board or a thread (Instagram, Pinterest,
/// X, Reddit, Flickr, Behance…), with the bundled gallery-dl, into a folder of their own. Only the
/// images: the videos of a post are left out, and its row says how many. As JPEG if asked, by the
/// same engine as Convert's (MediaEncoding).
@MainActor
final class GalleryJob: MediaJob, SignInHelped {
    private let address: String
    /// What the link holds, once looked at: its images (their addresses) and the videos left out.
    private var images: [URL] = []
    private var videosLeft = 0
    /// The images Kanif put in its folder (their names): the only ones a change of format converts
    /// or discards. nil before the download, and on a finished row kept before Kanif listed them:
    /// that one's format no longer changes.
    private var made: [String]?
    @Published var signInHelps = false
    var browserTried = false

    init(link: String, result: MediaResult) {
        address = link
        super.init(tab: .image, title: URL(string: link)?.host ?? link, result: result)
        detail = "Looking for images…"
    }

    override var link: String? { address }
    override var needsPreparing: Bool { images.isEmpty }
    override var canChange: Bool { super.canChange && (file == nil || made != nil) }

    override var doneText: String {
        let found = counted(images.count, "image")
        return videosLeft > 0 ? found + " · " + counted(videosLeft, "video") + " left out" : found
    }

    override func failed(_ message: String) {
        state = .failed(message)
        signInHelps = SignIns.helps(message)
    }

    // MARK: Looking at the link

    override func prepare() async {
        detail = "Looking for images…"
        signInHelps = false
        do {
            let found = try await GalleryDl.describe(address)
            guard state == .preparing else { return }
            images = found.images
            videosLeft = found.videos
            if !found.title.isEmpty { title = found.title }
            if let first = found.images.first { picture = .web(first) }
            guard !images.isEmpty else {
                if found.videos > 0 { refuse("No images here, only videos: paste it in Video.") } else { failed("No images found at this address.") }
                return
            }
            detail = counted(images.count, "image")
        } catch is CancellationError {
            return
        } catch {
            guard state == .preparing else { return }
            failed(error.localizedDescription)
        }
    }

    // MARK: Downloading

    /// Into "Title" in the download folder (numbered if taken), then as JPEG if asked.
    override func work() async throws -> URL {
        signInHelps = false
        let preferences = DownloadPreferences.current()
        try FileManager.default.createDirectory(at: preferences.folder, withIntermediateDirectories: true)
        let folder = Self.freeFolder(DownloadJob.fileName(title), in: preferences.folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = try await download(into: folder)
        guard !files.isEmpty else {
            try? FileManager.default.removeItem(at: folder)
            throw MediaFailure("No images could be downloaded.")
        }
        made = files.map(\.lastPathComponent)
        if case .images(let format?) = result { try await convert(in: folder, to: format) }
        if let first = Self.pictures(in: folder).first { picture = .file(first) }
        return folder
    }

    /// After a change on its row, in the same folder: to JPEG, the images Kanif put there are
    /// converted; back to the original format, they are downloaded again and Kanif's JPEGs go. An
    /// image added by hand stays as it is, whatever the change.
    override func remake() async throws -> URL {
        guard let folder = file else { return try await work() }
        if case .images(let format?) = result {
            try await convert(in: folder, to: format)
        } else {
            let files = try await download(into: folder)
            made = Self.backToOriginals(files.map(\.lastPathComponent), replacing: made ?? [], in: folder)
        }
        return folder
    }

    /// gallery-dl into `folder`, how far it is on the row.
    private func download(into folder: URL) async throws -> [URL] {
        detail = "Downloading"
        let total = images.count
        return try await GalleryDl.download(address, into: folder) { [weak self] done in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.progress = total > 0 ? min(Double(done) / Double(total), 1) : nil
                    self?.detail = "Downloading \(done) of \(total)"
                }
            }
        }
    }

    /// Kanif's images converted to `format`, its list following each one.
    private func convert(in folder: URL, to format: ImageFormat) async throws {
        var names = made ?? []
        defer { made = names }
        try await Self.convert(&names, in: folder, to: format) { [weak self] index, count in
            self?.detail = "Converting \(index + 1) of \(count)"
            self?.progress = Double(index) / Double(max(count, 1))
        }
    }

    /// Each image of `made` (Kanif's, in `folder`) not yet in `format`, converted in its place: the
    /// original goes once its copy is made. Only those: an image added by hand is never touched.
    /// `made` follows each one, so it stays right when a later one fails or the work is cancelled;
    /// an image thrown away meanwhile leaves it.
    static func convert(_ made: inout [String], in folder: URL, to format: ImageFormat,
                        step: (_ index: Int, _ count: Int) -> Void = { _, _ in }) async throws {
        let others = made.filter { name in
            let ext = (name as NSString).pathExtension.lowercased()
            return ext != format.fileExtension && !(format == .jpeg && ext == "jpeg")
        }
        for (index, name) in others.enumerated() {
            try Task.checkCancellation()
            step(index, others.count)
            let file = folder.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: file.path) else {
                made.removeAll { $0 == name }
                continue
            }
            let output = try Files.reserve(file.deletingPathExtension().lastPathComponent, format.fileExtension, in: folder)
            try await MediaEncoding.make(.images(format), from: file, to: output) { _ in }
            try? FileManager.default.removeItem(at: file)
            if let place = made.firstIndex(of: name) { made[place] = output.lastPathComponent }
        }
    }

    /// Back to the originals, downloaded again into `folder`: each of Kanif's JPEGs whose original
    /// came back (same name, another extension) is discarded, to the Trash; one whose original
    /// didn't come this time stays, and so does what was added by hand. The new list.
    static func backToOriginals(_ downloaded: [String], replacing made: [String], in folder: URL,
                                discard: (URL) -> Void = { try? FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) -> [String] {
        let stem = { (name: String) in (name as NSString).deletingPathExtension }
        let back = Set(downloaded.map(stem))
        var kept: [String] = []
        for name in made where !downloaded.contains(name) {
            if back.contains(stem(name)) { discard(folder.appendingPathComponent(name)) } else { kept.append(name) }
        }
        return downloaded + kept
    }

    private static func pictures(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { MediaKind.of($0) == .image }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// A folder name free in `parent`, numbered if taken.
    private static func freeFolder(_ name: String, in parent: URL) -> URL {
        var candidate = parent.appendingPathComponent(name, isDirectory: true)
        var number = 2
        while (try? FileManager.default.attributesOfItem(atPath: candidate.path)) != nil {
            candidate = parent.appendingPathComponent("\(name) \(number)", isDirectory: true)
            number += 1
        }
        return candidate
    }

    // MARK: Kept between launches

    private struct Entry: Codable {
        var kind = "gallery"
        var id: UUID
        var title: String
        var link: String
        var result: MediaResult
        var folder: SavedFile
        var images: Int
        var videosLeft: Int
        var made: [String]?
    }

    override var entry: Data? {
        guard let file else { return nil }
        return try? JSONEncoder().encode(Entry(id: id, title: title, link: address, result: result, folder: SavedFile(file),
                                               images: images.count, videosLeft: videosLeft, made: made))
    }

    /// A kept download of images; nil once its folder has gone.
    convenience init?(entry data: Data) {
        guard let entry = try? JSONDecoder().decode(Entry.self, from: data), entry.kind == "gallery",
              let folder = entry.folder.current else { return nil }
        self.init(link: entry.link, result: entry.result, id: entry.id)
        title = entry.title
        // What it holds, counted again: some may have been thrown away since.
        images = Self.pictures(in: folder)
        videosLeft = entry.videosLeft
        made = entry.made
        if let first = images.first { picture = .file(first) }
        state = .done(folder)
        detail = ""
    }

    private init(link: String, result: MediaResult, id: UUID) {
        address = link
        super.init(id: id, tab: .image, title: link, result: result)
    }
}

/// What a site that wants an account says on the row (SignIns.helps offers to sign in).
private let signInMessage = "This post requires being signed in to the site."

/// gallery-dl, as Download's Image tab runs it: never reading a configuration file of the Mac
/// (BundledTools.galleryDlSafety), the link always after `--`, the cookies of the link's site from
/// Download's own sign-ins, in a file written for one call and removed after it.
enum GalleryDl {
    struct Found {
        var title = ""
        var images: [URL] = []
        var videos = 0
    }

    private static let videoExtensions: Set<String> = ["mp4", "webm", "mov", "m4v", "mkv", "avi", "m3u8"]
    /// Only images reach the disk (gallery-dl's own filter, on each file's extension).
    private static let imagesOnly = "extension not in (" + videoExtensions.sorted().map { "'\($0)'" }.joined(separator: ", ") + ")"

    /// gallery-dl with the sign-in of the link's site, if Download Media has one: its cookies and
    /// the browser they came from (some sites tie a session to it). `signedIn` says whether it had one.
    private static func run<T>(_ link: String, _ arguments: [String],
                               _ work: (_ galleryDl: ToolCommand, _ arguments: [String], _ signedIn: Bool) async throws -> T) async throws -> T {
        let galleryDl = try BundledTools.galleryDl()
        let cookies = await SignIns.cookiesFile(for: link)
        defer { if let cookies { try? FileManager.default.removeItem(at: cookies) } }
        let signIn = cookies.map { ["--cookies", $0.path, "--user-agent", SignIns.userAgent] } ?? []
        return try await work(galleryDl, BundledTools.galleryDlSafety + signIn + arguments + ["--", link], cookies != nil)
    }

    /// What a link holds: gallery-dl's description of every file, without downloading any. A link
    /// that leads to other pages (a profile to its posts) is followed one step.
    static func describe(_ link: String, following: Bool = true) async throws -> Found {
        try await run(link, ["--dump-json"]) { galleryDl, arguments, signedIn in
            let result = await galleryDl.run(arguments, environment: BundledTools.galleryDlEnvironment)
            try Task.checkCancellation()
            guard result.status == 0 || !result.output.isEmpty,
                  let messages = (try? JSONSerialization.jsonObject(with: Data(result.output.utf8))) as? [Any] else {
                throw MediaFailure(explain(result.error, signedIn: signedIn))
            }
            var found = Found()
            // gallery-dl ends as a success and says what went wrong in the description itself.
            var error: String?
            var further: [String] = []
            for case let message as [Any] in messages {
                guard let type = message.first as? Int else { continue }
                // [-1, {error, message}]: what stopped it (a site that wants an account says 401 here).
                if type == -1, let failure = message.last as? [String: Any] {
                    error = [failure["error"] as? String, failure["message"] as? String].compactMap { $0 }.joined(separator: ": ")
                }
                // [6, url, …]: another page to look at (a profile's posts).
                if type == 6, message.count >= 2, let next = message[1] as? String, DownloadMedia.isWebLink(next) {
                    further.append(next)
                }
                // [2, directory]: what the files have in common; [3, url, file]: one file.
                if type == 2, let directory = message.last as? [String: Any], found.title.isEmpty {
                    found.title = title(of: directory, link: link)
                }
                if type == 3, message.count >= 3, let address = message[1] as? String, let file = message[2] as? [String: Any] {
                    let ext = (file["extension"] as? String ?? URL(string: address)?.pathExtension ?? "").lowercased()
                    if videoExtensions.contains(ext) {
                        found.videos += 1
                    } else if let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                        found.images.append(url)
                    }
                    if found.title.isEmpty { found.title = title(of: file, link: link) }
                }
            }
            if found.images.isEmpty && found.videos == 0 {
                if following, !further.isEmpty {
                    for next in further.prefix(20) {
                        let more = try await describe(next, following: false)
                        found.images += more.images
                        found.videos += more.videos
                        if found.title.isEmpty { found.title = more.title }
                    }
                } else if let error {
                    throw MediaFailure(explain(error, signedIn: signedIn))
                }
            }
            return found
        }
    }

    /// Downloads the images into `folder`; `done` gets how many are there so far. Returns them.
    static func download(_ link: String, into folder: URL, done: @escaping @Sendable (Int) -> Void) async throws -> [URL] {
        try await run(link, ["--directory", folder.path, "--filter", imagesOnly, "--no-part"]) { galleryDl, arguments, signedIn in
            final class Seen: @unchecked Sendable { let lock = NSLock(); var files: [URL] = []; var error: String? }
            let seen = Seen()
            let status = await galleryDl.run(arguments, environment: BundledTools.galleryDlEnvironment) { line, isError in
                if isError {
                    if line.contains("[error]") || line.localizedCaseInsensitiveContains("error") { seen.lock.withLock { seen.error = line } }
                    return
                }
                // Each file written, by its path; one already there starts with "# ".
                let path = line.hasPrefix("# ") ? String(line.dropFirst(2)) : line
                guard path.hasPrefix(folder.path) else { return }
                let count = seen.lock.withLock { () -> Int in
                    seen.files.append(URL(fileURLWithPath: path))
                    return seen.files.count
                }
                done(count)
            }.status
            try Task.checkCancellation()
            let (files, error) = seen.lock.withLock { (seen.files, seen.error) }
            if status != 0 && files.isEmpty { throw MediaFailure(explain(error, signedIn: signedIn)) }
            return files.filter { FileManager.default.fileExists(atPath: $0.path) }
        }
    }

    /// A name for the images of a link: the post's or board's title, else whose they are.
    private static func title(of metadata: [String: Any], link: String) -> String {
        for key in ["title", "board", "album", "gallery", "post"] {
            if let value = metadata[key] as? String, !value.isEmpty { return String(value.prefix(80)) }
            let inner = metadata[key] as? [String: Any]
            if let value = (inner?["title"] ?? inner?["name"]) as? String, !value.isEmpty { return String(value.prefix(80)) }
        }
        let owner = ["username", "author", "user", "owner"].lazy.compactMap { key -> String? in
            if let name = metadata[key] as? String { return name }
            return ((metadata[key] as? [String: Any])?["name"] ?? (metadata[key] as? [String: Any])?["username"]) as? String
        }.first
        let site = metadata["category"] as? String ?? URL(string: link)?.host ?? ""
        if let owner, !owner.isEmpty { return "\(owner.hasPrefix("@") ? owner : "@" + owner) · \(site.capitalized)" }
        // "Imgur · jZCvTX2": the site and the post's own code, from the link.
        let code = URL(string: link)?.pathComponents.last { $0 != "/" && !$0.isEmpty } ?? ""
        let name = site.replacingOccurrences(of: "www.", with: "").split(separator: ".").first.map(String.init)?.capitalized ?? site
        return code.isEmpty ? name : "\(name) · \(code)"
    }

    /// gallery-dl's error, as a sentence for the row. A site that refuses (401, 403, a login page),
    /// or that hides what it holds from someone not signed in (« could not be found »), asks for a
    /// sign-in: the row then offers one.
    static func explain(_ error: String?, signedIn: Bool) -> String {
        guard let error, !error.isEmpty else { return "No images found at this address." }
        if error.localizedCaseInsensitiveContains("unsupported url") || error.localizedCaseInsensitiveContains("no suitable extractor") {
            return "No images found at this address."
        }
        let refused = ["401", "403", "unauthorized", "forbidden", "login", "log in", "sign in", "authorization", "authenticat", "cookies"]
        let hidden = ["could not be found", "notfound", "404"]
        if refused.contains(where: error.localizedCaseInsensitiveContains)
            || (!signedIn && hidden.contains(where: error.localizedCaseInsensitiveContains)) {
            return signedIn ? "The site refused: this post requires being signed in again." : signInMessage
        }
        let message = error.split(separator: "\n").last.map(String.init) ?? error
        return message.replacingOccurrences(of: #"^\[[^\]]+\]\[[^\]]+\]\s*"#, with: "", options: .regularExpression)
    }
}
