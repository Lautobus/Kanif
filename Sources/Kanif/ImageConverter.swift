import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum ImageFormat: String, CaseIterable, Identifiable {
    case jpeg, png, heic, tiff

    var id: String { rawValue }

    var title: String {
        switch self {
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        }
    }

    var hint: String {
        switch self {
        case .jpeg: "Opens everywhere: web, Midjourney, messaging apps. Light files."
        case .png: "Lossless, keeps transparency. Larger files."
        case .heic: "Apple's format: about half the size of JPEG, but not accepted everywhere on the web."
        case .tiff: "Lossless, for print and editing. Very large files."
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
}

/// The longest side, in pixels. Only ever shrinks.
enum ImageSize: Int, CaseIterable, Identifiable {
    case original = 0, large = 4096, medium = 2048, small = 1024

    var id: Int { rawValue }

    var title: String { self == .original ? "Original" : "\(rawValue) px" }
}

/// Converts images with macOS's own ImageIO, one after another. Each result is saved next to its
/// source as "Name (converted).jpg"; the photo's location is left out.
@MainActor
final class ImageConverter: ObservableObject {
    static let shared = ImageConverter()

    @Published private(set) var jobs: [ImageJob] = []
    @Published var format: ImageFormat {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: "imageConversion.format") }
    }
    @Published var size: ImageSize {
        didSet { UserDefaults.standard.set(size.rawValue, forKey: "imageConversion.size") }
    }
    private var working = false
    /// Where results go: empty means next to the original (set in Settings).
    static let folderKey = "imageConversion.folder"

    var hasRunningJobs: Bool { jobs.contains { $0.isActive } }
    var hasFinishedJobs: Bool { jobs.contains { !$0.isActive } }

    init() {
        format = ImageFormat(rawValue: UserDefaults.standard.string(forKey: "imageConversion.format") ?? "") ?? .jpeg
        size = ImageSize(rawValue: UserDefaults.standard.integer(forKey: "imageConversion.size")) ?? .original
    }

    func add(_ files: [URL]) {
        let folder = OutputFolder.current(Self.folderKey)
        for file in files {
            jobs.insert(ImageJob(source: file, format: format, size: size, folder: folder), at: 0)
        }
        Task { await work() }
    }

    func clearFinished() { jobs.removeAll { !$0.isActive } }
    func cancelAll() { jobs.filter(\.isActive).forEach { $0.cancel() } }

    /// Runs the waiting jobs one at a time, oldest first.
    private func work() async {
        guard !working else { return }
        working = true
        var done = 0
        let total = jobs.filter(\.isActive).count
        while let job = jobs.last(where: { if case .waiting = $0.state { true } else { false } }) {
            DockProgress.update(fraction: total > 0 ? Double(done) / Double(total) : nil,
                                remaining: jobs.filter(\.isActive).count, failed: false)
            await job.run()
            done += 1
        }
        working = false
        let failed = jobs.contains { if case .failed = $0.state { true } else { false } }
        DockProgress.update(fraction: nil, remaining: 0, failed: failed)
        ToolAppDelegate.workDidFinish()
    }
}

@MainActor
final class ImageJob: ObservableObject, Identifiable {
    enum State {
        case waiting
        case running
        case done(URL)
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let source: URL
    let format: ImageFormat
    let size: ImageSize
    let folder: URL?
    @Published var state: State = .waiting

    init(source: URL, format: ImageFormat, size: ImageSize, folder: URL?) {
        self.source = source
        self.format = format
        self.size = size
        self.folder = folder
    }

    var isActive: Bool {
        switch state {
        case .waiting, .running: true
        default: false
        }
    }

    var summary: String {
        size == .original ? format.title : "\(format.title) · \(size.title)"
    }

    func cancel() {
        if case .waiting = state { state = .cancelled }
    }

