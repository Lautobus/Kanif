import AppKit
import SwiftUI

/// Some tools run as small apps of their own, like Parallels Toolbox's: own Dock icon, own windows,
/// in front of or behind other apps. They live in Kanif.app/Contents/Helpers/<Name>.app and run the
/// same executable as Kanif, which reads the `KanifTool` key of their Info.plist (see Entry).
enum ToolApps {
    /// Tool id → app name (also the bundle's file name). build.sh creates one bundle per entry.
    static let names = [
        "download-video": "Download Video",
        "convert-video": "Convert Video",
        "convert-image": "Convert Image",
    ]

    @MainActor static func launch(_ id: String, from model: ToolboxModel) {
        guard let name = names[id] else { return }
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(name).app")
        guard FileManager.default.fileExists(atPath: url.path) else {
            model.banner = Banner(text: "“\(name)” is missing from Kanif. Run ./build.sh again.")
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            guard let error else { return }
            Task { @MainActor in
                model.banner = Banner(text: "“\(name)” couldn't open: \(error.localizedDescription)")
            }
        }
    }
}

extension ToolApps {
    /// Hands files to a tool without bringing it forward: started this way, it works in the
    /// background (see ToolAppDelegate).
    @MainActor static func open(_ files: [URL], with id: String, from model: ToolboxModel) {
        guard let name = names[id] else { return }
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(name).app")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open(files, withApplicationAt: url, configuration: configuration) { _, error in
            guard let error else { return }
            Task { @MainActor in
                model.banner = Banner(text: "“\(name)” couldn't open: \(error.localizedDescription)")
            }
        }
    }
}

/// Behavior shared by the tool apps: quit with the last window (asking first if work is running),
/// and take files dropped on the Dock icon. Started by such a drop, a tool works in the background
/// (no window, progress on its Dock icon) and quits by itself when done; a click on the icon shows
/// its window.
@MainActor
final class ToolAppDelegate: NSObject, NSApplicationDelegate {
    static var hasRunningWork: () -> Bool = { false }
    static var stopAllWork: () -> Void = {}
    /// Files (or link files) dropped on the Dock icon or opened with the tool.
    static var openFiles: ([URL]) -> Void = { _ in }
    /// Started by a drop and nobody asked for the window yet.
    static private(set) var backgroundRun = false

    private var launched = false
    private var lastOtherApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?

    func applicationWillFinishLaunching(_ notification: Notification) {
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != NSRunningApplication.current else { return }
            MainActor.assumeIsolated { self?.lastOtherApp = app }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        launched = true
        KanifTheme.follow()
        ToolWorkLine.startTelling(as: Bundle.main.object(forInfoDictionaryKey: "KanifTool") as? String)
        if Self.backgroundRun { DispatchQueue.main.async { self.goToBackground() } }
        if let snapshot = WindowSnapshot.request {
            // The window SwiftUI has just opened: transparent before anything else.
            NSApp.windows.forEach { $0.alphaValue = 0 }
            WindowSnapshot.take({ Self.mainWindow }, to: snapshot.path, dark: snapshot.dark)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if !launched { Self.backgroundRun = true }
        Self.openFiles(urls)
        if Self.backgroundRun {
            DispatchQueue.main.async { self.goToBackground() }
        } else if let app = lastOtherApp, !app.isTerminated {
            // Window already open: the files join its list, the app you were in stays in front.
            app.activate()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Self.backgroundRun = false
        NSApp.unhide(nil)
        if let window = Self.mainWindow { window.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !Self.backgroundRun }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Self.hasRunningWork() else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Tasks are still running"
        alert.informativeText = "If you quit now, they will be interrupted."
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Quit")
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        Self.stopAllWork()
    }

    /// Called by a tool when its list has nothing left to do.
    static func workDidFinish() {
        guard backgroundRun else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            MainActor.assumeIsolated {
                if backgroundRun && !hasRunningWork() { NSApp.terminate(nil) }
            }
        }
    }

    private static var mainWindow: NSWindow? {
        NSApp.windows.first { $0.isVisible || $0.title == ProcessInfo.processInfo.processName || $0.identifier?.rawValue.contains("main") == true }
            ?? NSApp.windows.first { !($0 is NSPanel) }
    }

    private func goToBackground() {
        NSApp.windows.filter { !($0 is NSPanel) }.forEach { $0.orderOut(nil) }
        NSApp.hide(nil)
    }
}

struct DownloaderApp: App {
    @NSApplicationDelegateAdaptor(ToolAppDelegate.self) private var delegate

    init() {
        _ = DownloadPreferences.current() // registers the default choices, once
        DemoLists.fillIfAsked("download-video")
        ToolAppDelegate.hasRunningWork = { VideoDownloader.shared.hasRunningJobs }
        ToolAppDelegate.stopAllWork = { VideoDownloader.shared.cancelAll() }
        ToolAppDelegate.openFiles = { _ = VideoDownloader.shared.add(VideoDownloader.links(inFiles: $0)) }
        // Developer aid: `--download <links>` adds links at launch.
        let arguments = DeveloperAids.arguments
        if let index = arguments.firstIndex(of: "--download"), index + 1 < arguments.count {
            let text = arguments[(index + 1)...].joined(separator: " ")
            DispatchQueue.main.async { MainActor.assumeIsolated { _ = VideoDownloader.shared.add(VideoDownloader.links(in: text)) } }
        }
        // Developer aid: `--change '<choice as JSON>'` changes the first video of the list (kept from
        // an earlier launch), as its menus would: `{"height":720,"audios":["en"],"subtitles":["fr"]}`.
        if let index = arguments.firstIndex(of: "--change"), index + 1 < arguments.count,
           let choice = try? JSONDecoder().decode(VideoChoice.self, from: Data(arguments[index + 1].utf8)) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                MainActor.assumeIsolated {
                    guard let job = VideoDownloader.shared.jobs.first else { return }
                    VideoDownloader.shared.change(job, to: choice)
                }
            }
        }
    }

    var body: some Scene {
        Window("Download Video", id: "main") {
            DownloaderWindow().fitsWindow()
        }
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unifiedCompact)
        .commands { ToolSettingsCommands() }
    }
}

struct ConverterApp: App {
    @NSApplicationDelegateAdaptor(ToolAppDelegate.self) private var delegate

    init() {
        ToolAppDelegate.hasRunningWork = { VideoConverter.shared.hasRunningJobs }
        ToolAppDelegate.stopAllWork = { VideoConverter.shared.cancelAll() }
        ToolAppDelegate.openFiles = { VideoConverter.shared.add($0) }
        DemoLists.fillIfAsked("convert-video")
    }

    var body: some Scene {
        Window("Convert Video", id: "main") {
            ConverterWindow().fitsWindow()
        }
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unifiedCompact)
        .commands { ToolSettingsCommands() }
    }
}


