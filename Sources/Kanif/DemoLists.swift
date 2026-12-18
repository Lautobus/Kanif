import Foundation

/// Developer aid: `--tool <id> --demo-list` fills each tab of a Media tool with one job in each
/// state, without downloading or converting anything, to look at the rows (see WindowSnapshot).
@MainActor
enum DemoLists {
    static func fillIfAsked(_ tool: MediaTool) {
        guard DeveloperAids.arguments.contains("--demo-list") else { return }
        switch tool {
        case .convert: ConvertMedia.shared.queue.show(conversions)
        case .download: DownloadMedia.shared.queue.show(downloads)
        }
    }

    private static let names = ["Coastal studies", "Summer archive", "Field notes", "Night train",
                                "A very long name that says everything about the file and its version 12 final"]

    private static var conversions: [MediaJob] {
        func jobs(_ tab: MediaKind, _ type: String, _ result: MediaResult, _ made: String) -> [MediaJob] {
            names.enumerated().map { index, name -> MediaJob in
                let file = URL(fileURLWithPath: "/tmp/\(name).\(type)")
                let job = ConvertJob(source: file, tab: tab, result: result, folder: nil)
                job.state = [.running, .waiting, .failed("This file can't be read."),
                             .done(URL(fileURLWithPath: "/tmp/\(name) (converted).\(made)")), .cancelled][index]
                job.detail = index == 0 ? "Converting" : ""
                if index == 0 { job.progress = 0.64 }
                return job
            } + [ConvertJob(refusing: URL(fileURLWithPath: "/tmp/IMG_2041.heic"), tab: tab,
                            message: ConvertMedia.refusal(of: tab == .image ? .video : .image, in: tab) ?? "")]
        }
        return jobs(.video, "mov", .video(.h264, height: 720), "mp4")
            + jobs(.sound, "mov", .sound(.mp3), "mp3")
            + jobs(.image, "heic", .image(.jpeg, side: 2048), "jpg")
    }

    private static var downloads: [MediaJob] {
        let video = DownloadJob(link: "https://example.com/coastal", tab: .video, result: .download(.mp4, height: 1080))
        video.title = "Coastal studies"
        video.state = .running
        video.detail = "Downloading"
        video.progress = 0.64
        let looking = DownloadJob(link: "https://www.example.org/watch", tab: .video, result: .download(.mp4, height: 1080))
        looking.state = .preparing
        let refused = DownloadJob(link: "https://www.instagram.com/p/C9x", tab: .video, result: .download(.mp4, height: 1080))
        refused.failed("No video found at this address.")
        let account = DownloadJob(link: "https://vimeo.com/1", tab: .video, result: .download(.mp4, height: 1080))
        account.failed(DownloadPipeline.signInMessage)
        let sound = DownloadJob(link: "https://example.com/night", tab: .sound, result: .sound(.mp3))
        sound.title = "Night Train — Official Video"
        sound.state = .done(URL(fileURLWithPath: NSHomeDirectory() + "/Downloads/Night Train.mp3"))
        let images = GalleryJob(link: "https://www.instagram.com/p/C9x", result: .images(nil))
        images.title = "@studio.mira · Instagram"
        images.state = .running
        images.detail = "Downloading 4 of 12"
        images.progress = 0.33
        let none = GalleryJob(link: "https://www.youtube.com/watch?v=N1ght", result: .images(nil))
        none.refuse("No images here, only videos: paste it in Video.")
        return [video, looking, refused, account, sound, images, none]
    }
}