    func run() async {
        guard case .waiting = state else { return }
        state = .running
        let source = source, format = format, maxSide = size.rawValue
        let output = OutputFolder.url(for: source, fileExtension: format.fileExtension, in: folder)
        let result: Result<Void, ImageConversionError> = await Task.detached(priority: .userInitiated) {
            Result { try ImageConversion.convert(source, to: output, format: format, maxSide: maxSide) }
                .mapError { $0 as? ImageConversionError ?? .failed($0.localizedDescription) }
        }.value
        switch result {
        case .success:
            state = .done(output)
        case .failure(let error):
            try? FileManager.default.removeItem(at: output)
            state = .failed(error.message)
        }
    }
}

enum ImageConversionError: Error {
    case unreadable
    case failed(String)

    var message: String {
        switch self {
        case .unreadable: "Not an image macOS can read."
        case .failed(let detail): "Conversion failed: \(detail)"
        }
    }
}

enum ImageConversion {
    /// Decodes the image upright (EXIF orientation applied), shrinks it if asked, and writes it in
    /// the chosen format. Metadata is kept, except the location and the orientation (now baked in).
    static func convert(_ source: URL, to output: URL, format: ImageFormat, maxSide: Int) throws {
        guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
              CGImageSourceGetCount(input) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw ImageConversionError.unreadable
        }
        let longest = max(width, height)
        let target = maxSide > 0 ? min(maxSide, longest) : longest
        let decode: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: target,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard var image = CGImageSourceCreateThumbnailAtIndex(input, 0, decode as CFDictionary) else {
            throw ImageConversionError.unreadable
        }
        if format == .jpeg, image.hasAlpha, let flat = image.onWhite() { image = flat }

        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, format.type.identifier as CFString, 1, nil) else {
            throw ImageConversionError.failed("\(format.title) can't be written on this Mac.")
        }
        var metadata = properties
        for key in [kCGImagePropertyGPSDictionary, kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight,
                    kCGImagePropertyOrientation, kCGImagePropertyHasAlpha] {
            metadata.removeValue(forKey: key)
        }
        if var iptc = metadata[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
            // The place written out in words, not only the GPS coordinates.
            for key in [kCGImagePropertyIPTCCity, kCGImagePropertyIPTCSubLocation, kCGImagePropertyIPTCProvinceState,
                        kCGImagePropertyIPTCCountryPrimaryLocationName, kCGImagePropertyIPTCCountryPrimaryLocationCode,
                        kCGImagePropertyIPTCExtLocationCreated, kCGImagePropertyIPTCExtLocationShown] {
                iptc.removeValue(forKey: key)
            }
            metadata[kCGImagePropertyIPTCDictionary] = iptc
        }
        if var tiff = metadata[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff.removeValue(forKey: kCGImagePropertyTIFFOrientation)
            metadata[kCGImagePropertyTIFFDictionary] = tiff
        }
        if let quality = format.quality { metadata[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageConversionError.failed("the file couldn't be written.")
        }
    }
}

private extension CGImage {
    var hasAlpha: Bool {
        switch alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    /// Transparent areas on white, for JPEG (which has no transparency and would make them black).
    func onWhite() -> CGImage? {
        let space = colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space.model == .rgb ? space : CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.draw(self, in: rect)
        return context.makeImage()
    }
}

// MARK: - Window

struct ImageConverterWindow: View {
    @ObservedObject private var converter = ImageConverter.shared
    @ObservedObject private var settings = ToolSettings.shared
    /// The head's band, empty while the settings show (see BandStage).
    @State private var band = BandStage(empty: ToolSettings.shared.showing)

