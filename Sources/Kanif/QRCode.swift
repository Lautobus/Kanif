import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers
import Vision

// QR codes: making one from a link or a text (Core Image), reading the ones in a picture or on the
// screen (Vision). Everything happens on the Mac. A link found in a code is shown in full and
// opens only when its button is clicked.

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

// MARK: - Window

/// The QR Code window. It belongs to Kanif, like the Color Picker: reading a code on the screen
/// uses Kanif's own selection and its one Screen Recording permission.
@MainActor
final class CodeWindow: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = CodeWindow()

    enum Page: String, CaseIterable {
        case create, read
        var title: String { rawValue.capitalized }
    }

    enum Reading {
        case idle
        /// The first reading takes a second or two: macOS gets its recognition ready.
        case looking
        case found([String], NSImage)
        case none
        /// The file isn't a picture macOS can read.
        case unreadable
    }

    @Published var page: Page = .create
    @Published var text = ""
    @Published private(set) var reading: Reading = .idle
    @Published private(set) var lastCopied: String?

    private var window: NSWindow?
    private var copiedReset: DispatchWorkItem?

    func open(_ page: Page, returningTo app: NSRunningApplication?) {
        let window = prepare(page)
        KanifWindows.shared.show(window, returningTo: app)
    }

    private func prepare(_ page: Page) -> NSWindow {
        self.page = page
        if let window { return window }
        let made = KanifWindows.make("QR Code", width: KanifUI.Width.code, content: CodeView(model: self))
        KanifWindows.place(made, "qrCode.topLeft")
        made.delegate = self
        window = made
        return made
    }

    func windowDidMove(_ notification: Notification) {
        if let window { KanifWindows.remember(window, "qrCode.topLeft") }
    }

    func windowWillClose(_ notification: Notification) {
        reading = .idle
        if let window { KanifWindows.shared.closed(window) }
    }

    // MARK: Create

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

    // MARK: Read

    func read(_ image: CGImage) async {
        page = .read
        reading = .looking
        let found = await QRCode.read(image)
        let size = NSSize(width: image.width, height: image.height)
        reading = found.isEmpty ? .none : .found(found, NSImage(cgImage: image, size: size))
    }

    func read(_ file: URL) async {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  // Upright, and no larger than Vision needs.
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 4096,
              ] as CFDictionary) else {
            page = .read
            reading = .unreadable
            return
        }
        await read(image)
    }

    func chooseFile() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in await self?.read(url) }
        }
    }

    /// The window steps aside, the area is chosen like for a capture, then the window says what it holds.
    func selectArea() async {
        guard CGPreflightScreenCaptureAccess() else {
            askForPermission()
            return
        }
        window?.orderOut(nil)
        try? await Task.sleep(for: .milliseconds(180))
        let shot = await ZoneSelector.shared.select(.readCode)
        if let image = shot?.image { await read(image) }
        if let window { KanifWindows.shared.show(window) }
    }

    /// Set by AppDelegate: the same question as for the captures (see Capture.hasPermission).
    var askForPermission: () -> Void = {}

    func startAgain() { reading = .idle }

    /// Edit › Paste: a picture to read, whichever page is open.
    @objc(paste:) func pasteMenuAction(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let file = (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first {
            Task { await read(file) }
        } else if let image = NSImage(pasteboard: pasteboard)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            Task { await read(image) }
        } else if page == .create, let copied = pasteboard.string(forType: .string) {
            text = copied
        } else {
            NSSound.beep()
            ToastHUD.shared.show("No picture in the clipboard", symbol: "exclamationmark.circle")
        }
    }

    func receive(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                guard let url = (object as? NSURL) as URL? else { return }
                Task { @MainActor in await CodeWindow.shared.read(url) }
            }
            return true
        }
        guard provider.canLoadObject(ofClass: NSImage.self) else { return false }
        _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
            guard let image = (object as? NSImage)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            Task { @MainActor in await CodeWindow.shared.read(image) }
        }
        return true
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        flashCopied(text)
    }

    private func flashCopied(_ id: String) {
        lastCopied = id
        copiedReset?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if self?.lastCopied == id { self?.lastCopied = nil } }
        }
        copiedReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: reset)
    }

    /// Developer aid: `--qr create [text]`, `--qr read [picture]`.
    func demo(_ page: String, _ value: String?) -> NSWindow {
        let window = prepare(Page(rawValue: page) ?? .create)
        if let value, self.page == .create { text = value }
        if let value, self.page == .read { Task { await read(URL(fileURLWithPath: value)) } }
        return window
    }
}

// MARK: - Views

