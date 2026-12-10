import AppKit
import CoreGraphics
import Vision

/// Every area, window and pixel is chosen with Kanif's selector (ZoneSelector), on the frozen screen.
/// An area's picture is that frozen screen, cropped, and goes to macOS's floating thumbnail
/// (ScreenshotUI) or the clipboard. Windows, screens and recordings go through macOS's own
/// `screencapture`, launched by this app (so this app's Screen Recording permission covers it); `-u`
/// hands the result to the same thumbnail. Click it to annotate or crop a picture, or trim a video,
/// exactly like after ⇧⌘4 / ⇧⌘5. The file lands where macOS saves screenshots.
@MainActor
enum Capture {
    static let screencapture = "/usr/sbin/screencapture"

    /// `-u` still wants a file name, then ignores it.
    static var ignoredFile: String { NSTemporaryDirectory() + "kanif-ignored.png" }
    static var ignoredMovie: String { NSTemporaryDirectory() + "kanif-ignored.mov" }

    static func hasPermission(_ m: ToolboxModel) -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        CGRequestScreenCaptureAccess() // macOS's own prompt the first time; puts the app in the list
        m.banner = Banner(
            text: "macOS needs to allow “Kanif” to record the screen: turn it on in System Settings › Privacy & Security › Screen & System Audio Recording, then reopen the app.",
            actionTitle: "Open Settings",
            action: { m.openScreenRecordingSettings() }
        )
        return false
    }

    // MARK: Pictures

    static func zone(_ m: ToolboxModel, toClipboard: Bool = false) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        try? await Task.sleep(for: .milliseconds(180))
        let shot = await ZoneSelector.shared.select(toClipboard ? .copy : .capture)
        m.reactivatePreviousApp()
        guard let shot else { return }
        guard let image = shot.image else {
            // The screen couldn't be frozen: macOS takes the area as it is now.
            try? await Task.sleep(for: .milliseconds(120)) // let the overlay disappear
            await Shell.run(screencapture, (toClipboard ? ["-c"] : ["-u"]) + ["-R", rectArgument(shot.rect)] + (toClipboard ? [] : [ignoredFile]))
            return
        }
        ScreenshotUI.playShutter()
        if toClipboard {
            ScreenshotUI.copy(image, scale: shot.scale)
        } else {
            ScreenshotUI.show(image, scale: shot.scale, folder: m.captureFolderURL)
        }
    }

    /// The window itself (`-l`), with its shadow unless macOS's settings say otherwise, even where
    /// another window covers it.
    static func window(_ m: ToolboxModel, toClipboard: Bool = false) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        try? await Task.sleep(for: .milliseconds(180))
        let chosen = await ZoneSelector.shared.selectWindow(toClipboard ? .copy : .capture)
        m.reactivatePreviousApp()
        guard let chosen else { return }
        try? await Task.sleep(for: .milliseconds(120))
        let window = ["-l", "\(chosen.windowID)"]
        await Shell.run(screencapture, toClipboard ? ["-c"] + window : ["-u"] + window + [ignoredFile])
    }

    static func fullScreen(_ m: ToolboxModel, toClipboard: Bool = false) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        m.reactivatePreviousApp()
        try? await Task.sleep(for: .milliseconds(300))
        await Shell.run(screencapture, toClipboard ? ["-c"] + displayUnderPointer() : ["-u"] + displayUnderPointer() + [ignoredFile])
    }

    // MARK: Pick from Screen

    /// Text recognition by macOS (Vision, on device) on a selected area; the text goes to the clipboard.
    static func textFromZone(_ m: ToolboxModel) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        try? await Task.sleep(for: .milliseconds(180))
        let shot = await ZoneSelector.shared.select(.copyText)
        m.reactivatePreviousApp()
        guard let shot else { return }
        let text: String?
        if let image = shot.image {
            text = await recognizeText { VNImageRequestHandler(cgImage: image) }
        } else {
            // The screen couldn't be frozen: macOS takes the area as it is now.
            try? await Task.sleep(for: .milliseconds(120))
            let file = URL(fileURLWithPath: NSTemporaryDirectory() + "kanif-text.png")
            await Shell.run(screencapture, ["-x", "-R", rectArgument(shot.rect), file.path])
            text = await recognizeText { VNImageRequestHandler(url: file) }
            try? FileManager.default.removeItem(at: file)
        }
        guard let text, !text.isEmpty else {
            ToastHUD.shared.show("No text found in this area")
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        let lines = text.components(separatedBy: "\n").count
        ToastHUD.shared.show("Text copied · \(text.count) characters" + (lines > 1 ? ", \(lines) lines" : ""))
    }

    private static func recognizeText(_ handler: @escaping @Sendable () -> VNImageRequestHandler) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = true
                do {
                    try handler().perform([request])
                    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines.joined(separator: "\n"))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Color of the clicked pixel (as seen on screen, in sRGB): copied in the preferred format, and
    /// shown in the Color Picker window (formats, shades, harmonies, contrast, history).
    static func pickColor(_ m: ToolboxModel) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        await ColorWindow.shared.pick(returningTo: m.previousApp)
    }

    // MARK: Videos

    static func videoScreen(_ m: ToolboxModel) async {
        guard !m.isRecording, hasPermission(m) else { return }
        m.closePanel()
        m.reactivatePreviousApp()
        try? await Task.sleep(for: .milliseconds(300))
        startRecording(m, displayUnderPointer(), zone: nil)
    }

    static func videoZone(_ m: ToolboxModel) async {
        guard !m.isRecording, hasPermission(m) else { return }
        m.closePanel()
        try? await Task.sleep(for: .milliseconds(180))
        let shot = await ZoneSelector.shared.select(.record)
        m.reactivatePreviousApp()
        guard let shot else { return }
        try? await Task.sleep(for: .milliseconds(120))
        startRecording(m, ["-R", rectArgument(shot.rect)], zone: shot.rect)
    }

    /// The area of the window you click (it doesn't follow the window if it moves: screencapture
    /// records the screen or a rectangle, not a window).
    static func videoWindow(_ m: ToolboxModel) async {
        guard !m.isRecording, hasPermission(m) else { return }
        m.closePanel()
        try? await Task.sleep(for: .milliseconds(180))
        guard let chosen = await ZoneSelector.shared.selectWindow(.record) else {
            m.reactivatePreviousApp()
            return
        }
        NSRunningApplication(processIdentifier: chosen.app)?.activate() // the window in front
        try? await Task.sleep(for: .milliseconds(250))
        startRecording(m, ["-R", rectArgument(chosen.rect)], zone: chosen.rect)
    }

    /// Records until stopped from the floating capsule (RecordingHUD) or the menu bar icon,
    /// which both show the elapsed time.
    private static func startRecording(_ m: ToolboxModel, _ target: [String], zone: CGRect?) {
        var arguments = ["-v", "-u"]
        if m.showClicks { arguments.append("-k") }
        arguments += target + [ignoredMovie]

        let process = Process()
        process.executableURL = URL(fileURLWithPath: screencapture)
        process.arguments = arguments
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in
            Task { @MainActor in
                m.recordingEnded()
                RecordingHUD.shared.hide()
            }
        }
        do {
            try process.run()
        } catch {
            m.banner = Banner(text: "Recording couldn't start: \(error.localizedDescription)")
            return
        }
        m.recordingStarted {
            // screencapture stops when a key is typed on its input; Ctrl-C as a fallback.
            try? input.fileHandleForWriting.write(contentsOf: Data("x\n".utf8))
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if process.isRunning { process.interrupt() }
            }
        }
        RecordingHUD.shared.show(model: m, avoiding: zone)
    }

    // MARK: Helpers

    private static func rectArgument(_ rect: CGRect) -> String {
        "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))"
    }

    /// `-D n` for the screen under the pointer (screencapture numbers displays from 1, main first).
    private static func displayUnderPointer() -> [String] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        let mouse = NSEvent.mouseLocation
        guard ids.count > 1,
              let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
              let index = ids.firstIndex(of: screen.displayID) else { return [] }
        return ["-D", "\(index + 1)"]
    }
}

enum Shell {
    /// Runs a command and returns what it printed and its error output, separately.
    static func runCapturing(_ path: String, _ arguments: [String]) async -> (status: Int32, output: String, error: String) {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let output = Pipe(), error = Pipe()
            process.standardOutput = output
            process.standardError = error
            // Read while running, so a long output cannot fill the pipe and block the process.
            final class Collected: @unchecked Sendable { var out = Data(); var err = Data() }
            let collected = Collected()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async { collected.out = output.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            group.enter()
            DispatchQueue.global().async { collected.err = error.fileHandleForReading.readDataToEndOfFile(); group.leave() }
            process.terminationHandler = { finished in
                group.notify(queue: .global()) {
                    continuation.resume(returning: (finished.terminationStatus,
                                                    String(decoding: collected.out, as: UTF8.self),
                                                    String(decoding: collected.err, as: UTF8.self)))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: (-1, "", error.localizedDescription))
            }
        }
    }

    @discardableResult
    static func run(_ path: String, _ arguments: [String]) async -> (status: Int32, output: String) {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { finished in
                let data = output.fileHandleForReading.readDataToEndOfFile()
                continuation.resume(returning: (finished.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: (-1, ""))
            }
        }
    }
}
