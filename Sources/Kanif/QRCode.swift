import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers
import os
import Vision

// QR Code…, one tool and one window with two tabs. Read: the area around a code on the screen, or
// an image (Vision), one code per reading, what it says copied; Create: a link or a text (Core
// Image), as a picture or a drawing. Everything happens on the Mac. A link found in a code is shown
// in full and opens only when its button is clicked.

/// What QR Code's Create gives: a picture, or a drawing sharp at any size.
enum QRFormat: String, CaseIterable {
    case png, svg

    var title: String { rawValue.uppercased() }
    var type: UTType { self == .png ? .png : .svg }
}

enum QRCode {
    /// The code's modules, one pixel each, with the one module of white Core Image leaves around
    /// them; nil when the text is empty or too long for a QR code.
    private static func modules(of text: String) -> CGImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage else { return nil }
        return CIContext().createCGImage(code, from: code.extent)
    }

    /// The modules and the margin scanners need: four modules, Core Image's one and three more.
    private static func side(of modules: CGImage) -> Int { modules.width + 6 }

    /// The code's picture, `side` pixels square: black on white, whole pixels a module, centred in
    /// at least the white border scanners need. nil when the text is empty or too long for a QR code.
    static func image(of text: String, side: Int = 990) -> CGImage? {
        guard let modules = modules(of: text) else { return nil }
        let count = self.side(of: modules)
        // The same number of pixels for every module, as many as fit; what is left widens the margin.
        let pixels = max(side / count, 2)
        let full = max(pixels * count, side)
        let inset = (full - modules.width * pixels) / 2
        guard let context = CGContext(data: nil, width: full, height: full, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: full, height: full))
        context.interpolationQuality = .none
        context.draw(modules, in: CGRect(x: inset, y: inset, width: modules.width * pixels, height: modules.height * pixels))
        return context.makeImage()
    }

    /// The code as an SVG drawing, sharp at any size: a white square, the code's modules as one black
    /// path, four modules of margin, 10 px a module by default. nil when the text is empty or too long.
    static func svg(of text: String) -> String? {
        guard let modules = modules(of: text) else { return nil }
        let width = modules.width, height = modules.height, count = side(of: modules)
        // Gray, one byte a module, the top row first.
        var gray = [UInt8](repeating: 255, count: width * height)
        guard let context = CGContext(data: &gray, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(modules, in: CGRect(x: 0, y: 0, width: width, height: height))
        // One rectangle per run of dark modules on a row, placed past the margin.
        var path = ""
        for y in 0..<height {
            var x = 0
            while x < width {
                guard gray[y * width + x] < 128 else { x += 1; continue }
                let start = x
                while x < width, gray[y * width + x] < 128 { x += 1 }
                path += "M\(start + 3) \(y + 3)h\(x - start)v1h-\(x - start)z"
            }
        }
        return ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \##(count) \##(count)" width="\##(count * 10)" height="\##(count * 10)" shape-rendering="crispEdges">"##
            + ##"<rect width="\##(count)" height="\##(count)" fill="#FFFFFF"/><path fill="#000000" d="\##(path)"/></svg>"##
    }

    /// The first reading after Kanif starts takes a second or two: macOS gets its recognition ready.
    /// Asked while the area is being chosen, it is ready by the time there is something to read.
    static func getReady() {
        guard let blank = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage() else { return }
        Task { _ = await read(blank) }
    }

    /// What the QR code of a picture says: the largest one when there are several (one selects the
    /// other alone to read it). nil when there is none, or when Vision fails (then written in the log).
    static func read(_ image: CGImage) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectBarcodesRequest()
                request.symbologies = [.qr, .microQR]
                do {
                    try VNImageRequestHandler(cgImage: image).perform([request])
                } catch {
                    log.error("Vision couldn't read a picture: \(error.localizedDescription, privacy: .public)")
                }
                let largest = (request.results ?? [])
                    .filter { $0.payloadStringValue?.isEmpty == false }
                    .max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
                continuation.resume(returning: largest?.payloadStringValue)
            }
        }
    }

    private static let log = Logger(subsystem: "com.lautobus.kanif", category: "qr")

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


// MARK: - The window

/// The two tabs of QR Code, which are also the value of its row in the panel: what a click there does.
enum QRTab: String, CaseIterable {
    case read, create

    var title: String { rawValue.capitalized }
}

/// QR Code, one of Kanif's own windows, like the Color Picker and the Media tools: reading a code
/// on the screen uses Kanif's own selection and its one Screen Recording permission. Two tabs, read
/// the same way from top to bottom: what comes in, the picture, what it says, what to do with it.
@MainActor
final class QRCodeWindow: KanifWindowOwner {
    static let shared = QRCodeWindow()

