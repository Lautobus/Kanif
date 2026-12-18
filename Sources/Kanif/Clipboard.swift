import AppKit

/// What Kanif puts on the clipboard, the same way whichever tool copies it.
@MainActor
enum Clipboard {
    /// A text.
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// A picture: PNG and TIFF, at the screen's resolution (144 dpi on a Retina screen, `scale` 2),
    /// like `screencapture -c`.
    static func copy(_ image: CGImage, scale: CGFloat) {
        guard let png = png(image, scale: scale) else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        pasteboard.setData(png, forType: .png)
        if let tiff = rep.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
    }

    /// A picture as PNG; its size in points travels in the file, so a Retina capture shows at its
    /// real size.
    static func png(_ image: CGImage, scale: CGFloat) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep.representation(using: .png, properties: [:])
    }
}
