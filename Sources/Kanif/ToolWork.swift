import AppKit

/// What a Media tool has at work, said in its row of the panel as on Kanif's Dock icon: « 3 left »,
/// « 62% », « Failed ». Its queue tells the panel when it changes (MediaQueue.tell).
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
