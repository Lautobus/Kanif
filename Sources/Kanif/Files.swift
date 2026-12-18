import Foundation
import UniformTypeIdentifiers

// The files Kanif writes, whichever tool writes them: their image formats and their names.

/// An image file Kanif writes: a screenshot it saves itself, a picture Convert makes, Download's
/// images turned into JPEG. One list, with one quality per format, so that the same « HEIC » makes
/// the same file everywhere.
enum ImageFormat: String, CaseIterable, Codable, Identifiable {
    case jpeg, png, heic, tiff

    /// The formats of screenshots, in the order of macOS's own menu (⇧⌘5 › Options).
    static let screenshots: [ImageFormat] = [.png, .jpeg, .heic, .tiff]
    /// The formats Convert Media makes.
    static let converted: [ImageFormat] = [.jpeg, .png, .heic]

    var id: String { rawValue }

    var title: String { self == .jpeg ? "JPEG" : rawValue.uppercased() }

    var hint: String {
        switch self {
        case .jpeg: "Opens everywhere: web, Midjourney, messaging apps. Light files."
        case .png: "Lossless, keeps transparency. Larger files."
        case .heic: "Apple's format: about half the size of JPEG, but not accepted everywhere on the web."
        case .tiff: "Lossless, for printing and editing. Very large files."
        }
    }

    var type: UTType {
        switch self {
        case .jpeg: .jpeg
        case .png: .png
        case .heic: .heic
        case .tiff: .tiff
        }
    }

    var fileExtension: String { self == .jpeg ? "jpg" : rawValue }

    /// Compression quality for the lossy formats (nil: lossless).
    var quality: Double? {
        switch self {
        case .jpeg: 0.9
        case .heic: 0.85
        case .png, .tiff: nil
        }
    }

    /// Its name for macOS's screenshots (`screencapture -t`, the `type` of com.apple.screencapture).
    var screencaptureType: String { fileExtension }

    init?(screencaptureType name: String) {
        guard let format = ImageFormat.allCases.first(where: { $0.screencaptureType == name.lowercased() }) else { return nil }
        self = format
    }
}

enum Files {
    /// A free name in `folder`: "Name.ext", else "Name 2.ext", "Name 3.ext"… Anything already
    /// there counts as taken, a symbolic link included, even one pointing nowhere: writing through
    /// it would create a file somewhere else.
    static func freeName(_ name: String, _ fileExtension: String, in folder: URL) -> URL {
        var candidate = folder.appendingPathComponent("\(name).\(fileExtension)")
        var number = 2
        while (try? FileManager.default.attributesOfItem(atPath: candidate.path)) != nil {
            candidate = folder.appendingPathComponent("\(name) \(number).\(fileExtension)")
            number += 1
        }
        return candidate
    }
}
