import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

// Shared building blocks for Kanif's file tools (the window base itself is in KanifUI.swift).

/// Quick Look thumbnail of a local file (falls back to a pictogram).
struct FileThumbnail: View {
    let url: URL
    var symbol = "film"
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: symbol).foregroundStyle(KanifUI.secondaryColor)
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
                Image(systemName: "play.rectangle").foregroundStyle(KanifUI.secondaryColor)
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

/// A tool window shows its settings in the window itself: the gear (or ⌘,) puts them in the place
/// of everything under the title, Done (or ⌘, again) brings it back. One per app.
@MainActor
final class ToolSettings: ObservableObject {
    static let shared = ToolSettings()
    @Published var showing = DeveloperAids.arguments.contains("--settings") // developer aid, for snapshots

    init() { DeveloperAids.pressGearRepeatedly { [weak self] in self?.toggle() } }

    func toggle() { showing.toggle() }
}

/// The gear at the top right of every tool window: its settings (⌘,). It stays where it is and
/// stays pressed while they show; pressed again (or ⌘,, or Esc), it brings the tool back.
struct GearButton: View {
    @ObservedObject private var settings = ToolSettings.shared

    var body: some View {
        Toggle(isOn: $settings.showing) {
            // On: filled and blue, as in the panel, in light and dark alike.
            Image(systemName: settings.showing ? "gearshape.fill" : "gearshape")
                .foregroundStyle(settings.showing ? KanifUI.blueColor : KanifUI.secondaryColor)
        }
        .toggleStyle(.button)
        .help(settings.showing ? "Back to the tool (⌘,)" : "Settings (⌘,)")
        .accessibilityLabel("Settings")
    }
}

extension View {
    /// The frame of a tool app's window: its width, Kanif's colours, the gear, and a title that
    /// says when the settings show.
    func toolWindow(_ name: String, settingsTitle: String, width: CGFloat) -> some View {
        modifier(ToolWindow(name: name, settingsTitle: settingsTitle, width: width))
    }
}

private struct ToolWindow: ViewModifier {
    let name: String
    let settingsTitle: String
    let width: CGFloat
    @ObservedObject private var settings = ToolSettings.shared

    func body(content: Content) -> some View {
        content
            .frame(width: width)
            .background(KanifUI.bodyColor)
            .background(KanifWindowStyle())
            .navigationTitle(settings.showing ? settingsTitle : name)
            .toolbar { ToolbarItem(placement: .primaryAction) { GearButton() } }
            .kanifInk()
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

/// Where the files of a converter come in and what they become, above its list.
struct FileToolHead<Format: Hashable, Size: Hashable>: View {
    let add: () -> Void
    @Binding var format: Format
    let formats: [Format]
    let formatTitle: (Format) -> String
    @Binding var size: Size
    let sizes: [Size]
    let sizeTitle: (Size) -> String
    let help: String

    var body: some View {
        HStack {
            Button("Add files…", action: add).buttonStyle(KanifButtonStyle(prominent: false))
            Spacer(minLength: KanifUI.Space.s)
            Menu {
                Picker("Format", selection: $format) { ForEach(formats, id: \.self) { Text(formatTitle($0)).tag($0) } }
                    .pickerStyle(.inline)
                Picker("Size", selection: $size) { ForEach(sizes, id: \.self) { Text(sizeTitle($0)).tag($0) } }
                    .pickerStyle(.inline)
            } label: {
                ValueLabel(text: "\(formatTitle(format))  ·  \(sizeTitle(size))", symbol: "chevron.down")
            }
            .kanifMenu()
            .help(help)
            .accessibilityLabel("Output")
            .accessibilityValue("\(formatTitle(format)), \(sizeTitle(size))")
        }
    }
}

/// Body of a file tool: the empty state, or the list of jobs, and the folder line. The whole
/// window takes dropped files; Add files… and ⌘O choose them.
struct FileToolBody<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let noun: String
    let types: [UTType]
    let canClear: Bool
    let folderKey: String
    @Binding var importing: Bool
    let add: ([URL]) -> Void
    let clear: () -> Void
    @ViewBuilder let row: (Item) -> Row
    @State private var targeted = false
    @AppStorage private var folderPath: String

    init(items: [Item], noun: String, types: [UTType], canClear: Bool, folderKey: String, importing: Binding<Bool>,
         add: @escaping ([URL]) -> Void, clear: @escaping () -> Void, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.noun = noun
        self.types = types
        self.canClear = canClear
        self.folderKey = folderKey
        _importing = importing
        self.add = add
        self.clear = clear
        self.row = row
        _folderPath = AppStorage(wrappedValue: "", folderKey)
    }

    var body: some View {
        VStack(spacing: 0) {
            if items.isEmpty {
                DropZone(symbol: "square.and.arrow.down", title: "Drop \(noun)s here", targeted: targeted) { EmptyView() }
                    .padding(.horizontal, KanifUI.Space.margin)
                    .padding(.bottom, KanifUI.Space.m)
            } else {
                CappedScroll(maxHeight: 399) { JobList(items: items, row: row) }
                    .padding(.bottom, KanifUI.Space.xs)
            }
            FolderLine(text: folderPath.isEmpty ? "Next to the original" : FileManager.default.displayName(atPath: folderPath),
                       folder: folderPath.isEmpty ? nil : URL(fileURLWithPath: folderPath, isDirectory: true),
                       clearTitle: canClear ? "Clear finished" : nil, clear: clear)
        }
        .overlay {
            if !items.isEmpty {
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                shape.strokeBorder(KanifUI.blueColor, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    .background(shape.fill(KanifUI.blueColor.opacity(0.08)))
                    .padding(KanifUI.Space.s)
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
}

/// Settings of a converter, in its window: where the results go, then the same format and size as
/// above its list.
struct OutputSettings<Choices: View>: View {
    @ViewBuilder let choices: Choices
    @AppStorage private var folderPath: String

    init(key: String, @ViewBuilder choices: () -> Choices) {
        self.choices = choices()
        _folderPath = AppStorage(wrappedValue: "", key)
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingSection("Output").padding(.top, KanifUI.Space.m)
            SettingRow("Save to") {
                Menu {
                    Toggle("Next to the original", isOn: Binding(get: { folderPath.isEmpty }, set: { if $0 { folderPath = "" } }))
                    if !folderPath.isEmpty {
                        Toggle(FileManager.default.displayName(atPath: folderPath), isOn: .constant(true))
                    }
                    Button("Choose a Folder…", action: choose)
                } label: {
                    ValueLabel(text: folderPath.isEmpty ? "Next to the original" : FileManager.default.displayName(atPath: folderPath))
                }
                .kanifMenu()
                .help(folderPath.isEmpty ? "" : (folderPath as NSString).abbreviatingWithTildeInPath)
                .accessibilityLabel("Save to")
            }
            choices
        }
        .padding(.bottom, KanifUI.Space.l)
        .onExitCommand { ToolSettings.shared.showing = false }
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
