import AppKit

/// What a tool app has at work, said in its row of the panel as on its Dock icon: « 3 left », « 62% »,
/// « Failed ». The tools are apps of their own: each tells Kanif over macOS's distributed
/// notifications when what there is to say changes, and again when Kanif, just started, asks. Only
/// numbers travel, never a file's name nor a link.
struct ToolWork: Equatable {
    var remaining = 0
    /// Of the file at work, or of all of them when they go together; nil: not known yet.
    var percent: Int?
    var failed = false

    init(remaining: Int = 0, percent: Int? = nil, failed: Bool = false) {
        self.remaining = min(max(remaining, 0), 999)
        self.percent = percent.map { min(max($0, 0), 100) }
        self.failed = failed
    }

    init(remaining: Int, fraction: Double?, failed: Bool) {
        self.init(remaining: remaining, percent: fraction.map { $0.isFinite ? Int((min(max($0, 0), 1) * 1000).rounded()) / 10 : 0 }, failed: failed)
    }

    /// Several: how many are left. The last one: how far along. Nothing left: whether one failed.
    var text: String? {
        if remaining > 1 { return "\(remaining) left" }
        if remaining == 1 { return percent.flatMap { $0 > 0 ? "\($0)%" : nil } ?? "1 left" }
        return failed ? "Failed" : nil
    }
}

// MARK: - From the tools to Kanif

@MainActor
enum ToolWorkLine {
    /// What the tools' identifiers start with, and their line's name. The tests have their own.
    static var family = "com.lautobus.kanif."
    private static var center: DistributedNotificationCenter { .default() }
    private static var told: Notification.Name { .init(family + "work") }
    private static var asked: Notification.Name { .init(family + "work.ask") }

    // A tool's side

    private static var tool: String?
    private static var last = ToolWork()

    /// At a tool's launch. Only inside Kanif: a build run on its own says nothing to the installed one.
    static func startTelling(as id: String?) {
        guard let id, tool == nil else { return }
        tool = id
        center.addObserver(forName: asked, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if last.text != nil { post() } }
        }
    }

    /// Nothing goes out while the panel would say the same.
    static func tell(_ work: ToolWork) {
        guard work.text != last.text else { return }
        last = work
        post()
    }

    private static func post() {
        guard let tool else { return }
        center.postNotificationName(told, object: tool, userInfo: ["remaining": last.remaining, "percent": last.percent ?? -1, "failed": last.failed],
                                    deliverImmediately: true)
    }

    // Kanif's side

    /// `heard`: what a tool has at work; nothing once it has quit.
    static func listen(_ heard: @escaping @MainActor (_ tool: String, _ work: ToolWork) -> Void) {
        center.addObserver(forName: told, object: nil, queue: .main) { note in
            guard let id = note.object as? String, let remaining = note.userInfo?["remaining"] as? Int,
                  let percent = note.userInfo?["percent"] as? Int, let failed = note.userInfo?["failed"] as? Bool else { return }
            MainActor.assumeIsolated {
                // Any program can write on this line: only Kanif's tools are heard, and only numbers.
                guard ToolApps.names[id] != nil else { return }
                watch(id) { heard(id, ToolWork()) }
                heard(id, ToolWork(remaining: remaining, percent: percent < 0 ? nil : percent, failed: failed))
            }
        }
        center.postNotificationName(asked, object: nil, userInfo: nil, deliverImmediately: true)
    }

    /// The tools that have said something, until they quit or crash (they can't say goodbye then).
    private static var watched: [String: (app: NSRunningApplication, end: NSKeyValueObservation)] = [:]

    private static func watch(_ id: String, gone: @escaping @MainActor () -> Void) {
        guard watched[id]?.app.isTerminated != false,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: family + id).first else { return }
        watched[id] = (app, app.observe(\.isTerminated) { _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let seen = watched[id], seen.app.isTerminated else { return }
                    seen.end.invalidate()
                    watched[id] = nil
                    gone()
                }
            }
        })
    }
}
