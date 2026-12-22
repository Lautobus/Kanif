import SwiftUI

/// The groups of the panel's list, in order, a hairline between them. No group has a title:
/// the names say it all, and what to do with a capture is asked by the bar after choosing it.
enum ToolGroup: Int, CaseIterable, Hashable {
    case capture, pick, media, system
}

struct Tool: Identifiable {
    let id: String
    /// As the panel's list says it, whatever its settings. An ellipsis: the tool does several things,
    /// as Copy, Save or Record for a capture.
    let name: String
    /// In the settings.
    let shortName: String
    let symbol: PanelSymbol
    let group: ToolGroup
    let help: String
    /// For on/off tools: the switch at the end of the row.
    var isOn: (@MainActor (ToolboxModel) -> Bool)? = nil
    /// What it is set to, at the end of its row, a click on which opens its menu: the setting is there
    /// and nowhere else.
    var value: ToolValue? = nil
    var run: @MainActor (ToolboxModel) async -> Void = { _ in }

    /// The value to show now: always, but for an on/off tool only while it is on.
    @MainActor func shownValue(in model: ToolboxModel) -> ToolValue? { isOn?(model) ?? true ? value : nil }
}

/// The value of a tool, in its row.
struct ToolValue {
    let label: String
    /// It counts down: written again every second.
    var counts = false
    let text: @MainActor (ToolboxModel, Date) -> String
    /// In full, for its tooltip and VoiceOver.
    let help: @MainActor (ToolboxModel) -> String
    let lines: @MainActor (ToolboxModel, Tool) -> [MenuLine]

    /// What a capture does once its target is chosen: ask with the bar, or go straight to one result.
    /// Choosing one in the menu takes the capture at once, and keeps it for the next ones.
    static func result(of target: CaptureTarget) -> ToolValue {
        ToolValue(label: "\(target.name), after selecting", text: { m, _ in (m.afterSelecting[target] ?? .ask).short },
                  help: { m in
                      let after = m.afterSelecting[target] ?? .ask
                      return (after == .ask ? "Asks what to do once selected." : "\(after.title), straight after selecting.") + " Click to capture another way."
                  }, lines: { m, tool in
                      target.choices.map { after in
                          .choice(after.title, chosen: (m.afterSelecting[target] ?? .ask) == after) {
                              m.setAfterSelecting(target, after)
                              m.run(tool)
                          }
                      }
                  })
    }

    /// The value of a row that opens its tool on one of its window's tabs (RowTab): its menu lists
    /// the tabs; choosing one keeps it and runs the tool at once, on that tab.
    static func tab<Tab>(_ setting: RowTab<Tab>, label: String, title: @escaping (Tab) -> String,
                         help: @escaping (Tab) -> String) -> ToolValue {
        ToolValue(label: label, text: { _, _ in title(setting.current) }, help: { _ in help(setting.current) },
                  lines: { m, row in
                      Tab.allCases.map { tab in
                          .choice(title(tab), chosen: setting.current == tab) {
                              setting.current = tab
                              m.run(row)
                          }
                      }
                  })
    }

    /// What a click on QR Code… does: Read reads a code on the screen at once, Create opens the
    /// window on Create.
    static let qrTab = tab(QRCodeWindow.row, label: "QR Code, a click", title: \.title) {
        $0 == .read ? "A click reads a code on the screen. Click to create one." : "A click opens Create. Click to read a code."
    }

    /// What a click on Colors… does: Pick copies a color taken on the screen, Studio opens the Studio.
    static let colorsAction = tab(ColorWindow.row, label: "Colors, a click", title: \.title) {
        $0 == .pick ? "A click takes a color on the screen and copies it. Click to open the Studio."
            : "A click opens the Studio. Click to pick a color and copy it."
    }

    /// The tab a Media tool opens on.
    static func mediaTab(of tool: MediaTool) -> ToolValue {
        tab(tool.row, label: "\(tool.name), opens on", title: \.title) { "Opens on its \($0.title) tab. Click to open another." }
    }
}

/// A row's value that picks one of its tool's tabs (Colors…, QR Code…, Download and Convert
/// Media…): a setting of its own, kept between launches, changed only from the row's menu. The tool's
/// window has its own tab, to look around, which never changes it (one place per decision); from the
/// panel, the tool opens on the tab its row says.
struct RowTab<Tab: RawRepresentable & CaseIterable & Equatable> where Tab.RawValue == String {
    let key: String
    let fallback: Tab

