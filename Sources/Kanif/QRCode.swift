import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers
import Vision

// QR codes, two tools: Create QR Code makes one from a link or a text (Core Image), in its window;
// Read QR Code is a gesture on the screen, like Extract Text (Vision), and its window only says what
// the code holds. Everything happens on the Mac. A link found in a code is shown in full and opens
// only when its button is clicked.

enum QRCode {
    /// The code's picture: black on white, whole pixels, with the white border scanners need.
    /// nil when the text is empty or too long for a QR code.
    static func image(of text: String, side: Int = 990) -> CGImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage, let modules = CIContext().createCGImage(code, from: code.extent) else { return nil }
        // Core Image leaves one module of white around the code; the standard asks for four.
        let count = modules.width + 6
        // The same number of pixels for every module: the picture is as large as that allows.
        let pixels = max(side / count, 2)
        let full = pixels * count
        guard let context = CGContext(data: nil, width: full, height: full, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: full, height: full))
        context.interpolationQuality = .none
        context.draw(modules, in: CGRect(x: 3 * pixels, y: 3 * pixels, width: modules.width * pixels, height: modules.height * pixels))
        return context.makeImage()
    }

    static func png(_ image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// The first reading after Kanif starts takes a second or two: macOS gets its recognition ready.
    /// Asked while the area is being chosen, it is ready by the time there is something to read.
    static func getReady() {
        guard let blank = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage() else { return }
        Task { _ = await read(blank) }
    }

    /// What the QR codes of a picture say, the largest first.
    static func read(_ image: CGImage) async -> [String] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr, .microQR]
                try? VNImageRequestHandler(cgImage: image).perform([request])
                let found = (request.results ?? [])
                    .sorted { $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height }
                    .compactMap(\.payloadStringValue)
                var seen = Set<String>()
                continuation.resume(returning: found.filter { !$0.isEmpty && seen.insert($0).inserted })
            }
        }
    }

    /// The web address a code holds: http or https only, with a site. Anything else (a phone
    /// number, a Wi-Fi network, a file…) is shown as text, without a button to open it.
    static func webLink(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains(where: \.isWhitespace), let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty else { return nil }
        return url
    }
}

// MARK: - Windows

/// What the two QR code windows share. They belong to Kanif, like the Color Picker: reading a code
/// on the screen uses Kanif's own selection and its one Screen Recording permission.
@MainActor
class CodeWindow: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var lastCopied: String?

    private(set) var window: NSWindow?
    private var copiedReset: DispatchWorkItem?
    private let title: String
    private let placeKey: String

    fileprivate init(_ title: String, placeKey: String) {
        self.title = title
        self.placeKey = placeKey
    }

    /// Built the first time, then kept.
    fileprivate func prepare<Content: View>(_ content: () -> Content) -> NSWindow {
        if let window { return window }
        let made = KanifWindows.make(title, width: KanifUI.Width.code, content: content())
        KanifWindows.place(made, placeKey)
        made.delegate = self
        window = made
        return made
    }

    func windowDidMove(_ notification: Notification) {
        if let window { KanifWindows.remember(window, placeKey) }
    }

    func windowWillClose(_ notification: Notification) {
        if let window { KanifWindows.shared.closed(window) }
    }

    fileprivate func flashCopied(_ id: String) {
        lastCopied = id
        copiedReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if self?.lastCopied == id { self?.lastCopied = nil } }
        }
        copiedReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: reset)
    }
}

// MARK: - Create QR Code

@MainActor
final class CodeMaker: CodeWindow {
    static let shared = CodeMaker("Create QR Code", placeKey: "qrCode.topLeft")

    @Published var text = ""

    func open(returningTo app: NSRunningApplication?) {
        KanifWindows.shared.show(prepare { CreateCode(model: self) }, returningTo: app)
    }

    func copyPicture(_ image: CGImage) {
        guard let png = QRCode.png(image) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
        flashCopied("picture")
    }

    func savePicture(_ image: CGImage) {
        guard let window, let png = QRCode.png(image) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "QR Code" + (QRCode.webLink(text)?.host().map { " \($0)" } ?? "") + ".png"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try png.write(to: url) } catch { NSAlert(error: error).runModal() }
        }
    }

    /// Edit › Paste, the field not being edited: the text copied takes its place.
    @objc(paste:) func pasteMenuAction(_ sender: Any?) {
        guard let copied = NSPasteboard.general.string(forType: .string) else {
            NSSound.beep()
            return
        }
        text = copied
    }

    /// Developer aid: `--qr create [text]`.
    func demo(_ text: String?) -> NSWindow {
        if let text { self.text = text }
        return prepare { CreateCode(model: self) }
    }
}

