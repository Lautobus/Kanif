import AppKit

/// What Kanif puts on the clipboard, the same way whichever tool copies it.
@MainActor
enum Clipboard {
    /// Where Kanif copies and what ⌘V reads: macOS's clipboard. A check sets a private one, so that
    /// it never touches the user's.
    static var board: NSPasteboard = .general

    /// A text.
    static func copy(_ text: String) {
        let pasteboard = board
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// A picture: PNG and TIFF, at the screen's resolution (144 dpi on a Retina screen, `scale` 2),
    /// like `screencapture -c`.
    static func copy(_ image: CGImage, scale: CGFloat) {
        guard let png = png(image, scale: scale) else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let pasteboard = board
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        pasteboard.setData(png, forType: .png)
        if let tiff = rep.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
    }

    /// An SVG drawing, as itself (the apps that take vectors), as a picture (`fallback`, for the
    /// others) and as its text.
    static func copySVG(_ svg: String, fallback: CGImage) {
        let pasteboard = board
        pasteboard.clearContents()
        pasteboard.declareTypes([.svg, .png, .string], owner: nil)
        pasteboard.setData(Data(svg.utf8), forType: .svg)
        if let png = png(fallback, scale: 1) { pasteboard.setData(png, forType: .png) }
        pasteboard.setString(svg, forType: .string)
    }

    /// A picture as PNG; its size in points travels in the file, so a Retina capture shows at its
    /// real size.
    static func png(_ image: CGImage, scale: CGFloat) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep.representation(using: .png, properties: [:])
    }
}

extension NSPasteboard.PasteboardType {
    static let svg = NSPasteboard.PasteboardType("public.svg-image")
}
