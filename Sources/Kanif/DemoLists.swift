import Foundation

/// Developer aid: `--tool <id> --demo-list` fills the tool's list with one file in each state,
/// without downloading or converting anything, to look at the rows (see WindowSnapshot).
@MainActor
enum DemoLists {
    static func fillIfAsked(_ tool: String) {
        guard DeveloperAids.arguments.contains("--demo-list") else { return }
        switch tool {
        case "download-video": VideoDownloader.shared.show(downloads)
        case "convert-video":
            VideoConverter.shared.show(files("mov").enumerated().map { index, file in
                let job = ConversionJob(source: file, format: .h264, size: index == 1 ? .fullHD : .original, folder: nil)
                job.state = [.running, .waiting, .failed("This file can't be read as a video."), .done(converted(file, "mp4")), .cancelled][index]
                if index == 0 { job.progress = 0.64 }
                return job
            })
        case "convert-image":
            ImageConverter.shared.show(files("heic").enumerated().map { index, file in
                let job = ImageJob(source: file, format: .jpeg, size: .original, folder: nil)
                job.state = [.running, .waiting, .failed("Not an image macOS can read."), .done(converted(file, "jpg")), .cancelled][index]
                return job
            })
        default: break
        }
    }

    private static func files(_ type: String) -> [URL] {
        ["Coastal studies", "Summer archive", "Field notes", "Night train", "A very long name that says everything about the file and its version 12 final"]
            .map { URL(fileURLWithPath: "/tmp/\($0).\(type)") }
    }

    private static func converted(_ file: URL, _ type: String) -> URL {
        URL(fileURLWithPath: "/tmp/\(file.deletingPathExtension().lastPathComponent) (converted).\(type)")
    }

    private static var downloads: [DownloadJob] {
        let formats: [[String: Any]] = [1080, 720, 480].map { ["height": $0, "vcodec": "avc1", "acodec": "none", "ext": "mp4", "filesize": $0 * 400_000] }
            + ["fr", "en"].map { ["vcodec": "none", "acodec": "mp4a", "ext": "m4a", "language": $0, "language_preference": $0 == "fr" ? 10 : -1, "format_note": $0] }
        func job(_ title: String, _ state: DownloadJob.State, subtitles: [String] = ["fr", "en"], height: Int = 1080) -> DownloadJob {
            let job = DownloadJob(link: "https://example.com/\(title.hashValue)")
            let info: [String: Any] = ["id": title, "title": title, "webpage_url_domain": "example.com", "formats": formats,
                                       "subtitles": Dictionary(uniqueKeysWithValues: subtitles.map { ($0, [["ext": "vtt", "url": "https://example.com/\($0)"]]) })]
            job.described(info, preferences: DownloadPreferences.current())
            job.title = title
            job.choice?.height = height
            job.choice?.subtitle = subtitles.first
            job.state = state
            return job
        }
        let running = job("Coastal studies", .running, height: 720)
        running.progress = 0.64
        let looking = DownloadJob(link: "https://www.example.org/watch")
        let account = DownloadJob(link: "https://vimeo.com/1")
        account.failed(DownloadPipeline.signInMessage)
        let failed = DownloadJob(link: "https://example.net/page")
        failed.failed("No video found at this address.")
        return [job("Le code du tueur (1/3)", .done(URL(fileURLWithPath: NSHomeDirectory() + "/Downloads/a.mp4"))), running,
                job("Night train", .waiting, subtitles: []), looking, account, failed]
    }
}