    var body: some View {
        VStack(spacing: 0) {
            HeadStrip(stage: band) {
                HStack(spacing: 4) {
                    SettingMenu(label: "Format", selection: $converter.format, options: ImageFormat.allCases) { $0.title }
                        .help(converter.format.hint + " The photo's location is left out.")
                    SettingMenu(label: "Size", selection: $converter.size, options: ImageSize.allCases) { $0.title }
                        .help("Longest side; smaller images are left as they are")
                }
                .padding(.leading, -9) // the menus' text on the 16 pt margin
            }
            SettingsSwap(showing: settings.showing, band: $band) {
                OutputSettings(key: ImageConverter.folderKey, noun: "images")
            } content: {
                FileToolBody(items: converter.jobs, noun: "image", symbol: "photo.stack",
                             types: [.image], status: statusText, canClear: converter.hasFinishedJobs,
                             folderKey: ImageConverter.folderKey,
                             add: { converter.add($0) }, clear: { converter.clearFinished() }) { job in
                    ImageJobRow(job: job)
                }
            }
        }
        // New files (dropped on the Dock icon…): back from the settings to the list.
        .onChange(of: converter.jobs.count) { old, new in if new > old { settings.showing = false } }
        .frame(width: KanifUI.width)
        .background(KanifUI.bodyColor)
        .background(KanifWindowStyle())
        .toolbar { ToolbarItem(placement: .primaryAction) { GearButton() } }
    }

    private var statusText: String {
        let active = converter.jobs.filter(\.isActive).count
        var parts = [counted(converter.jobs.count, "image")]
        if active > 0 { parts.append("\(active) to convert") }
        parts.append("drop more or ⌘O")
        return parts.joined(separator: " · ")
    }
}

struct ImageJobRow: View {
    @ObservedObject var job: ImageJob

    var body: some View {
        content
            .contextMenu {
                if case .done(let output) = job.state {
                    Button("Open") { NSWorkspace.shared.open(output) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([output]) }
                }
                Button("Show Original in Finder") { NSWorkspace.shared.activateFileViewerSelecting([job.source]) }
                if job.isActive {
                    Divider()
                    Button("Cancel") { job.cancel() }
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch job.state {
        case .waiting:
            JobRowView(title: job.source.lastPathComponent, status: "Waiting · \(job.summary)",
                       action: ("xmark.circle.fill", "Cancel", { job.cancel() })) { FileThumbnail(url: job.source) }
        case .running:
            JobRowView(title: job.source.lastPathComponent, status: "Converting · \(job.summary)", indeterminate: true) {
                FileThumbnail(url: job.source)
            }
        case .done(let output):
            JobRowView(title: job.source.lastPathComponent, status: output.lastPathComponent, tone: .done,
                       action: ("magnifyingglass", "Show in Finder", { NSWorkspace.shared.activateFileViewerSelecting([output]) })) {
                FileThumbnail(url: output)
            }
            .onDrag { NSItemProvider(contentsOf: output) ?? NSItemProvider() }
        case .failed(let message):
            JobRowView(title: job.source.lastPathComponent, status: message, tone: .failed) { FileThumbnail(url: job.source) }
        case .cancelled:
            JobRowView(title: job.source.lastPathComponent, status: "Canceled") { FileThumbnail(url: job.source) }
        }
    }
}

struct ImageConverterApp: App {
    @NSApplicationDelegateAdaptor(ToolAppDelegate.self) private var delegate

    init() {
        ToolAppDelegate.hasRunningWork = { ImageConverter.shared.hasRunningJobs }
        ToolAppDelegate.stopAllWork = { ImageConverter.shared.cancelAll() }
        ToolAppDelegate.openFiles = { ImageConverter.shared.add($0) }
        // Developer aid: `--convert <file>` adds a file at launch.
        let arguments = DeveloperAids.arguments
        if let index = arguments.firstIndex(of: "--convert"), index + 1 < arguments.count {
            let file = URL(fileURLWithPath: arguments[index + 1])
            DispatchQueue.main.async { MainActor.assumeIsolated { ImageConverter.shared.add([file]) } }
        }
    }

    var body: some Scene {
        Window("Convert Image", id: "main") {
            ImageConverterWindow().fitsWindow()
        }
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unified)
        .commands { ToolSettingsCommands() }
    }
}