// MARK: - Read QR Code

@MainActor
final class CodeReader: CodeWindow {
    static let shared = CodeReader("Read QR Code", placeKey: "readCode.topLeft")

    /// What the codes of the last picture read say, and that picture.
    struct Found {
        let texts: [String]
        let picture: NSImage
    }

    @Published private(set) var found: Found?
    /// Which of them is on show.
    @Published private(set) var index = 0

    private var scanning = false

    /// The code on show.
    var text: String { found?.texts[index] ?? "" }

    /// The area around the code is chosen like for a capture, then the window says what it holds.
    /// Nothing found or Esc: back to what was there, this window as it was or the app in front.
    func scan(returningTo app: NSRunningApplication?) async {
        guard !scanning else { return }
        scanning = true
        defer { scanning = false }
        let wasShown = window?.isVisible == true
        window?.orderOut(nil) // out of the way of what's under it
        QRCode.getReady()
        try? await Task.sleep(for: .milliseconds(180))
        let shot = await ZoneSelector.shared.select(.readCode)
        if let shot {
            if let image = await Capture.picture(of: shot), await read(image) {
                show(returningTo: app)
                return
            }
            ToastHUD.shared.show("No QR code found in this area", symbol: "exclamationmark.circle")
        }
        if wasShown {
            show(returningTo: app)
        } else if let app, app != NSRunningApplication.current {
            app.activate()
        }
    }

    /// Scan again, in the window: the same question about the permission as from the panel.
    func scanAgain() async {
        guard hasPermission() else { return }
        await scan(returningTo: nil)
    }

    /// Set by AppDelegate (see Capture.hasPermission).
    var hasPermission: () -> Bool = { true }

    private func show(returningTo app: NSRunningApplication?) {
        KanifWindows.shared.show(prepare { FoundCode(model: self) }, returningTo: app)
    }

    override func windowWillClose(_ notification: Notification) {
        super.windowWillClose(notification)
        found = nil
    }

    /// The next code of the same picture.
    func showNext() {
        guard let found else { return }
        index = (index + 1) % found.texts.count
    }

    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flashCopied(text)
    }

    /// Whether the picture holds a code: then it takes the place of the one on show.
    private func read(_ image: CGImage) async -> Bool {
        let texts = await QRCode.read(image)
        guard !texts.isEmpty else { return false }
        index = 0
        found = Found(texts: texts, picture: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
        return true
    }

    // MARK: A picture, dropped on the window or pasted in it

    private func take(_ image: CGImage?) async {
        if let image, await read(image) { return }
        NSSound.beep()
        ToastHUD.shared.show(image == nil ? "Kanif can't read this image" : "No QR code found in this image", symbol: "exclamationmark.circle")
    }

    private func take(_ file: URL) async {
        let source = CGImageSourceCreateWithURL(file as CFURL, nil)
        await take(source.flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, [
                // Upright, and no larger than Vision needs.
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096,
            ] as CFDictionary)
        })
    }

    @objc(paste:) func pasteMenuAction(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let file = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first {
            Task { await take(file) }
        } else if let image = NSImage(pasteboard: pasteboard)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            Task { await take(image) }
        } else {
            NSSound.beep()
            ToastHUD.shared.show("No image in the clipboard", symbol: "exclamationmark.circle")
        }
    }

    func receive(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                guard let url = (object as? NSURL) as URL? else { return }
                Task { @MainActor in await self.take(url) }
            }
            return true
        }
        guard provider.canLoadObject(ofClass: NSImage.self) else { return false }
        _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
            let image = (object as? NSImage)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            Task { @MainActor in await self.take(image) }
        }
        return true
    }

    /// Developer aid: `--qr read <picture>`.
    func demo(_ picture: String) -> NSWindow {
        Task { await take(URL(fileURLWithPath: picture)) }
        return prepare { FoundCode(model: self) }
    }
}

// MARK: - Views

private struct CreateCode: View {
    @ObservedObject var model: CodeMaker
    @FocusState private var focused: Bool