    private static let tabKey = "qrCode.tab"
    private static let formatKey = "qrCode.format"

    /// The tab on show; the value of the tool's row in the panel.
    @Published var tab: QRTab {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: Self.tabKey) }
    }

    // Create
    @Published var text = ""
    @Published var format: QRFormat {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: Self.formatKey) }
    }

    // Read
    /// What the last picture read says, and that picture. Forgotten when the window closes: a code
    /// may hold a Wi-Fi password.
    struct Found {
        let text: String
        let picture: NSImage
    }
    @Published private(set) var found: Found?
    private var reading = false
    /// Set by AppDelegate (see Capture.hasPermission).
    var hasPermission: () -> Bool = { true }

    private init() {
        tab = UserDefaults.standard.string(forKey: Self.tabKey).flatMap(QRTab.init(rawValue:)) ?? .read
        format = UserDefaults.standard.string(forKey: Self.formatKey).flatMap(QRFormat.init(rawValue:)) ?? .png
        super.init(title: "QR Code", width: KanifUI.Width.code, placeKey: "qrCode.topLeft")
    }

    override func windowContent() -> AnyView { AnyView(QRCodeView(model: self)) }

    func show(_ tab: QRTab, returningTo app: NSRunningApplication? = nil) {
        self.tab = tab
        KanifWindows.shared.show(prepareWindow(), returningTo: app)
    }

    override func windowWillClose(_ notification: Notification) {
        super.windowWillClose(notification)
        found = nil
    }

    // MARK: Read

    /// The area around a code, chosen on the frozen screen, or an image opened from there (Open
    /// Image…); then the window says what the code holds. Nothing found, or Esc: back to what was
    /// there, this window as it was or the app in front.
    func readScreen(returningTo app: NSRunningApplication?) async {
        guard !reading else { return }
        reading = true
        defer { reading = false }
        let wasShown = window?.isVisible == true
        window?.orderOut(nil) // out of the way of what's under it
        QRCode.getReady()
        try? await Task.sleep(for: KanifUI.clearOfScreen)
        if let (picked, place) = await Capture.pictureToRead(.readCode), await read(picked, place: place) {
            show(.read, returningTo: app)
            return
        }
        if wasShown {
            show(tab, returningTo: app)
        } else if let app, app != NSRunningApplication.current {
            app.activate()
        }
    }

    /// Read on Screen… and the empty zone: the same question about the permission as from the panel.
    func readScreenFromWindow() {
        guard hasPermission() else { return }
        Task { await readScreen(returningTo: nil) }
    }

    /// Open Image… in the window.
    func openImage() {
        Task {
            guard let picked = await ImageFile.choose(for: window) else { return }
            await read(picked, place: "image")
        }
    }

    /// Whether the picture holds a code: then it takes the place of the one on show, on the Read
    /// tab, and what it says is copied, as Pick Color and Extract Text copy what they find.
    @discardableResult func read(_ picked: ImageFile.Picked, place: String) async -> Bool {
        guard case .image(let image) = picked else {
            NSSound.beep()
            ToastHUD.shared.failed("Kanif can't read this \(place)")
            return false
        }
        guard let text = await QRCode.read(image) else {
            ToastHUD.shared.failed("No QR code found in this \(place)")
            return false
        }
        found = Found(text: text, picture: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)))
        tab = .read
        copyFound()
        return true
    }

    func copyFound() {
        guard let found else { return }
        Clipboard.copy(found.text)
        flashCopied(found.text)
    }

    // MARK: Create

    /// The value of the format, beside Copy and Save…, which follow it.
    var formatText: String { format == .png ? "PNG · 990 px" : format.title }

    func formatLines() -> [MenuLine] {
        QRFormat.allCases.map { option in .choice(option.title, chosen: format == option) { self.format = option } }
    }

    func copyCode(_ image: CGImage) {
        if format == .svg, let svg = QRCode.svg(of: text) {
            Clipboard.copySVG(svg, fallback: image)
        } else {
            Clipboard.copy(image, scale: 1)
        }
        flashCopied("code")
    }

    /// The code as a file of the format chosen: Save… and a drag.
    func codeData(_ image: CGImage) -> Data? {
        format == .svg ? QRCode.svg(of: text).map { Data($0.utf8) } : Clipboard.png(image, scale: 1)
    }

    var fileName: String { "QR Code" + (QRCode.webLink(text)?.host().map { " \($0)" } ?? "") }

    func saveCode(_ image: CGImage) {
        guard let window, let data = codeData(image) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.type]
        panel.nameFieldStringValue = fileName + "." + format.rawValue
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do { try data.write(to: url) } catch { NSAlert(error: error).runModal() }
        }
    }

    // MARK: Paste and drop

    /// Edit › Paste (⌘V), the field not being edited: on Read, a picture or an image file copied;
    /// on Create, the text copied takes the field's place.
    @objc(paste:) func pasteMenuAction(_ sender: Any?) {
        switch tab {
        case .read:
            guard let picked = ImageFile.fromPasteboard(Clipboard.board) else {
                NSSound.beep()
                ToastHUD.shared.failed("No image in the clipboard")
                return
            }
            Task { await read(picked, place: "image") }
        case .create:
            guard let copied = Clipboard.board.string(forType: .string) else {
                NSSound.beep()
                return
            }
            text = copied
        }
    }

    /// What a tab takes when something is dropped on the window.
    var dropTypes: [UTType] { tab == .read ? [.fileURL, .image] : [.url, .text] }

    func receive(_ providers: [NSItemProvider]) -> Bool {
        switch tab {
        case .read:
            return ImageFile.receive(providers) { [weak self] picked in
                Task { await self?.read(picked, place: "image") }
            }
        case .create:
            // A file is not a link to share: its path would make the code.
            guard let provider = providers.first, !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else {
                return false
            }
            if provider.canLoadObject(ofClass: NSURL.self) {
                _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                    guard let link = (object as? NSURL)?.absoluteString else { return }
                    Task { @MainActor in self.text = link }
                }
                return true
            }
            guard provider.canLoadObject(ofClass: NSString.self) else { return false }
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let dropped = object as? String else { return }
                Task { @MainActor in self.text = dropped }
            }
            return true
        }
    }

    /// Developer aid: `--qr read <picture>`, `--qr read` (empty), `--qr create [text]`, with
    /// `--qr-format svg`.
    func demo(_ tab: QRTab, _ given: String?) -> NSWindow {
        self.tab = tab
        if let format = DeveloperAids.value(after: "--qr-format").flatMap(QRFormat.init(rawValue:)) { self.format = format }
        switch tab {
        case .read:
            if let given {
                let picked = ImageFile.load(URL(fileURLWithPath: given)).map(ImageFile.Picked.image) ?? .unreadable
                Task { await read(picked, place: "image") }
            }
        case .create:
            if let given { text = given }
        }
        return prepareWindow()
    }
}