    var current: Tab {
        get { UserDefaults.standard.string(forKey: key).flatMap(Tab.init(rawValue:)) ?? fallback }
        nonmutating set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}

/// Every tool in the panel. To add a tool, add an entry here; its code goes in Capture.swift,
/// SystemTools.swift or a new file. This is the Default order, grouped (ToolGroup); in the Custom
/// order, a tool the saved order doesn't know yet comes last. Ids never change: the settings store them.
enum ToolCatalog {
    static let all: [Tool] = [
        // MARK: Captures: what to take first, what to do with it next (see CaptureResult)
        Tool(id: "zone", name: "Capture Area…", shortName: "Capture Area", symbol: .area, group: .capture,
             help: "Drag across an area, or click one corner then the other (the loupe helps you aim), and adjust it with the handles. Then copy, save or record it.",
             value: .result(of: .area),
             run: { m in await Capture.area(m) }),
        Tool(id: "window", name: "Capture Window…", shortName: "Capture Window", symbol: .window, group: .capture,
             help: "Click a window, then copy, save or record it. Esc to cancel.",
             value: .result(of: .window),
             run: { m in await Capture.window(m) }),
        Tool(id: "screen", name: "Capture Screen…", shortName: "Capture Screen", symbol: .screen, group: .capture,
             help: "Copy, save or record the whole screen under the pointer.",
             value: .result(of: .screen),
             run: { m in await Capture.screen(m) }),
        Tool(id: "scroll-capture", name: "Scrolling Capture…", shortName: "Scrolling Capture", symbol: .scroll, group: .capture,
             help: "Click a window where it scrolls (only that part lights up when its app tells Kanif), then copy or save it: Kanif scrolls it to the end, makes one tall picture and puts it back where it was. Return stops there, Esc cancels. Needs the Accessibility permission to scroll by itself.",
             value: .result(of: .scroll),
             run: { m in await ScrollCapture.run(m) }),

        // MARK: Pick
        Tool(id: "color-picker", name: "Colors…", shortName: "Colors", symbol: .system("eyedropper"), group: .pick,
             help: "Pick takes a color on the screen (the loupe helps you aim) and copies its code. Studio opens the Studio: a palette, its colors' values and shades, how they read together.",
             value: .colorsAction,
             run: { m in await Capture.pickColor(m) }),
        Tool(id: "text-zone", name: "Extract Text", shortName: "Extract Text", symbol: .system("text.viewfinder"), group: .pick,
             help: "Select an area, adjust it, then click inside: the text it contains is copied to the clipboard (recognized by macOS, offline).",
             run: { m in await Capture.textFromZone(m) }),

        // MARK: Media
        Tool(id: MediaTool.download.rawValue, name: "Download Media…", shortName: "Download Media", symbol: .system("square.and.arrow.down"),
             group: .media,
             help: "Downloads a video, its sound alone, or the images of a post, from its link (copied, pasted or dropped). The value opens it on another tab.",
             value: .mediaTab(of: .download),
             run: { m in
                 m.closePanel()
                 MediaTool.download.model.showFromPanel(returningTo: m.previousApp)
             }),
        Tool(id: MediaTool.convert.rawValue, name: "Convert Media…", shortName: "Convert Media", symbol: .system("arrow.left.arrow.right"),
             group: .media,
             help: "Converts videos, sounds and images: to MP4, ProRes or GIF, to MP3, M4A or WAV, to JPEG, PNG or HEIC, smaller if you wish. The value opens it on another tab.",
             value: .mediaTab(of: .convert),
             run: { m in
                 m.closePanel()
                 MediaTool.convert.model.showFromPanel(returningTo: m.previousApp)
             }),
        Tool(id: "qr-code", name: "QR Code…", shortName: "QR Code", symbol: .system("qrcode"), group: .media,
             help: "Reads a QR code on the screen or in an image (what it says is copied; nothing opens by itself), or makes one from a link or a text, as a picture or a drawing. The value says what a click does.",
             value: .qrTab,
             run: { m in
                 switch QRCodeWindow.row.current {
                 case .read:
                     await Capture.readCode(m)
                 case .create:
                     m.closePanel()
                     QRCodeWindow.shared.show(.create, returningTo: m.previousApp)
                 }
             }),

        // MARK: System
        Tool(id: "awake", name: "Stay Awake", shortName: "Stay Awake", symbol: .system("moon"), group: .system,
             help: "Keeps the Mac awake, for a time or until you turn it off. Once it is on, click the time to change it.",
             isOn: { m in m.keepAwake },
             value: ToolValue(label: "Stay Awake, time left", counts: true, text: { m, now in m.awakeLeft(at: now) },
                              help: { m in
                                  m.awakeUntil.map { "Until \($0.formatted(date: .omitted, time: .shortened)). Click to change." }
                                      ?? "Until you turn it off. Click to set a time."
                              }, lines: { m, _ in m.awakeLines }),
             run: { m in m.setAwake(!m.keepAwake) }),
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
            Image(systemName: name).font(.system(size: KanifUI.Glyph.pictogram, weight: .light))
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
