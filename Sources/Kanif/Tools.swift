import SwiftUI

/// The groups of the panel's list, in order, a hairline between them.
enum ToolGroup: Int, CaseIterable, Hashable {
    case capture, pick, media, code, system

    /// Only the captures have a title: it says what can be done with each of the three targets,
    /// which their names don't. The other names say it all.
    var title: String? { self == .capture ? "Copy, Save & Record" : nil }
}

struct Tool: Identifiable {
    let id: String
    /// As the panel's list says it. An ellipsis: there is something to choose next.
    let name: String
    /// In the settings.
    let shortName: String
    let symbol: PanelSymbol
    let group: ToolGroup
    let help: String
    /// For on/off tools: the switch at the end of the row.
    var isOn: (@MainActor (ToolboxModel) -> Bool)? = nil
    /// For a row that opens a menu of tools rather than running one.
    var choices: [Choice] = []
    var run: @MainActor (ToolboxModel) async -> Void = { _ in }

    struct Choice {
        let name: String
        let symbol: String
        let run: @MainActor (ToolboxModel) -> Void
    }
}

/// Every tool in the panel. To add a tool, add an entry here; its code goes in Capture.swift,
/// SystemTools.swift or a new file. Tools show in this order, grouped (ToolGroup). Ids never
/// change: the settings store them.
enum ToolCatalog {
    static let all: [Tool] = [
        // MARK: Copy, Save & Record: what to take first, what to do with it next (see CaptureResult)
        Tool(id: "zone", name: "Select Area…", shortName: "Area", symbol: .area, group: .capture,
             help: "Drag across an area, or click one corner then the other (the loupe helps you aim), and adjust it with the handles. Then copy, save or record it.",
             run: { m in await Capture.area(m) }),
        Tool(id: "window", name: "Select Window…", shortName: "Window", symbol: .window, group: .capture,
             help: "Click a window, then copy, save or record it. Esc to cancel.",
             run: { m in await Capture.window(m) }),
        Tool(id: "screen", name: "Entire Screen…", shortName: "Entire Screen", symbol: .screen, group: .capture,
             help: "Copy, save or record the whole screen under the pointer.",
             run: { m in await Capture.screen(m) }),
        Tool(id: "scroll-capture", name: "Scrolling Capture…", shortName: "Scrolling Capture", symbol: .scroll, group: .capture,
             help: "Click a window where it scrolls (only that part lights up when its app tells Kanif): Kanif scrolls it to the end, makes one tall picture and puts it back where it was. Return stops there, Esc cancels. Needs the Accessibility permission to scroll by itself.",
             run: { m in await ScrollCapture.run(m) }),

        // MARK: Pick
        Tool(id: "color-picker", name: "Pick Color", shortName: "Pick Color", symbol: .system("eyedropper"), group: .pick,
             help: "Click any pixel on the screen (the loupe helps you aim): its color is copied, and the Color Picker shows it in every format, with its shades, harmonies and contrast.",
             run: { m in await Capture.pickColor(m) }),
        Tool(id: "text-zone", name: "Extract Text", shortName: "Extract Text", symbol: .system("text.viewfinder"), group: .pick,
             help: "Select an area, adjust it, then click inside: the text it contains is copied to the clipboard (recognized by macOS, offline).",
             run: { m in await Capture.textFromZone(m) }),

        // MARK: Media
        Tool(id: "download-video", name: "Download Video", shortName: "Download Video",
             symbol: .system("square.and.arrow.down"), group: .media,
             help: "Downloads the video of a web page from its link (copied, pasted or dropped).",
             run: { m in
                 m.closePanel()
                 ToolApps.launch("download-video", from: m)
             }),
        Tool(id: "convert-media", name: "Convert Media…", shortName: "Convert Media", symbol: .system("film"), group: .media,
             help: "Videos to MP4 or ProRes, images to JPEG, PNG, HEIC or TIFF, keeping or reducing the size.",
             choices: [
                 Tool.Choice(name: "Convert Video…", symbol: "film") { m in
                     m.closePanel()
                     ToolApps.launch("convert-video", from: m)
                 },
                 Tool.Choice(name: "Convert Image…", symbol: "photo") { m in
                     m.closePanel()
                     ToolApps.launch("convert-image", from: m)
                 },
             ]),

        // MARK: QR codes
        Tool(id: "qr-create", name: "Create QR Code…", shortName: "Create QR Code", symbol: .system("qrcode"), group: .code,
             help: "Makes the QR code of a link or a text, to copy or save as a picture.",
             run: { m in
                 m.closePanel()
                 CodeWindow.shared.open(.create, returningTo: m.previousApp)
             }),
        Tool(id: "qr-read", name: "Read QR Code…", shortName: "Read QR Code", symbol: .system("viewfinder"), group: .code,
             help: "Says what a QR code holds: one on the screen, or in a picture you drop, paste or choose. Nothing opens by itself.",
             run: { m in
                 m.closePanel()
                 CodeWindow.shared.open(.read, returningTo: m.previousApp)
             }),

        // MARK: System
        Tool(id: "awake", name: "Stay Awake", shortName: "Stay Awake", symbol: .system("moon"), group: .system,
             help: "Keeps the Mac and the display awake until you turn it off.",
             isOn: { m in m.keepAwake },
             run: { m in m.keepAwake = SystemTools.setKeepAwake(!m.keepAwake) }),
        Tool(id: "hidden", name: "Hidden Files", shortName: "Hidden Files", symbol: .system("eye"), group: .system,
             help: "Shows or hides hidden files in the Finder.",
             isOn: { m in m.hiddenFilesVisible },
             run: { m in m.hiddenFilesVisible = await SystemTools.setHiddenFiles(!m.hiddenFilesVisible) }),
        Tool(id: "sleep", name: "Sleep Display", shortName: "Sleep Display", symbol: .system("moon.zzz"), group: .system,
             help: "Turns the display off right away.",
             run: { m in
                 m.closePanel()
                 try? await Task.sleep(for: .milliseconds(400))
                 await SystemTools.sleepDisplay()
             }),
    ]