// MARK: - Views

/// The window: its tabs and what comes in at the top (as the Media tools' head), then the page.
private struct QRCodeView: View {
    @ObservedObject var model: QRCodeWindow
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            HeadStrip(lineBelow: false) {
                VStack(alignment: .leading, spacing: KanifUI.Space.m) {
                    SegmentTabs(tabs: QRTab.allCases, selection: model.tab, title: \.title) { model.tab = $0 }
                    switch model.tab {
                    case .read: ReadHead(model: model)
                    case .create: CreateHead(model: model)
                    }
                }
            }
            switch model.tab {
            case .read: ReadPage(model: model, targeted: targeted)
            case .create: CreatePage(model: model, targeted: targeted)
            }
        }
        .frame(width: KanifUI.Width.code)
        .background(KanifUI.bodyColor)
        .kanifInk()
        .onDrop(of: model.dropTypes, isTargeted: $targeted) { model.receive($0) }
    }
}

/// The zone of the picture, the same height in both tabs.
private enum Stage {
    static let height: CGFloat = 186
    static let code: CGFloat = 150
}

private struct ReadHead: View {
    @ObservedObject var model: QRCodeWindow

    var body: some View {
        HStack(spacing: KanifUI.Space.s) {
            Button("Read on Screen…") { model.readScreenFromWindow() }
                .buttonStyle(KanifButtonStyle(prominent: false))
                .help("Select the area around a code on the screen")
            Button("Open Image…") { model.openImage() }
                .buttonStyle(KanifButtonStyle(prominent: false))
                .help("Read the code of an image file (or drop one on the window)")
            Spacer(minLength: 0)
        }
    }
}

/// What the code says: the site in large and the whole address for a link, the whole text otherwise.
private struct ReadPage: View {
    @ObservedObject var model: QRCodeWindow
    let targeted: Bool

