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

    /// Screen Recording, which everything here needs. The first time, macOS asks by itself (and
    /// puts Kanif in its list); after that it stays silent, so Kanif says what is missing.
    static func hasPermission(_ m: ToolboxModel) -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let asked = "askedScreenRecording"
        let defaults = UserDefaults.standard
        m.closePanel()
        guard defaults.bool(forKey: asked) else {
            defaults.set(true, forKey: asked)
            CGRequestScreenCaptureAccess()
            return false
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Allow screen capture"
        alert.informativeText = "Kanif needs Screen Recording access to capture your screen and pick colors. Turn Kanif on in System Settings › Privacy & Security › Screen & System Audio Recording, then reopen it."
        alert.addButton(withTitle: "Open Settings…")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            CGRequestScreenCaptureAccess() // back in macOS's list, if it was taken out of it
            m.openScreenRecordingSettings()
        }
        return false
    }

    // MARK: Copy, Save & Record

    /// An area. The target comes first, then what becomes of it: the one set in its row, or the bar's.
    static func area(_ m: ToolboxModel) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        try? await Task.sleep(for: KanifUI.clearOfScreen)
        let setting = m.afterSelecting[.area]?.result
        let shot = await ZoneSelector.shared.select(ZoneAction(setting))
        m.reactivatePreviousApp()
        guard let shot, let result = setting ?? ZoneSelector.shared.result else { return }
        if result == .record {
            try? await Task.sleep(for: KanifUI.selectorGone)
            startRecording(m, ["-R", rectArgument(shot.rect)], zone: shot.rect)
            return
        }
        guard let image = shot.image else {
            // The screen couldn't be frozen: macOS takes the area as it is now.
            try? await Task.sleep(for: KanifUI.selectorGone)
            await take(["-R", rectArgument(shot.rect)], result)
            return
        }
        deliver(image, scale: shot.scale, result, m)
    }

    /// A picture Kanif made itself (an area of the frozen screen, a scrolling capture), with the shutter: to the
    /// clipboard, or to macOS's thumbnail (Save).
    static func deliver(_ image: CGImage, scale: CGFloat, _ result: CaptureResult, _ m: ToolboxModel) {
        ScreenshotUI.playShutter()
        if result == .copy {
            Clipboard.copy(image, scale: scale)
            ToastHUD.shared.show("Copied to clipboard")
        } else {
            ScreenshotUI.show(image, scale: scale, folder: m.captureFolderURL)
        }
    }

    /// The window itself (`-l`), with its shadow unless macOS's settings say otherwise, even where
    /// another window covers it. Recorded, it is its place on the screen: `screencapture` records
    /// the screen or a rectangle, not a window, so it doesn't follow the window if it moves.
    static func window(_ m: ToolboxModel) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        try? await Task.sleep(for: KanifUI.clearOfScreen)
        let setting = m.afterSelecting[.window]?.result
        let chosen = await ZoneSelector.shared.selectWindow(ZoneAction(setting))
        guard let chosen, let result = setting ?? ZoneSelector.shared.result else {
            m.reactivatePreviousApp()
            return
        }
        if result == .record {
            NSRunningApplication(processIdentifier: chosen.app)?.activate() // the window in front
            try? await Task.sleep(for: KanifUI.appInFront)
            startRecording(m, ["-R", rectArgument(chosen.rect)], zone: chosen.rect)
        } else {
            m.reactivatePreviousApp()
            try? await Task.sleep(for: KanifUI.selectorGone)
            await take(["-l", "\(chosen.windowID)"], result)
        }
    }

    /// The screen under the pointer, or the one whose bar is used.
    static func screen(_ m: ToolboxModel) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        var display = displayUnderPointer()
        var result = m.afterSelecting[.screen]?.result
        if result == nil {
            try? await Task.sleep(for: KanifUI.clearOfScreen)
            let screen = await ZoneSelector.shared.selectScreen()
            m.reactivatePreviousApp()
            guard let screen, let asked = ZoneSelector.shared.result else { return }
            display = displayArgument(screen)
            result = asked
        } else {
            m.reactivatePreviousApp()
        }
        try? await Task.sleep(for: KanifUI.appInFront)
        if result == .record {
            startRecording(m, display, zone: nil)
        } else if let result {
            await take(display, result)
        }
    }

    /// A picture by macOS's `screencapture`: to the clipboard, or to its thumbnail in the format chosen.
    private static func take(_ target: [String], _ result: CaptureResult) async {
        if result == .copy {
            let status = await Shell.run(screencapture, ["-c"] + target).status
            if status == 0 { ToastHUD.shared.show("Copied to clipboard") }
        } else {
            await Shell.run(screencapture, ["-u", "-t", Screenshots.format.screencaptureType] + target + [ignoredFile])
        }
    }

    // MARK: Pick from Screen

    /// Text recognition by macOS (Vision, on device) on a selected area; the text goes to the clipboard.
    static func textFromZone(_ m: ToolboxModel) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        try? await Task.sleep(for: KanifUI.clearOfScreen)
        let picked = await pictureToRead(.copyText)
        m.reactivatePreviousApp()
        guard let (picked, place) = picked else { return }
        guard case .image(let image) = picked else {
            ToastHUD.shared.failed("Kanif can't read this \(place)")
            return
        }
        guard let text = await recognizeText(image), !text.isEmpty else {
            ToastHUD.shared.failed("No text found in this \(place)")
            return
        }
        Clipboard.copy(text)
        let lines = text.components(separatedBy: "\n").count
        ToastHUD.shared.show("Text copied · \(text.count) characters" + (lines > 1 ? ", \(lines) lines" : ""))
    }

    /// What a QR code on the screen holds: its area selected like a text's, its window says it.
    static func readCode(_ m: ToolboxModel) async {
        guard hasPermission(m) else { return }
        m.closePanel()
        await QRCodeWindow.shared.readScreen(returningTo: m.previousApp)
    }

    /// What Extract Text and QR Code's Read read: the area chosen on the frozen screen, or an image
    /// opened from its plate (Open Image…, ⌘O), with the word for it in messages (« area », « image »).
    /// nil: cancelled, there or in the Finder.
    static func pictureToRead(_ action: ZoneAction) async -> (picked: ImageFile.Picked, place: String)? {
        switch await ZoneSelector.shared.selectToRead(action) {
        case .area(let shot):
            return ((await picture(of: shot)).map(ImageFile.Picked.image) ?? .unreadable, "area")
        case .openImage:
            return await ImageFile.choose(for: nil).map { ($0, "image") }
        case nil:
            return nil
        }
    }

    /// The area chosen, as a picture to read: the frozen screen's or, if it couldn't be frozen, the
    /// area as it is now, taken by macOS.
    static func picture(of shot: ZoneShot) async -> CGImage? {
        if let image = shot.image { return image }
        try? await Task.sleep(for: KanifUI.selectorGone)
        let file = URL(fileURLWithPath: NSTemporaryDirectory() + "kanif-area.png")
        defer { try? FileManager.default.removeItem(at: file) }
        await Shell.run(screencapture, ["-x", "-R", rectArgument(shot.rect), file.path])
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        // Decoded now: the file goes with this function.
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private static func recognizeText(_ image: CGImage) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = true
                do {
                    try VNImageRequestHandler(cgImage: image).perform([request])
                    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines.joined(separator: "\n"))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Colors…: what its value says (ColorWindow.pickFromPanel). Pick: the clicked pixel (as seen on
    /// screen, in sRGB), copied in the preferred format; Studio: the Studio. The loupe asks for the
    /// permission itself (ColorWindow.hasPermission), the Studio opens without it.
    static func pickColor(_ m: ToolboxModel) async {
        m.closePanel()
        await ColorWindow.shared.pickFromPanel(returningTo: m.previousApp)
    }

    // MARK: Recording

    /// Records until stopped from the floating capsule (RecordingHUD) or the menu bar icon,
    /// which both show the elapsed time.
    private static func startRecording(_ m: ToolboxModel, _ target: [String], zone: CGRect?) {
        guard !m.isRecording else { return }
        var arguments = ["-v", "-u"]
        if m.showClicks { arguments.append("-k") }
        arguments += target + [ignoredMovie]

        // screencapture stops cleanly when a key is typed on its input (Shell's `.typing`, Ctrl-C
        // as a fallback): the recording stops when this task is cancelled, from the capsule or the
        // menu bar icon.
        let recording = Task { @MainActor in
            let result = await Shell.run(screencapture, arguments, stop: .typing("x\n"))
            m.recordingEnded()
            RecordingHUD.shared.hide()
            if result.status == -1, !result.error.isEmpty {
                let alert = NSAlert()
                alert.messageText = "The recording couldn't start"
                alert.informativeText = result.error
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
            }
        }
        m.recordingStarted { recording.cancel() }
        RecordingHUD.shared.show(model: m, avoiding: zone)
    }

    // MARK: Helpers

    private static func rectArgument(_ rect: CGRect) -> String {
        "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))"
    }

    private static func displayUnderPointer() -> [String] {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }.map(displayArgument) ?? []
    }

    /// `-D n` for a screen (screencapture numbers displays from 1, main first).
    private static func displayArgument(_ screen: NSScreen) -> [String] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        guard ids.count > 1, let index = ids.firstIndex(of: screen.displayID) else { return [] }
        return ["-D", "\(index + 1)"]
    }
}
