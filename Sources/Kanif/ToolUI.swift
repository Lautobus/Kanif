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

/// Where Convert Media saves its results: next to the original (empty setting) or a chosen folder.
enum OutputFolder {
    static func current(_ key: String) -> URL? {
        let path = UserDefaults.standard.string(forKey: key) ?? ""
        return path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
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

/// Settings of Convert Media, in its window: where the results go.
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
                let folder = FileManager.default.displayName(atPath: folderPath)
                MenuValue(label: "Save to", text: folderPath.isEmpty ? "Next to the original" : folder,
                          help: folderPath.isEmpty ? "" : (folderPath as NSString).abbreviatingWithTildeInPath) {
                    [.choice("Next to the original", chosen: folderPath.isEmpty) { folderPath = "" }]
                        + (folderPath.isEmpty ? [] : [.choice(folder, chosen: true) {}])
                        + [.action("Choose a Folder…", run: choose)]
                }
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
