import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The one place where the Media tools make a file from another: the bundled ffmpeg for videos and
/// sounds, macOS's ImageIO for images. Convert Media runs it on the files it is given; Download
/// Media on what it fetched (a sound in the format asked, images as JPEG). Foundation only.
enum MediaEncoding {
    struct Probe {
        var duration: Double?
        /// The format (demuxer) that reads the file: ffmpeg reads it with that one only.
        var format = ""
        var hasVideo = false
        var hasAudio = false
    }

    /// What ffprobe finds in a file.
    static func probe(_ file: URL, ffprobe: URL) async -> Probe {
        let result = await Shell.run(ffprobe.path, ["-v", "error", "-show_entries", "format=format_name,duration:stream=codec_type",
                                                    "-of", "default=noprint_wrappers=1", file.path])
        var probe = Probe()
        for line in result.output.split(separator: "\n") {
            if line.hasPrefix("duration=") { probe.duration = Double(line.dropFirst("duration=".count)) }
            if line.hasPrefix("format_name=") { probe.format = String(line.dropFirst("format_name=".count)) }
            if line == "codec_type=video" { probe.hasVideo = true }
            if line == "codec_type=audio" { probe.hasAudio = true }
        }
        return probe
    }

    /// Formats that only list other files (a concat list, a playlist, an image sequence…). ffmpeg
    /// recognizes them by their content, whatever the file's name: converting one would pull in the
    /// files it names, so they are refused.
    private static let listFormats: Set<String> = ["concat", "hls", "applehttp", "dash", "image2", "ffmetadata", "tee"]

