import AppKit
import SwiftUI

/// Kanif's colors: the anthracite tile and the steel of the Kanif icon, plus one bright accent per
/// category, which also gives the tile a slight cast. Red (Capture), yellow (Pick), turquoise (Media)
/// and green (System) are in use; orange, blue and magenta are kept for new categories.
enum KanifColor: CaseIterable {
    case red, orange, green, blue, magenta, turquoise, yellow

    var color: Color {
        switch self {
        case .red: Color(red: 0.97, green: 0.28, blue: 0.23)
        case .orange: Color(red: 1.00, green: 0.58, blue: 0.10)
        case .green: Color(red: 0.20, green: 0.92, blue: 0.45)
        case .blue: Color(red: 0.26, green: 0.60, blue: 1.00)
        case .magenta: Color(red: 0.96, green: 0.30, blue: 0.76)
        case .turquoise: Color(red: 0.13, green: 0.86, blue: 0.80)
        case .yellow: Color(red: 1.00, green: 0.82, blue: 0.16)
        }
    }

    /// Hue of the tile's slight cast, in degrees.
    var tileHue: Double {
        switch self {
        case .red: 4
        case .orange: 28
        case .green: 145
        case .blue: 220
        case .magenta: 320
        case .turquoise: 176
        case .yellow: 50
        }
    }

    /// Anthracite with a slight cast of this color: the same dose as Kanif's blue anthracite
    /// (saturation 0.38 → 0.43, brightness 0.32 → 0.14), only the hue changes.
    var tileColors: [Color] {
        [Color(hue: tileHue / 360, saturation: 0.38, brightness: 0.32),
         Color(hue: tileHue / 360, saturation: 0.43, brightness: 0.14)]
    }

    /// Kanif's own anthracite (slightly blue), used outside the tool tiles.
    static let tile = [Color(red: 0.20, green: 0.24, blue: 0.32), Color(red: 0.08, green: 0.10, blue: 0.14)]
    static let steel = [Color(red: 0.96, green: 0.97, blue: 0.98), Color(red: 0.73, green: 0.76, blue: 0.81)]
}

/// Icon grammar. Every tool has the same graphite tile; the category color does the rest:
/// - the steel pictogram says what the tool works on (area, window, screen, video…);
/// - one element in the category color is the detail that matters (paperclip, slash, zzz…), only
///   where it means something;
/// - a dot in the corner says what happens, always the same size: plain for video, with an
///   arrow for what is done to a video (download, convert).
/// Every pictogram is Kanif's own drawing (ToolPictogram.swift): no SF Symbol, whose licence
/// forbids them in app icons, and the tool apps' Dock icons are these tiles.
struct IconSpec {
    let pictogram: Pictogram
    var mark: IconMark? = nil
    var badge: IconBadge? = nil
}

enum Pictogram {
    /// A selected area: a dashed frame held by four handles.
    case area
    /// A window with its title bar.
    case window
    /// A display; its glass in the category color when the whole screen is the subject.
    case display(Glass)
    case video
    case photo
    /// With its drop in the category color.
    case eyedropper
    /// With its steam in the category color.
    case cup
    /// Struck through in the category color.
    case eye
    /// With its zzz in the category color.
    case moon

    enum Glass { case faint, accent }
}

enum IconMark {
    /// "Aim here": a small cross at the corner of the selection.
    case crosshair
    /// The window's close button, red on every Mac window.
    case closeButton
    /// "Copied": a paperclip on the top right corner.
    case paperclip
    /// Lines of text inside the area.
    case textLines
}

enum IconBadge {
    /// Video.
    case record
    /// A video to download.
    case download
    /// A file to convert.
    case convert
}

struct ToolIcon: View {
    let spec: IconSpec
    /// The category's color: the colored touch, and the slight cast of the tile.
    let color: KanifColor
    var isOn = false

    private let size: CGFloat = 48
    private var accent: Color { color.color }
    private var tile: [Color] { color.tileColors }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(LinearGradient(colors: tile, startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1.5)

            // Always centered, even with a dot in the corner.
            PictogramView(drawing: IconDrawing(spec), accent: accent)

            if let badge = spec.badge {
                ZStack {
                    Circle().fill(tile[1]).frame(width: 19, height: 19)
                    Circle().fill(accent).frame(width: 15, height: 15)
                    BadgeGlyph(badge: badge)
                }
                .position(x: 36, y: 36)
            }
        }
        .frame(width: size, height: size)
        .overlay {
            if isOn {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(accent, lineWidth: 2)
                    .padding(-4)
            }
        }
    }
}

/// App icon of a tool app (Dock, Finder): its tile, drawn at 1024 px with macOS's usual margin.
/// `Kanif --render-icon download-video icon.png`, used by build.sh.
enum AppIconRenderer {
    @MainActor static func render(toolID: String, to path: String) {
        guard let tool = ToolCatalog.all.first(where: { $0.id == toolID }) else { return }
        // A 48 pt tile in a 60 pt square: the tile covers 80 % of the icon, like Apple's.
        let content = ToolIcon(spec: tool.icon, color: tool.category.accent)
            .frame(width: 60, height: 60)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 1024 / 60
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

/// Developer aid: every tool, light and dark, rendered to a PNG (`Kanif --snapshot file.png`).
struct IconSheet: View {
    @ObservedObject var model: ToolboxModel

    var body: some View {
        HStack(spacing: 0) {
            sheet.environment(\.colorScheme, .light).background(Color(white: 0.96))
            sheet.environment(\.colorScheme, .dark).background(Color(white: 0.17))
        }
    }

    private var sheet: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 2), count: 3), spacing: 2) {
            ForEach(model.tools) { ToolTile(tool: $0, model: model) }
        }
        .padding(12)
    }

    @MainActor static func render(to path: String) {
        let renderer = ImageRenderer(content: IconSheet(model: ToolboxModel()))
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
