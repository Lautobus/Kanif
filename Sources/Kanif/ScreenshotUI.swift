import AppKit
import ImageIO
import UniformTypeIdentifiers
import XPC

/// Pictures Kanif takes itself (the frozen screen inside an area): to macOS's screenshot thumbnail,
/// or to the clipboard, with the screenshot sound.
///
/// The thumbnail is the one after ⇧⌘4: click it to mark up or crop, drag it into an app; then macOS
/// saves the file where it saves screenshots, with its usual name. `screencapture -u` shows it only
/// for a capture of its own, so Kanif hands the picture to the service behind it,
/// `com.apple.screencaptureui`, the way Parallels Toolbox does. Apple doesn't document that service:
/// when macOS doesn't take the picture (no thumbnail and no new file within 2 s), Kanif saves it
/// itself in the screenshot folder, so a capture is never lost.
@MainActor
enum ScreenshotUI {
    static func show(_ image: CGImage, scale: CGFloat, folder: URL) {
        let format = Screenshots.format
        guard let data = data(image, scale: scale, format: format) else { return }
        let points = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let sent = Date()
        let delivery = send(data, as: format, points: points)
        Task {
            let taken = await macOSTookIt(delivery, since: sent, folder: folder)
            xpc_connection_cancel(delivery.connection)
            if !taken { save(data, as: format, in: folder, date: sent) }
        }
    }

    /// PNG and TIFF, at the screen's resolution (144 dpi on a Retina screen), like `screencapture -c`.
    static func copy(_ image: CGImage, scale: CGFloat) {
        guard let png = pngData(image, scale: scale) else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareTypes([.png, .tiff], owner: nil)
        pasteboard.setData(png, forType: .png)
        if let tiff = rep.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
    }

    /// macOS's screenshot sound, unless interface sounds are off (System Settings › Sound).
    static func playShutter() {
        let enabled = UserDefaults(suiteName: "com.apple.systemsound")?.object(forKey: "com.apple.sound.uiaudio.enabled") as? Int ?? 1
        guard enabled != 0 else { return }
        shutter = NSSound(contentsOfFile: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif",
                          byReference: true)
        shutter?.play()
    }

    private static var shutter: NSSound?

    /// The size in points travels in the file, so a Retina capture shows at its real size.
    static func pngData(_ image: CGImage, scale: CGFloat) -> Data? {
        let rep = NSBitmapImageRep(cgImage: image)
        rep.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        return rep.representation(using: .png, properties: [:])
    }

    /// The picture in the format chosen for screenshots, its size in points with it.
    static func data(_ image: CGImage, scale: CGFloat, format: ScreenshotFormat) -> Data? {
        guard format != .png else { return pngData(image, scale: scale) }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil) else { return nil }
        let options: [CFString: Any] = [kCGImagePropertyDPIWidth: 72 * scale, kCGImagePropertyDPIHeight: 72 * scale,
                                        kCGImageDestinationLossyCompressionQuality: 0.9]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    // MARK: The thumbnail's service

    /// Whether the connection broke before Kanif closed it (the service is gone).
    private final class Delivery: @unchecked Sendable {
        let connection: xpc_connection_t
        private let lock = NSLock()
        private var brokeEarly = false
        init(_ connection: xpc_connection_t) { self.connection = connection }
        var failed: Bool { lock.withLock { brokeEarly } }
        func markFailed() { lock.withLock { brokeEarly = true } }
    }

    /// The message Parallels Toolbox sends (read from its code): the picture and its type (PNG
    /// there), its size in points, "display" as the kind of capture, no shadow.
    private static func send(_ data: Data, as format: ScreenshotFormat, points: CGSize) -> Delivery {
        let connection = xpc_connection_create_mach_service("com.apple.screencaptureui", nil, 0)
        let delivery = Delivery(connection)
        xpc_connection_set_event_handler(connection) { event in
            if xpc_get_type(event) == XPC_TYPE_ERROR { delivery.markFailed() }
        }
        xpc_connection_resume(connection)

        let message = xpc_dictionary_create(nil, nil, 0)
        xpc_dictionary_set_string(message, "uti", format.type.identifier)
        xpc_dictionary_set_double(message, "tim", CFAbsoluteTimeGetCurrent())
        xpc_dictionary_set_string(message, "cpt", "display")
        xpc_dictionary_set_uint64(message, "msg", 0x14)
        xpc_dictionary_set_bool(message, "shd", false)
        xpc_dictionary_set_bool(message, "tbr", false)
        let picture = xpc_dictionary_create(nil, nil, 0)
        data.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress { xpc_dictionary_set_data(picture, "dta", base, data.count) }
        }
        xpc_dictionary_set_double(picture, "sca", 1)
        let frame = xpc_array_create(nil, 0)
        for value in [0, 0, points.width, points.height] { xpc_array_append_value(frame, xpc_double_create(Double(value))) }
        xpc_dictionary_set_value(picture, "frm", frame)
        let pictures = xpc_array_create(nil, 0)
        xpc_array_append_value(pictures, picture)
        xpc_dictionary_set_value(message, "img", pictures)
        xpc_connection_send_message(connection, message)
        return delivery
    }

    /// True once macOS shows the thumbnail (a window of its screenshot service) or has saved a new
    /// file in the screenshot folder (when the thumbnail is turned off); false after 2 s without.
    private static func macOSTookIt(_ delivery: Delivery, since sent: Date, folder: URL) async -> Bool {
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(100))
            if delivery.failed { return false }
            if thumbnailIsOnScreen() || hasNewFile(in: folder, since: sent) { return true }
        }
        return false
    }

    private static func thumbnailIsOnScreen() -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t else { return false }
            return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.screencaptureui"
        }
    }

    private static func hasNewFile(in folder: URL, since date: Date) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey],
                                                                   options: [.skipsHiddenFiles])) ?? []
        return files.contains { url in
            guard let created = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate else { return false }
            return created >= date.addingTimeInterval(-1)
        }
    }

    /// When macOS didn't take the picture: "Kanif Screenshot 2026-12-10 at 10.19.35.png".
    private static func save(_ data: Data, as format: ScreenshotFormat, in folder: URL, date: Date) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "Kanif Screenshot \(formatter.string(from: date))"
        var url = folder.appendingPathComponent(base + ".\(format.rawValue)")
        var number = 2
        // A name already taken, symbolic link included (even a broken one), moves to the next number.
        while (try? url.checkResourceIsReachable()) == true || (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            url = folder.appendingPathComponent("\(base) (\(number)).\(format.rawValue)")
            number += 1
        }
        do {
            try data.write(to: url, options: .withoutOverwriting)
            ToastHUD.shared.show("Saved to \(FileManager.default.displayName(atPath: folder.path))")
        } catch {
            ToastHUD.shared.show("The screenshot couldn't be saved: \(error.localizedDescription)", symbol: "exclamationmark.circle")
        }
    }
}
