import AppKit
import UniformTypeIdentifiers

/// Files and links dropped on the menu bar icon go to the tool that takes them, without opening
/// anything: videos to Convert Video, images to Convert Image, links to Download Video. Each tool
/// then works like after a drop on its Dock icon (progress on the icon, quits when done). A Kanif
/// setting, off by default. A tool switched off in Settings › Tools takes nothing.
@MainActor
final class MenuBarDrop: NSObject, NSWindowDelegate, NSDraggingDestination {
    private let model: ToolboxModel
    private weak var button: NSStatusBarButton?

    init(button: NSStatusBarButton, model: ToolboxModel) {
        self.model = model
        self.button = button
        super.init()
        // The status item's window hands drag messages to its delegate.
        button.window?.registerForDraggedTypes([.fileURL, .URL, .string])
        button.window?.delegate = self
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard model.menuBarDrop, !routes(sender.draggingPasteboard).isEmpty else { return [] }
        button?.highlight(true)
        return .copy
    }

    func draggingExited(_ sender: NSDraggingInfo?) {
        button?.highlight(false)
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        button?.highlight(false)
        guard model.menuBarDrop else { return false }
        let routes = routes(sender.draggingPasteboard)
        for route in routes {
            ToolApps.open(route.files, with: route.tool, from: model)
        }
        return !routes.isEmpty
    }

    func concludeDragOperation(_ sender: NSDraggingInfo?) {
        button?.highlight(false)
    }

    /// Which tool gets what: only the tools switched on, Convert Media for videos and images.
    private func routes(_ pasteboard: NSPasteboard) -> [(tool: String, files: [URL])] {
        let media = model.isEnabled(id: "convert-media"), download = model.isEnabled(id: "download-video")
        return Self.routes(pasteboard).filter { $0.tool == "download-video" ? download : media }
    }

    private static func routes(_ pasteboard: NSPasteboard) -> [(tool: String, files: [URL])] {
        var videos: [URL] = [], images: [URL] = [], linkFiles: [URL] = [], links: [String] = []
        let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        for url in urls {
            if url.isFileURL {
                let type = UTType(filenameExtension: url.pathExtension)
                if type?.conforms(to: .movie) == true {
                    videos.append(url)
                } else if type?.conforms(to: .image) == true {
                    images.append(url)
                } else if url.pathExtension.lowercased() == "webloc" || type?.conforms(to: .plainText) == true {
                    linkFiles.append(url)
                }
            } else if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                links.append(url.absoluteString)
            }
        }
        if urls.isEmpty, let text = pasteboard.string(forType: .string) {
            links = VideoDownloader.links(in: text)
        }
        if !links.isEmpty, let file = linkList(links) { linkFiles.append(file) }

        var routes: [(tool: String, files: [URL])] = []
        for (tool, files) in [("convert-video", videos), ("convert-image", images), ("download-video", linkFiles)]
        where !files.isEmpty {
            routes.append((tool, files))
        }
        return routes
    }

    /// Links travel to Download Video as a small text file, like a dropped one.
    private static func linkList(_ links: [String]) -> URL? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Kanif links \(UUID().uuidString).txt")
        do {
            try links.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
            return file
        } catch {
            return nil
        }
    }
}
