import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

// Shared building blocks for Kanif's file tools (the window base itself is in KanifUI.swift).

/// Quick Look thumbnail of a local file (falls back to a film icon).
struct FileThumbnail: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "film").foregroundStyle(.secondary)
            }
        }
        .task(id: url) {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 144, height: 88),
                                                       scale: 2, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}

/// Thumbnail from the web (falls back to a play icon).
struct RemoteThumbnail: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "play.rectangle").foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - File tools (converters)

/// "3 videos", "1 image".
func counted(_ count: Int, _ noun: String) -> String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

/// Where a tool saves its results: next to the original (empty setting) or a chosen folder.
enum OutputFolder {
    static func current(_ key: String) -> URL? {
        let path = UserDefaults.standard.string(forKey: key) ?? ""
        return path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
    }

    /// "Name (converted).ext", numbered if taken, in `folder` or next to the source. Anything already
    /// there counts as taken, a symbolic link included, even one pointing nowhere: writing through
    /// it would create a file somewhere else.
    static func url(for source: URL, fileExtension: String, in folder: URL?) -> URL {
        let directory = folder ?? source.deletingLastPathComponent()
        let name = source.deletingPathExtension().lastPathComponent
        var candidate = directory.appendingPathComponent("\(name) (converted).\(fileExtension)")
        var number = 2
        while (try? FileManager.default.attributesOfItem(atPath: candidate.path)) != nil {
            candidate = directory.appendingPathComponent("\(name) (converted \(number)).\(fileExtension)")
            number += 1
        }
        return candidate
    }
}

/// A tool window shows its settings in the window itself, like the panel and the Color Picker:
/// the gear (or ⌘,) swaps the body for them, the gear again brings the body back. One per app.
@MainActor
final class ToolSettings: ObservableObject {
    static let shared = ToolSettings()
    @Published var showing = DeveloperAids.arguments.contains("--settings") // developer aid, for snapshots

    init() { DeveloperAids.pressGearRepeatedly { [weak self] in self?.toggle() } }

    func toggle() { showing.toggle() }
}

/// The gear at the top right of every tool window: its settings (⌘,).
struct GearButton: View {
    @ObservedObject private var settings = ToolSettings.shared

    var body: some View {
        Button { settings.toggle() } label: {
            Image(systemName: "gearshape.fill")
                .foregroundStyle(KanifUI.anthraciteColor)
        }
        .help(settings.showing ? "Back (⌘,)" : "Settings (⌘,)")
    }
}

/// App menu › Settings… (⌘,): the same as the gear.
struct ToolSettingsCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { ToolSettings.shared.toggle() }
                .keyboardShortcut(",", modifiers: .command)
        }
    }
}

/// Body of a file tool: the empty state, or the list of jobs and its status line. The whole
/// window takes dropped files; ⌘O chooses them.
struct FileToolBody<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let noun: String
    let symbol: String
    let types: [UTType]
    let status: String
    let canClear: Bool
    let folderKey: String
    let add: ([URL]) -> Void
    let clear: () -> Void
    @ViewBuilder let row: (Item) -> Row
    @State private var importing = false
    @State private var targeted = false
    @AppStorage private var folderPath: String

    init(items: [Item], noun: String, symbol: String, types: [UTType], status: String, canClear: Bool,
         folderKey: String, add: @escaping ([URL]) -> Void, clear: @escaping () -> Void,
         @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.noun = noun
        self.symbol = symbol
        self.types = types
        self.status = status
        self.canClear = canClear
        self.folderKey = folderKey
        self.add = add
        self.clear = clear
        self.row = row
        _folderPath = AppStorage(wrappedValue: "", folderKey)
    }

    private var accent: Color { KanifColor.turquoise.color }

    var body: some View {
        VStack(spacing: 0) {
            if items.isEmpty {
                EmptyDropState(symbol: symbol, title: "Drop \(noun)s here",
                               message: "They are converted with the settings above and saved \(destination). Keep this tool in the Dock to drop files on its icon.",
                               linkTitle: "Choose \(noun)s…", targeted: targeted) { importing = true }
                    .padding(.vertical, 12)
            } else {
                CappedScroll(maxHeight: 392) {
                    GlideList(items: items, row: row)
                        .padding(.vertical, 8)
                }
                StatusLine(text: status, actionTitle: canClear ? "Clear finished" : nil, action: clear)
            }
        }
        .overlay {
            if !items.isEmpty {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(accent.opacity(0.08)))
                    .padding(6)
                    .opacity(targeted ? 1 : 0)
                    .allowsHitTesting(false)
                    .animation(KanifUI.moderate, value: targeted)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                    guard let url = (object as? NSURL) as URL?, url.isFileURL else { return }
                    DispatchQueue.main.async { add([url]) }
                }
            }
            return !providers.isEmpty
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: types, allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { add(urls) }
        }
        .background {
            Button("Add Files…") { importing = true }
                .keyboardShortcut("o")
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    private var destination: String {
        folderPath.isEmpty ? "next to the original" : "in « \(FileManager.default.displayName(atPath: folderPath)) »"
    }
}

/// Settings of a file tool, in its window: where the results go.
struct OutputSettings: View {
    let noun: String
    @AppStorage private var folderPath: String

    init(key: String, noun: String) {
        self.noun = noun
        _folderPath = AppStorage(wrappedValue: "", key)
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingRow("Save converted \(noun)") {
                Picker("Save converted \(noun)", selection: Binding(
                    get: { folderPath.isEmpty ? 0 : 1 },
                    set: { $0 == 0 ? (folderPath = "") : choose() }
                )) {
                    Text("Next to the original").tag(0)
                    Text(folderPath.isEmpty ? "In a folder…" : FileManager.default.displayName(atPath: folderPath)).tag(1)
                }
            }
            if !folderPath.isEmpty {
                RowDivider()
                SettingRow("Folder", detail: (folderPath as NSString).abbreviatingWithTildeInPath) {
                    Button("Choose…", action: choose).controlSize(.small)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { folderPath = url.path }
    }
}