    var body: some View {
        if let found = model.found {
            let link = QRCode.webLink(found.text)
            VStack(alignment: .leading, spacing: 0) {
                Image(nsImage: found.picture)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(KanifUI.Space.s)
                    .frame(maxWidth: .infinity)
                    .frame(height: Stage.height)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KanifUI.softColor))
                    .dropHighlight(targeted, inset: 0)
                Text(link == nil ? "Text" : "Link")
                    .font(.system(size: KanifUI.Size.caption, weight: .medium))
                    .foregroundStyle(KanifUI.secondaryColor)
                    .padding(.top, KanifUI.Space.m)
                    .padding(.bottom, KanifUI.Space.xs)
                if let link {
                    Text(link.host() ?? "")
                        .font(.system(size: KanifUI.Size.display, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.head)
                        .textSelection(.enabled)
                }
            }
            .padding(.horizontal, KanifUI.Space.margin)
            // The whole of it, however long: nothing hidden before opening. A very long text scrolls.
            CappedScroll(maxHeight: 160) {
                Text(found.text)
                    .font(.system(size: KanifUI.Size.body))
                    .foregroundStyle(link == nil ? KanifUI.inkColor : KanifUI.secondaryColor)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, KanifUI.Space.margin)
            }
            .padding(.top, KanifUI.Space.xxs)
            Footer {
                CopyButton(title: link == nil ? "Copy Text" : "Copy Link", copied: model.lastCopied == found.text) { model.copyFound() }
                if let link {
                    Button("Open ↗") { NSWorkspace.shared.open(link) }
                        .buttonStyle(KanifButtonStyle(prominent: false, minWidth: 92))
                        .help("Open \(found.text) in the browser")
                }
            }
        } else {
            // Nothing read yet: a click reads the screen, as the button does.
            Button { model.readScreenFromWindow() } label: {
                DropZone(symbol: "qrcode.viewfinder", title: "Read a QR code", message: "Click here to read the screen, or drop an image.",
                         targeted: targeted, height: Stage.height) { EmptyView() }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.bottom, KanifUI.Space.l)
        }
    }
}

private struct CreateHead: View {
    @ObservedObject var model: QRCodeWindow
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: KanifUI.Space.s) {
            Text("Link or text")
                .font(.system(size: KanifUI.Size.caption, weight: .medium))
                .foregroundStyle(KanifUI.secondaryColor)
            // Room for two lines from the start: the window doesn't move while typing.
            TextField("Link or text", text: $model.text, prompt: Text(""), axis: .vertical)
                .textFieldStyle(.plain)
                .placeholder("https://", shown: model.text.isEmpty)
                .font(.system(size: KanifUI.Size.body))
                .lineLimit(2, reservesSpace: true)
                .focused($focused)
                .padding(.horizontal, KanifUI.Space.s)
                .padding(.vertical, KanifUI.Space.xs)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(KanifUI.softColor))
                .accessibilityLabel("Link or text")
        }
        .onAppear { focused = true }
    }
}

/// The code, and what to do with it in the format chosen.
private struct CreatePage: View {
    @ObservedObject var model: QRCodeWindow
    let targeted: Bool

    var body: some View {
        let image = QRCode.image(of: model.text)
        VStack(spacing: 0) {
            Group {
                if let image {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KanifUI.softColor)
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .interpolation(.none)
                            .frame(width: Stage.code, height: Stage.code)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .onDrag {
                                let provider = NSItemProvider()
                                if let data = model.codeData(image) {
                                    provider.registerDataRepresentation(forTypeIdentifier: model.format.type.identifier, visibility: .all) { done in
                                        done(data, nil)
                                        return nil
                                    }
                                    provider.suggestedName = model.fileName
                                }
                                return provider
                            }
                            .accessibilityLabel("QR code")
                    }
                    .frame(height: Stage.height)
                    .dropHighlight(targeted, inset: 0)
                } else if model.text.isEmpty {
                    DropZone(symbol: "qrcode", title: "Type, paste or drop a link", message: "or any text.",
                             targeted: targeted, height: Stage.height) { EmptyView() }
                } else {
                    DropZone(symbol: "exclamationmark.triangle", title: "Too long for a QR code", message: "Shorten the link or the text.",
                             targeted: targeted, height: Stage.height, tint: KanifUI.errorColor) { EmptyView() }
                }
            }
            .padding(.horizontal, KanifUI.Space.margin)
            Footer {
                MenuValue(label: "Format", text: model.formatText, size: KanifUI.Size.secondary, edge: .leading,
                          help: "Copy and Save… make this") { model.formatLines() }
                    .fixedSize()
            } trailing: {
                Group {
                    CopyButton(title: "Copy", copied: model.lastCopied == "code", prominent: false) { if let image { model.copyCode(image) } }
                    Button("Save…") { if let image { model.saveCode(image) } }
                        .buttonStyle(KanifButtonStyle(minWidth: 91))
                }
                .disabled(image == nil)
            }
        }
    }
}
