import AppKit
import UniformTypeIdentifiers

/// The one way Kanif opens an image to read or to sample, whatever brings it: Open Image… (from a
/// window, or from the frozen screen while selecting to read), a file or a picture dropped, or
/// pasted. The image comes upright and no larger than the readers need.
enum ImageFile {
    /// What was brought: an image, or something that isn't one Kanif can read.
    enum Picked {
        case image(CGImage)
        case unreadable
    }

    /// Larger images are reduced to this side: enough for Vision and for sampling colors.
    static let largestSide = 4096

    /// Open Image…: the Finder's open dialog, on images only, as a sheet of `window` or, without
    /// one, in front of everything. nil: cancelled.
    @MainActor static func choose(for window: NSWindow?, prompt: String = "Open") async -> Picked? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = prompt
        let answer: NSApplication.ModalResponse
        if let window {
            answer = await panel.beginSheetModal(for: window)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            answer = panel.runModal()
        }
        guard answer == .OK, let url = panel.url else { return nil }
        return load(url).map(Picked.image) ?? .unreadable
    }

    /// A drawing (an SVG) is drawn at least this large: sharp enough to read a code.
    static let smallestDrawing = 1024

    /// An image file, upright and at most `largestSide`; nil when it isn't an image. What ImageIO
    /// doesn't decode, macOS's own drawing may (an SVG, Kanif's own QR codes included).
    static func load(_ url: URL) -> CGImage? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceCreateThumbnailWithTransform: true,
               kCGImageSourceThumbnailMaxPixelSize: largestSide,
           ] as CFDictionary) {
            return image
        }
        return drawn(NSImage(contentsOf: url))
    }

    /// A drawing as pixels, on white: its longest side between `smallestDrawing` and `largestSide`.
    private static func drawn(_ image: NSImage?) -> CGImage? {
        guard let image, image.size.width > 0, image.size.height > 0 else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = min(max(CGFloat(smallestDrawing) / longest, 1), CGFloat(largestSide) / longest)
        let width = max(Int(image.size.width * scale), 1), height = max(Int(image.size.height * scale), 1)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// What ⌘V brings: a file copied in the Finder, else a picture; nil when there is neither.
    @MainActor static func fromPasteboard(_ board: NSPasteboard) -> Picked? {
        if let file = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first {
            return load(file).map(Picked.image) ?? .unreadable
        }
        if let image = NSImage(pasteboard: board) {
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(Picked.image) ?? .unreadable
        }
        return nil
    }

    /// What is dropped: a file, else a picture. Whether it is taken; `take` comes later, on the main actor.
    static func receive(_ providers: [NSItemProvider], _ take: @escaping @MainActor (Picked) -> Void) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                let picked = ((object as? NSURL) as URL?).flatMap(load).map(Picked.image) ?? .unreadable
                Task { @MainActor in take(picked) }
            }
            return true
        }
        guard provider.canLoadObject(ofClass: NSImage.self) else { return false }
        _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
            let picked = (object as? NSImage)?.cgImage(forProposedRect: nil, context: nil, hints: nil).map(Picked.image) ?? .unreadable
            Task { @MainActor in take(picked) }
        }
        return true
    }
}