    /// Makes `result` from `source` into `output`, a name reserved for it (Files.reserve): written
    /// over once made. `report` gets how far it is (0…1), when that is known. Failed or cancelled,
    /// it stops and removes what it started, the reserved name included.
    static func make(_ result: MediaResult, from source: URL, to output: URL,
                     report: @escaping @Sendable (Double?) -> Void) async throws {
        do {
            try await making(result, from: source, to: output, report: report)
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
    }

    private static func making(_ result: MediaResult, from source: URL, to output: URL,
                               report: @escaping @Sendable (Double?) -> Void) async throws {
        switch result {
        case .image(let format, let side):
            try await image(source, to: output, format: format, maxSide: side)
        case .images(let format?):
            try await image(source, to: output, format: format, maxSide: 0)
        case .video(let format, let height):
            try await ffmpeg(source, to: output, report: report) { probe in
                guard probe.hasVideo else { throw MediaFailure("This file has no picture to convert.") }
                if format == .gif {
                    return ["-an", "-vf", gifFilter(height: height), "-loop", "0"]
                }
                return (height > 0 ? ["-vf", "scale=-2:'min(\(height),ih)'"] : []) + videoArguments(format)
            }
        case .sound(let format):
            try await ffmpeg(source, to: output, report: report) { probe in
                guard probe.hasAudio else { throw MediaFailure("This file has no sound.") }
                return ["-vn", "-map", "0:a:0"] + format.ffmpegArguments
            }
        case .download, .images(nil):
            // A video as the site gives it, images as published: nothing to make.
            throw MediaFailure("Nothing to convert.")
        }
    }

    // MARK: ffmpeg

    private static func videoArguments(_ format: VideoFormat) -> [String] {
        switch format {
        case .h264:
            ["-c:v", "h264_videotoolbox", "-q:v", "65", "-c:a", "aac_at", "-b:a", "192k", "-movflags", "+faststart"]
        case .hevc:
            ["-c:v", "hevc_videotoolbox", "-q:v", "60", "-tag:v", "hvc1", "-c:a", "aac_at", "-b:a", "192k", "-movflags", "+faststart"]
        case .prores:
            ["-c:v", "prores_ks", "-profile:v", "2", "-c:a", "pcm_s16le"]
        case .gif:
            []
        }
    }

    /// A GIF with its own palette (better colours than the web's 216), 15 images a second.
    private static func gifFilter(height: Int) -> String {
        let scale = height > 0 ? "scale=-2:'min(\(height),ih)':flags=lanczos," : ""
        return "fps=15,\(scale)split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4"
    }

    private static func ffmpeg(_ source: URL, to output: URL, report: @escaping @Sendable (Double?) -> Void,
                               arguments: (Probe) throws -> [String]) async throws {
        let ffmpeg = try BundledTools.ffmpeg()
        let probe = await probe(source, ffprobe: try BundledTools.ffprobe())
        try Task.checkCancellation()
        guard !probe.format.isEmpty else { throw MediaFailure("This file can't be read.") }
        guard Set(probe.format.split(separator: ",").map(String.init)).isDisjoint(with: listFormats) else {
            throw MediaFailure("This file is a list of other files, not a media file.")
        }
        // ffmpeg writes beside the reserved name (".<name>.kanif.<ext>", the extension telling it
        // the format), which the finished file then replaces at once: the name never holds half a
        // file, and ffmpeg (-n) never writes over anything.
        let writing = output.deletingLastPathComponent()
            .appendingPathComponent(".\(output.deletingPathExtension().lastPathComponent).kanif.\(output.pathExtension)")
        defer { try? FileManager.default.removeItem(at: writing) }
        // ffmpeg reads the file with the format ffprobe found, nothing else: a file swapped in the
        // meantime for a list of other files is refused. The metadata stays, but not the place
        // where it was filmed.
        let all = ["-hide_banner", "-loglevel", "error", "-nostats", "-progress", "pipe:1", "-n",
                   "-format_whitelist", probe.format, "-i", source.path, "-map_metadata", "0", "-sn", "-dn",
                   "-metadata", "location=", "-metadata", "location-eng=", "-metadata", "com.apple.quicktime.location.ISO6709="]
            + (try arguments(probe)) + [writing.path]
        final class Last: @unchecked Sendable { let lock = NSLock(); var error: String? }
        let last = Last()
        let duration = probe.duration
        report(nil)
        let status = await Shell.run(ffmpeg.path, all) { line, isError in
            if isError {
                last.lock.withLock { last.error = line }
            } else if line.hasPrefix("out_time_us="), let duration, duration > 0,
                      let micro = Double(line.dropFirst("out_time_us=".count)) {
                report(min(max(micro / 1_000_000 / duration, 0), 1))
            }
        }.status
        if Task.isCancelled || status != 0 {
            try Task.checkCancellation()
            let error = last.lock.withLock { last.error }
            if all.contains("libmp3lame"), error?.contains("Encoder not found") == true || error?.contains("libmp3lame") == true {
                throw MediaFailure("MP3 isn't in this build of Kanif: choose M4A.")
            }
            throw MediaFailure(error.map { "Conversion failed: \($0)" } ?? "Conversion failed.")
        }
        guard rename(writing.path, output.path) == 0 else { throw MediaFailure("The converted file couldn't be put in place.") }
    }

    // MARK: Images

    /// Decodes the image upright (EXIF orientation applied), shrinks it if asked, and writes it in
    /// the chosen format. Metadata is kept, except the location (the GPS position and the place
    /// written out in words) and the orientation (now baked in). The work runs apart (a cancel
    /// doesn't reach it): cancelled meanwhile, its file is not the result (`make` removes it).
    static func image(_ source: URL, to output: URL, format: ImageFormat, maxSide: Int) async throws {
        try await Task.detached(priority: .userInitiated) {
            try convertImage(source, to: output, format: format, maxSide: maxSide)
        }.value
        try Task.checkCancellation()
    }

    private static func convertImage(_ source: URL, to output: URL, format: ImageFormat, maxSide: Int) throws {
        guard let input = CGImageSourceCreateWithURL(source as CFURL, nil),
              CGImageSourceGetCount(input) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else {
            throw MediaFailure("Not an image macOS can read.")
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
            throw MediaFailure("Not an image macOS can read.")
        }
        if format == .jpeg, image.hasAlpha, let flat = image.onWhite() { image = flat }

        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, format.type.identifier as CFString, 1, nil) else {
            throw MediaFailure("\(format.title) can't be written on this Mac.")
        }
        var metadata = properties
        for key in [kCGImagePropertyGPSDictionary, kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight,
                    kCGImagePropertyOrientation, kCGImagePropertyHasAlpha] {
            metadata.removeValue(forKey: key)
        }
        if var iptc = metadata[kCGImagePropertyIPTCDictionary] as? [CFString: Any] {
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
            try? FileManager.default.removeItem(at: output)
            throw MediaFailure("Conversion failed: the file couldn't be written.")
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