private struct CodeView: View {
    @ObservedObject var model: CodeWindow
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            SegmentTabs(tabs: CodeWindow.Page.allCases, selection: model.page, title: \.title) { model.page = $0 }
                .padding(.horizontal, KanifUI.Space.margin)
                .padding(.top, KanifUI.Space.s)
                .padding(.bottom, KanifUI.Space.m)
            SameHeightPages(pages: CodeWindow.Page.allCases, showing: model.page) { page in
                switch page {
                case .create: CreateCode(model: model)
                case .read: ReadCode(model: model, targeted: targeted)
                }
            }
            // Room for Create with a text on two lines, down to its footer.
            .frame(height: 355, alignment: .top)
        }
        .frame(width: KanifUI.Width.code)
        .kanifInk()
        .onDrop(of: [.fileURL, .image], isTargeted: $targeted) { model.receive($0) }
    }
}

private struct CreateCode: View {
    @ObservedObject var model: CodeWindow
    @FocusState private var focused: Bool

    var body: some View {
        let image = QRCode.image(of: model.text)
        let tooLong = image == nil && !model.text.isEmpty
        VStack(spacing: 0) {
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
        .onAppear { focused = model.page == .create }
    }
}

private struct ReadCode: View {
    @ObservedObject var model: CodeWindow
    let targeted: Bool

    var body: some View {
        VStack(spacing: 0) {
            switch model.reading {
            case .found(let texts, let image): FoundCode(model: model, texts: texts, image: image, targeted: targeted)
            case .idle:
                zone(symbol: "qrcode.viewfinder", title: "Drop an image here", message: "Or paste an image with ⌘V", tint: KanifUI.accentColor)
            case .looking:
                zone(symbol: "qrcode.viewfinder", title: "Reading the image…", message: " ", tint: KanifUI.secondaryColor)
            case .none:
                zone(symbol: "exclamationmark.triangle", title: "No QR code found",
                     message: "Include the whole code and its border.", tint: KanifUI.errorColor)
            case .unreadable:
                zone(symbol: "exclamationmark.triangle", title: "Not an image Kanif can read",
                     message: "PNG, JPEG, HEIC or a screenshot.", tint: KanifUI.errorColor)
            }
        }
    }

    private func zone(symbol: String, title: String, message: String, tint: Color) -> some View {
        VStack(spacing: 0) {
            DropZone(symbol: symbol, title: title, message: message, targeted: targeted, height: 219, tint: tint) { EmptyView() }
            HStack(spacing: KanifUI.Space.s) {
                Button { model.chooseFile() } label: { Text("Choose Image…").frame(maxWidth: .infinity) }
                    .buttonStyle(KanifButtonStyle(prominent: false))
                Button { Task { await model.selectArea() } } label: { Text("Select Area…").frame(maxWidth: .infinity) }
                    .buttonStyle(KanifButtonStyle())
            }
            .padding(.top, KanifUI.Space.xl)
            Text("PNG, JPEG, HEIC or a screenshot").font(.system(size: KanifUI.Size.secondary)).foregroundStyle(KanifUI.secondaryColor).padding(.top, KanifUI.Space.xl)
        }
        .padding(.horizontal, KanifUI.Space.margin)
    }
}

/// What the code says: the site in large and the whole address for a link, the text otherwise.
private struct FoundCode: View {
    @ObservedObject var model: CodeWindow
    let texts: [String]
    let image: NSImage
    let targeted: Bool
    @State private var index = 0

    private var text: String { texts[min(index, texts.count - 1)] }

    var body: some View {
        let link = QRCode.webLink(text)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Image(nsImage: image)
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
                    if texts.count > 1 {
                        Button("Code \(index + 1) of \(texts.count)") { index = (index + 1) % texts.count }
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
                // The whole of it, however long: nothing hidden before opening.
                ScrollView {
                    Text(text)
                        .font(.system(size: KanifUI.Size.body))
                        .foregroundStyle(link == nil ? KanifUI.inkColor : KanifUI.secondaryColor)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
                .padding(.top, KanifUI.Space.xxs)
            }
            .padding(.horizontal, KanifUI.Space.margin)
            Footer {
                Button("Scan again") { model.startAgain() }.buttonStyle(KanifButtonStyle(prominent: false))
            } trailing: {
                Button(model.lastCopied == text ? "Copied" : link == nil ? "Copy Text" : "Copy URL") { model.copy(text) }
                    .buttonStyle(KanifButtonStyle(minWidth: 92))
                if let link {
                    Button("Open ↗") { NSWorkspace.shared.open(link) }
                        .buttonStyle(KanifButtonStyle(prominent: false, minWidth: 92))
                        .help("Open \(text) in the browser")
                }
            }
        }
    }
}