    var body: some View {
        let image = QRCode.image(of: model.text)
        let tooLong = image == nil && !model.text.isEmpty
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KanifUI.softColor)
                    if let image {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .interpolation(.none)
                            .frame(width: 165, height: 165)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .onDrag {
                                guard let png = QRCode.png(image) else { return NSItemProvider() }
                                return NSItemProvider(item: png as NSData, typeIdentifier: UTType.png.identifier)
                            }
                            .accessibilityLabel("QR code")
                    } else {
                        VStack(spacing: KanifUI.Space.s) {
                            Image(systemName: tooLong ? "exclamationmark.triangle" : "qrcode").font(.system(size: KanifUI.Glyph.large, weight: .light))
                            Text(tooLong ? "Too long for a QR code" : "Type or paste a link below").font(.system(size: KanifUI.Size.body, weight: .medium))
                        }
                        .foregroundStyle(tooLong ? KanifUI.errorColor : KanifUI.secondaryColor)
                    }
                }
                .frame(height: 207)
                Text("URL or text").font(.system(size: KanifUI.Size.caption, weight: .medium)).foregroundStyle(KanifUI.secondaryColor)
                    .padding(.top, KanifUI.Space.m)
                    .padding(.bottom, KanifUI.Space.s)
                TextField("URL or text", text: $model.text, prompt: Text(""), axis: .vertical)
                    .textFieldStyle(.plain)
                    .placeholder("https://", shown: model.text.isEmpty)
                    .font(.system(size: KanifUI.Size.body))
                    .lineLimit(1...2)
                    .focused($focused)
                    .padding(.horizontal, KanifUI.Space.s)
                    .padding(.vertical, KanifUI.Space.xs)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(KanifUI.softColor))
                    .accessibilityLabel("URL or text")
            }
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.top, KanifUI.Space.margin)
            Spacer(minLength: 0)
            Footer {
                Text(image.map { "PNG  ·  \($0.width) px" } ?? "PNG")
            } trailing: {
                Button(model.lastCopied == "picture" ? "Copied" : "Copy") { if let image { model.copyPicture(image) } }
                    .buttonStyle(KanifButtonStyle(prominent: false, minWidth: 75))
                Button("Save…") { if let image { model.savePicture(image) } }
                    .buttonStyle(KanifButtonStyle(minWidth: 91))
            }
            .disabled(image == nil)
        }
        // Room for a text on two lines, down to the footer: the window doesn't move while typing.
        .frame(width: KanifUI.Width.code, height: 376)
        .kanifInk()
        .onAppear { focused = true }
    }
}

/// What the code says: the site in large and the whole address for a link, the text otherwise.
private struct FoundCode: View {
    @ObservedObject var model: CodeReader
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            if let found = model.found { content(found) }
        }
        .frame(width: KanifUI.Width.code)
        .kanifInk()
        .onDrop(of: [.fileURL, .image], isTargeted: $targeted) { model.receive($0) }
    }

    @ViewBuilder private func content(_ found: CodeReader.Found) -> some View {
        let text = model.text, count = found.texts.count
        let link = QRCode.webLink(text)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Image(nsImage: found.picture)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .padding(KanifUI.Space.s)
                .frame(maxWidth: .infinity)
                .frame(height: 149)
                .background(shape.fill(targeted ? KanifUI.blueColor.opacity(0.10) : KanifUI.softColor))
            HStack {
                Text(link == nil ? "Text" : "Web address").font(.system(size: KanifUI.Size.caption, weight: .medium)).foregroundStyle(KanifUI.secondaryColor)
                Spacer()
                if count > 1 {
                    Button("Code \(model.index + 1) of \(count)") { model.showNext() }
                        .buttonStyle(.plain)
                        .font(.system(size: KanifUI.Size.small, weight: .medium))
                        .foregroundStyle(KanifUI.accentColor)
                        .help("Show the next one")
                }
            }
            .padding(.top, KanifUI.Space.m)
            .padding(.bottom, KanifUI.Space.xs)
            if let link {
                Text(link.host() ?? "").font(.system(size: KanifUI.Size.display, weight: .semibold)).lineLimit(1).truncationMode(.head)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, KanifUI.Space.margin)
        .padding(.top, KanifUI.Space.margin)
        // The whole of it, however long: nothing hidden before opening. The window is as tall as it
        // needs; a very long text scrolls.
        CappedScroll(maxHeight: 160) {
            Text(text)
                .font(.system(size: KanifUI.Size.body))
                .foregroundStyle(link == nil ? KanifUI.inkColor : KanifUI.secondaryColor)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, KanifUI.Space.margin)
        }
        .padding(.top, KanifUI.Space.xxs)
        .padding(.bottom, KanifUI.Space.s)
        Footer {
            Button("Scan again") { Task { await model.scanAgain() } }.buttonStyle(KanifButtonStyle(prominent: false))
        } trailing: {
            Button(model.lastCopied == text ? "Copied" : link == nil ? "Copy Text" : "Copy URL") { model.copy() }
                .buttonStyle(KanifButtonStyle(minWidth: 92))
            if let link {
                Button("Open ↗") { NSWorkspace.shared.open(link) }
                    .buttonStyle(KanifButtonStyle(prominent: false, minWidth: 92))
                    .help("Open \(text) in the browser")
            }
        }
    }
}