    /// Further down the list until the settings say otherwise.
    static let secondaryByDefault: Set<String> = ["scroll-capture", "hidden", "sleep"]

    /// The tools further down the list on the first launch after Kanif 2.5, which could hide its
    /// eighteen tools one by one: a tool hidden there goes down. Where several became one, only
    /// if they were all hidden.
    static func secondary(hiddenBefore hidden: Set<String>) -> Set<String> {
        let before: [String: Set<String>] = [
            "zone": ["zone", "clip", "video-zone"],
            "window": ["window", "clip-window", "video-window"],
            "screen": ["screen", "clip-screen", "video-screen"],
            "convert-media": ["convert-video", "convert-image"],
            "color-picker": ["color-picker"],
            "text-zone": ["text-zone"],
            "download-video": ["download-video"],
            "awake": ["awake"],
        ]
        return secondaryByDefault.union(before.filter { $0.value.isSubset(of: hidden) }.keys)
    }
}

// MARK: - Pictograms of the list

/// One colour, thin strokes, the same weight everywhere; no tile behind. The three targets and
/// the scrolling one are drawn here; the others are macOS's own symbols (fine in an app's
/// interface, never in an app icon: the Dock icons have their own drawings, see ToolTiles).
enum PanelSymbol {
    case area, window, screen, scroll
    case system(String)
}

struct PanelPictogram: View {
    let symbol: PanelSymbol

    var body: some View {
        switch symbol {
        case .system(let name):
            Image(systemName: name).font(.system(size: 16, weight: .light))
        case .area:
            TargetShape(symbol: .area)
                .stroke(style: StrokeStyle(lineWidth: 1.45, lineCap: .round, dash: [2, 2.4]))
                .frame(width: 17, height: 16)
        default:
            TargetShape(symbol: symbol)
                .stroke(style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round))
                .frame(width: 17, height: 17)
        }
    }
}

/// The outlines, in points from the top left of a 17-point square (16 high for the area).
private struct TargetShape: Shape {
    let symbol: PanelSymbol

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func line(_ a: CGPoint, _ b: CGPoint) {
            path.move(to: CGPoint(x: rect.minX + a.x, y: rect.minY + a.y))
            path.addLine(to: CGPoint(x: rect.minX + b.x, y: rect.minY + b.y))
        }
        func box(_ y: CGFloat, _ height: CGFloat) {
            path.addRoundedRect(in: CGRect(x: rect.minX, y: rect.minY + y, width: 17, height: height), cornerSize: CGSize(width: 2, height: 2))
        }
        switch symbol {
        case .area:
            box(0, 16)
        case .window:
            box(2.5, 12)
            line(CGPoint(x: 0, y: 6.5), CGPoint(x: 17, y: 6.5))
        case .screen:
            box(0.5, 12)
            line(CGPoint(x: 8.5, y: 12.5), CGPoint(x: 8.5, y: 16.5))
            line(CGPoint(x: 4, y: 16.5), CGPoint(x: 13, y: 16.5))
        case .scroll:
            // A window open at the bottom, and the arrow going on down.
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + 10))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + 2.5))
            path.addQuadCurve(to: CGPoint(x: rect.minX + 2, y: rect.minY + 0.5), control: CGPoint(x: rect.minX, y: rect.minY + 0.5))
            path.addLine(to: CGPoint(x: rect.minX + 15, y: rect.minY + 0.5))
            path.addQuadCurve(to: CGPoint(x: rect.minX + 17, y: rect.minY + 2.5), control: CGPoint(x: rect.minX + 17, y: rect.minY + 0.5))
            path.addLine(to: CGPoint(x: rect.minX + 17, y: rect.minY + 10))
            line(CGPoint(x: 0, y: 4.5), CGPoint(x: 17, y: 4.5))
            line(CGPoint(x: 8.5, y: 8), CGPoint(x: 8.5, y: 16.5))
            line(CGPoint(x: 5.2, y: 13.2), CGPoint(x: 8.5, y: 16.5))
            line(CGPoint(x: 11.8, y: 13.2), CGPoint(x: 8.5, y: 16.5))
        case .system:
            break
        }
        return path
    }
}
