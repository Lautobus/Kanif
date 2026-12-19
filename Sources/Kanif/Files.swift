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
    /// A new file's name in `folder`, taken at once: "Name.ext", else "Name 2.ext", "Name 3.ext"…,
    /// created empty in the same step (O_CREAT | O_EXCL), so two works at the same moment never get
    /// the same one. Anything already there counts as taken, a symbolic link included, even one
    /// pointing nowhere: writing through it would create a file somewhere else. The caller writes
    /// over it, or removes it if it fails: it is its own.
    static func reserve(_ name: String, _ fileExtension: String, in folder: URL) throws -> URL {
        var number = 1
        while true {
            let candidate = folder.appendingPathComponent(number == 1 ? "\(name).\(fileExtension)" : "\(name) \(number).\(fileExtension)")
            let descriptor = open(candidate.path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
            if descriptor >= 0 {
                close(descriptor)
                return candidate
            }
            guard errno == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            number += 1
        }
    }
}
