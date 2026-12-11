import SwiftUI

/// A tab of the panel.
enum ToolCategory: String, CaseIterable, Hashable {
    case captures
    case pick
    case media
    case system

    var title: String {
        switch self {
        case .captures: "Capture"
        case .pick: "Pick"
        case .media: "Media"
        case .system: "System"
        }
    }

    /// The category's color in the tool icons (see KanifColor for the ones kept in reserve).
    var accent: KanifColor {
        switch self {
        case .captures: .red
        case .pick: .yellow
        case .media: .turquoise
        case .system: .green
        }
    }
}

struct Tool: Identifiable {
    let id: String
    let name: String
    /// Pictogram, colored detail and corner dot (see IconSpec); the color comes from the category.
    let icon: IconSpec
    let category: ToolCategory
    let help: String
    /// Small status line under the name ("On"…).
    var subtitle: (@MainActor (ToolboxModel) -> String?)? = nil
    /// For on/off tools: rings the tile when on.
    var isOn: (@MainActor (ToolboxModel) -> Bool)? = nil
    let run: @MainActor (ToolboxModel) async -> Void
}

/// Every tool in the panel. To add a tool, add an entry here; its code goes in Capture.swift,
/// SystemTools.swift or a new file, and its pictogram in ToolPictogram.swift. Tools show in this order.
/// Ids never change (recent tools and settings are stored by id).
enum ToolCatalog {
    static let all: [Tool] = [
        // MARK: Capture (names say what they do: no groups inside the tab)
        Tool(id: "zone", name: "Capture Area",
             icon: IconSpec(pictogram: .area, mark: .crosshair),
             category: .captures,
             help: "Drag across an area, or click one corner then the other (the loupe helps you aim). Adjust it with the handles, then click inside. Click the thumbnail to mark up or crop.",
             run: { m in await Capture.zone(m) }),
        Tool(id: "window", name: "Capture Window",
             icon: IconSpec(pictogram: .window, mark: .closeButton),
             category: .captures,
             help: "Click the window to capture. Esc to cancel.",
             run: { m in await Capture.window(m) }),
        Tool(id: "screen", name: "Capture Screen",
             icon: IconSpec(pictogram: .display(.accent)), // the whole screen surface
             category: .captures,
             help: "Captures the screen under the pointer.",
             run: { m in await Capture.fullScreen(m) }),
        // PROTOTYPE (branch scroll-capture-prototype)
        Tool(id: "scroll-capture", name: "Scrolling Capture",
             icon: IconSpec(pictogram: .window, badge: .download),
             category: .captures,
             help: "Prototype. Click a window where it scrolls (only that part lights up when the app tells Kanif): Kanif scrolls it to the end and makes one tall picture. Move the mouse to pause. Needs the Accessibility permission to scroll by itself.",
             run: { m in await ScrollCapture.run(m) }),
        Tool(id: "clip", name: "Copy Area",
             icon: IconSpec(pictogram: .area, mark: .paperclip),
             category: .captures,
             help: "Select an area, adjust it, then click inside: it goes to the clipboard, without creating a file.",
             run: { m in await Capture.zone(m, toClipboard: true) }),
        Tool(id: "clip-window", name: "Copy Window",
             icon: IconSpec(pictogram: .window, mark: .paperclip),
             category: .captures,
             help: "Click a window: it goes to the clipboard, without creating a file. Esc to cancel.",
             run: { m in await Capture.window(m, toClipboard: true) }),
        Tool(id: "clip-screen", name: "Copy Screen",
             icon: IconSpec(pictogram: .display(.faint), mark: .paperclip),
             category: .captures,
             help: "The screen under the pointer goes to the clipboard, without creating a file.",
             run: { m in await Capture.fullScreen(m, toClipboard: true) }),
        Tool(id: "video-zone", name: "Record Area",
             icon: IconSpec(pictogram: .area, badge: .record),
             category: .captures,
             help: "Select an area, adjust it, then click inside: recording starts. Stop it with the floating Stop button.",
             run: { m in await Capture.videoZone(m) }),
        Tool(id: "video-window", name: "Record Window",
             icon: IconSpec(pictogram: .window, badge: .record),
             category: .captures,
             help: "Click a window and recording starts on its area (keep the window in place). Stop it with the floating Stop button.",
             run: { m in await Capture.videoWindow(m) }),
        Tool(id: "video-screen", name: "Record Screen",
             icon: IconSpec(pictogram: .display(.faint), badge: .record),
             category: .captures,
             help: "Records the screen under the pointer. Stop it with the floating Stop button.",
             run: { m in await Capture.videoScreen(m) }),

        // MARK: Pick
        Tool(id: "text-zone", name: "Text from Area",
             icon: IconSpec(pictogram: .area, mark: .textLines),
             category: .pick,
             help: "Select an area, adjust it, then click inside: the text it contains is copied to the clipboard (recognized by macOS, offline).",
             run: { m in await Capture.textFromZone(m) }),
        Tool(id: "color-picker", name: "Color Picker",
             icon: IconSpec(pictogram: .eyedropper),
             category: .pick,
             help: "Click any pixel on the screen (the loupe helps you aim): its color is copied, and the Color Picker window shows it in every format, with its shades, harmonies and contrast.",
             run: { m in await Capture.pickColor(m) }),

        // MARK: Media
        Tool(id: "download-video", name: "Download Video",
             icon: IconSpec(pictogram: .video, badge: .download),
             category: .media,
             help: "Downloads the video of a web page from its link (copied, pasted or dropped). Default settings: ⌘, in the tool.",
             run: { m in
                 m.closePanel()
                 ToolApps.launch("download-video", from: m)
             }),
        Tool(id: "convert-video", name: "Convert Video",
             icon: IconSpec(pictogram: .video, badge: .convert),
             category: .media,
             help: "Converts videos to MP4 (H.264 or HEVC) or MOV ProRes, keeping or reducing the size.",
             run: { m in
                 m.closePanel()
                 ToolApps.launch("convert-video", from: m)
             }),
        Tool(id: "convert-image", name: "Convert Image",
             icon: IconSpec(pictogram: .photo, badge: .convert),
             category: .media,
             help: "Converts images (HEIC from the iPhone, PNG, TIFF…) to JPEG, PNG, HEIC or TIFF, keeping or reducing the size.",
             run: { m in
                 m.closePanel()
                 ToolApps.launch("convert-image", from: m)
             }),

        // MARK: System
        Tool(id: "awake", name: "Stay Awake",
             icon: IconSpec(pictogram: .cup),
             category: .system,
             help: "Keeps the Mac and the display awake until you turn it off.",
             subtitle: { m in m.keepAwake ? "On" : "Off" },
             isOn: { m in m.keepAwake },
             run: { m in m.keepAwake = SystemTools.setKeepAwake(!m.keepAwake) }),
        Tool(id: "hidden", name: "Hidden Files",
             icon: IconSpec(pictogram: .eye),
             category: .system,
             help: "Shows or hides hidden files in the Finder.",
             subtitle: { m in m.hiddenFilesVisible ? "Shown" : "Hidden" },
             isOn: { m in m.hiddenFilesVisible },
             run: { m in m.hiddenFilesVisible = await SystemTools.setHiddenFiles(!m.hiddenFilesVisible) }),
        Tool(id: "sleep", name: "Sleep Display",
             icon: IconSpec(pictogram: .moon),
             category: .system,
             help: "Turns the display off right away.",
             run: { m in
                 m.closePanel()
                 try? await Task.sleep(for: .milliseconds(400))
                 await SystemTools.sleepDisplay()
             }),
    ]
}
