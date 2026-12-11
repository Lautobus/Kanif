import AppKit
import ApplicationServices
import ScreenCaptureKit
import SwiftUI

// PROTOTYPE (scrolling capture), branch scroll-capture-prototype: not meant to ship as is.

/// Scrolling Capture, "like Capture Window": the window under the pointer lights up (or only the part of
/// it that scrolls there, when its app says so through Accessibility); a click in it chooses it. Kanif then
/// scrolls it step by step, takes pictures of it (ScreenCaptureKit: the window alone, so Kanif's capsule,
/// frame and preview, and windows passing in front, are never in them), ScrollAssembly joins them, and the
/// tall picture goes to macOS's thumbnail like any capture. The window goes back where it was.
/// The rules it follows, and their limits: Kanif-atelier/capture-defilante/conception.md (rule numbers in
/// the comments below refer to it).
/// Without the Accessibility permission, you scroll yourself and the pictures follow.
@MainActor
final class ScrollCapture: ObservableObject {
    static let shared = ScrollCapture()

    enum Phase { case scrolling, paused, asking, manual }

    @Published private(set) var phase: Phase = .scrolling {
        didSet { if phase != oldValue { ScrollLog.line("phase \(oldValue) → \(phase)") } }
    }
    @Published private(set) var screens = 1
    @Published private(set) var warning: String?
    /// Why Kanif is waiting, if it is (rule 2): you're using the mouse, or its window is covered.
    @Published private(set) var waiting: String?
    @Published private(set) var preview: [PreviewSlice] = []
    @Published private(set) var previewFirst: CGImage?

    struct PreviewSlice: Identifiable {
        let id: Int
        let image: CGImage
    }

    static let screensPerAsk = 5
    static let previewWidth: CGFloat = 170

    private var assembly: ScrollAssembly?
    /// The first picture: where to come back to at the end.
    private var startFrame: ScrollFrame?
    /// Panels beside the content (by their left edge in the picture): tried once by scrolling them, and
    /// scrolled along with the content if they moved. Parts at their end aren't scrolled any more.
    private var panelsTried = Set<Int>(), panelsScrolling = Set<Int>(), partsDone = Set<Int>()
    /// The preview follows this stitcher (the content's): it changes once if panels are found.
    private var previewSource: ObjectIdentifier?
    /// How each part is scrolled (the content's under `.main`, a panel's under its left edge): directly
    /// through its scroll bar when its app allows it, with the wheel otherwise. Found once per part.
    private var drivers: [String: ScrollDriver] = [:]
    /// Where each part directly scrolled was at the start: where it goes back to.
    private var startPositions: [String: CGFloat] = [:]
    /// Where Kanif last put each part directly scrolled: an app may report its new position a moment later.
    private var setPositions: [String: CGFloat] = [:]
    /// The app's process: its scroll areas are found through it.
    private var pid: pid_t = 0
    private var filter: SCContentFilter?
    private var config: SCStreamConfiguration?
    /// The part captured, in pixels of the window picture.
    private var crop: CGRect = .zero
    private var colorSpace: CGColorSpace?
    /// The part, in global points, top-left origin.
    private var rect: CGRect = .zero
    /// Where the window was clicked: the wheel acts there (global points, top-left origin).
    private var scrollPoint: CGPoint = .zero
    /// The whole window (global points, top-left origin).
    private var windowFrame: CGRect = .zero
    private var windowID: CGWindowID = 0
    private var scale: CGFloat = 2
    private var askAt = 0
    private var timer: Timer?
    private var busy = false
    private var autoTask: Task<Void, Never>?
    private var model: ToolboxModel?
    /// The app whose window is captured: it gets the focus back after the question.
    private var targetApp: NSRunningApplication?
    private var frameWindow: NSWindow?
    private var capsule: NSPanel?
    private var previewPanel: NSPanel?
    private var keyMonitors: [Any] = []
    private var previewedRows = 0
    private var previewPixels = 0
    private(set) var isRunning = false

    static func run(_ m: ToolboxModel) async {
        guard Capture.hasPermission(m), !shared.isRunning else { return }
        m.closePanel()
        try? await Task.sleep(for: .milliseconds(180))
        let selector = ZoneSelector.shared
        selector.hoverZone = { point, window in ScrollZones.zone(at: point, in: window) }
        let chosen = await selector.selectWindow(.scroll)
        selector.hoverZone = nil
        guard let chosen, let click = selector.windowClick else {
            m.reactivatePreviousApp()
            return
        }
        await shared.start(windowID: chosen.windowID, pid: chosen.app, window: chosen.rect, zone: selector.windowZone,
                           click: click, model: m)
    }

    /// The window chosen (its frame in global points, top-left origin), the part that lit up (global AppKit
    /// points; nil: the whole window), where it was clicked (global AppKit points).
    private func start(windowID: CGWindowID, pid: pid_t, window: CGRect, zone appKitZone: NSRect?, click: NSPoint,
                       model m: ToolboxModel) async {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        ScrollLog.begin()
        ScrollLog.line("window \(windowID) of \(NSRunningApplication(processIdentifier: pid)?.localizedName ?? "?") (pid \(pid)), frame \(window)")
        ScrollLog.line("click \(click) (AppKit), zone \(appKitZone.map { "\($0) (AppKit, from Accessibility)" } ?? "none: whole window")")
        let zone = appKitZone.map { CGRect(x: $0.minX, y: top - $0.maxY, width: $0.width, height: $0.height) } ?? window
        let app = NSRunningApplication(processIdentifier: pid)
        app?.activate()
        targetApp = app
        self.pid = pid
        try? await Task.sleep(for: .milliseconds(150)) // let the selector disappear
        await begin(windowID: windowID, window: window, zone: zone, click: CGPoint(x: click.x, y: top - click.y), model: m)
    }

    private func begin(windowID: CGWindowID, window: CGRect, zone: CGRect, click: CGPoint, model m: ToolboxModel) async {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let scWindow = content.windows.first(where: { $0.windowID == windowID }) else {
            ScrollLog.line("window not found by ScreenCaptureKit: stop")
            return
        }
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let s = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = Int((filter.contentRect.width * s).rounded())
        config.height = Int((filter.contentRect.height * s).rounded())
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        // The part inside the window's picture, in pixels.
        let local = CGRect(x: zone.minX - window.minX, y: zone.minY - window.minY, width: zone.width, height: zone.height)
            .intersection(CGRect(x: 0, y: 0, width: window.width, height: window.height))
        crop = CGRect(x: (local.minX * s).rounded(), y: (local.minY * s).rounded(),
                      width: (local.width * s).rounded(), height: (local.height * s).rounded())
        self.filter = filter
        self.config = config
        rect = CGRect(x: window.minX + local.minX, y: window.minY + local.minY, width: local.width, height: local.height)
        scrollPoint = click
        windowFrame = window
        self.windowID = windowID
        scale = s
        model = m
        colorSpace = nil
        ScrollLog.line("scale \(s), content \(filter.contentRect), picture \(config.width)×\(config.height) px, crop \(crop) px, part \(rect) pt, Accessibility \(AXIsProcessTrusted())")
        guard let first = await grab() else {
            ScrollLog.line("first picture failed: stop")
            return
        }
        ScrollLog.line("first picture \(first.width)×\(first.height) px")
        ScrollLog.save(first, "first")
        ScrollStitcher.trace = { ScrollLog.line("    " + $0) }
        assembly = ScrollAssembly(first: first, scale: Int(scale.rounded()))
        startFrame = first
        panelsTried = []
        panelsScrolling = []
        partsDone = []
        previewSource = nil
        drivers = [:]
        startPositions = [:]
        setPositions = [:]
        askAt = first.height * Self.screensPerAsk
        screens = 1
        warning = nil
        preview = []
        previewedRows = 0
        previewPixels = 0
        previewFirst = Self.scaled(first.pixels[...], width: first.width, rows: first.height,
                                   toWidth: Int(Self.previewWidth * 2), height: nil, space: colorSpace)
        isRunning = true
        phase = .manual
        showWindows()
        watchKeys()
        timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
        if AXIsProcessTrusted() {
            if rect.height < Self.shortHeight {
                ScrollLog.line("short area: \(rect.height) pt < \(Self.shortHeight): warn")
                ask(.short)
            } else {
                startAutoScroll()
            }
        } else {
            phase = .manual
            // macOS's own prompt; once allowed, Auto-scroll works.
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
    }

    // MARK: Pictures

    /// While Kanif isn't scrolling: you may scroll yourself, the pictures follow.
    private func tick() async {
        guard isRunning, !busy, phase != .scrolling, let assembly else { return }
        busy = true
        defer { busy = false }
        guard let frame = await grab(), isRunning, phase != .scrolling else { return }
        let steps = assembly.add(frame)
        let step = steps[assembly.mainIndex]
        if steps.allSatisfy({ $0 == .still }) { return } // nothing moved: not worth a line every 50 ms
        ScrollLog.line("you scrolled: \(steps) → height \(assembly.height), lost in a row \(assembly.main.lostInARow)")
        ScrollLog.save(frame, "manual-\(step)")
        report(step)
    }

    private func grab() async -> ScrollFrame? {
        guard let filter, let config,
              let sample = try? await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config),
              let buffer = sample.imageBuffer else { return nil }
        // The screen's own profile, as ScreenCaptureKit labels the buffer (see ZoneSelector.frozenImage).
        if colorSpace == nil { colorSpace = CVImageBufferGetColorSpace(buffer)?.takeUnretainedValue() }
        return Self.frame(buffer, crop: crop)
    }

    private static func frame(_ buffer: CVPixelBuffer, crop: CGRect) -> ScrollFrame? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bw = CVPixelBufferGetWidth(buffer), bh = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let x0 = max(0, min(bw - 1, Int(crop.minX))), y0 = max(0, min(bh - 1, Int(crop.minY)))
        let w = max(1, min(bw - x0, Int(crop.width))), h = max(1, min(bh - y0, Int(crop.height)))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { dst in
            for y in 0..<h { memcpy(dst.baseAddress! + y * w * 4, base + (y0 + y) * stride + x0 * 4, w * 4) }
        }
        return ScrollFrame(width: w, height: h, pixels: pixels)
    }

    private func report(_ step: ScrollStitcher.Step) {
        guard let assembly else { return }
        screens = max(1, Int((Double(assembly.height) / Double(assembly.frameHeight)).rounded(.up)))
        switch step {
        case .lost where phase != .scrolling: warning = "Lost track: scroll back up a little"
        case .lost: break // Kanif goes back up by itself
        default: warning = nil
        }
        updatePreview()
        if assembly.isFull {
            ScrollLog.line("full (\(assembly.height) px): finish")
            finish()
        }
    }

    // MARK: Kanif scrolls

    private func startAutoScroll() {
        guard isRunning else { return }
        guard AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) else {
            phase = .manual
            return
        }
        warning = nil
        phase = .scrolling
        autoTask?.cancel()
        autoTask = Task { await autoScroll() }
    }

    /// What one run of steps keeps track of (a run: from Kanif starting to scroll to a question, the end,
    /// or a stop).
    private struct Run {
        /// Where the pointer was last put by Kanif, or left by you.
        var home = NSEvent.mouseLocation
        /// Steps in a row without new rows, and steps where a scroll bar was set but nothing moved, per part.
        var idle: [Int: Int] = [:], ignored: [Int: Int] = [:]
        /// 1, or less after getting lost (rule 6).
        var stepScale: CGFloat = 1
        var lostSteps = 0
        var count = 0
        /// What the window showed after the last step (rule 3 waits for it to change).
        var lastPicture: ScrollFrame?
        /// The content, scrolled with the wheel: how far it moved for what was sent, at the last steps that
        /// added rows (rule 4: steady, it tells how far a step goes).
        var ratios: [CGFloat] = []
        /// What was sent at the last step, in points, for the content (with the wheel).
        var sentToContent: CGFloat?
    }

    /// Steps until the end, a question or a stop. Each step: the parts to scroll; the mouse (rule 2); a
    /// scroll (rule 1); the window once the step is over (rule 3); the picture joined (rule 4); each part
    /// judged (rules 5 and 7); lost: back up (rule 6). The rules: Kanif-atelier/capture-defilante/conception.md.
    private func autoScroll() async {
        while busy { try? await Task.sleep(for: .milliseconds(10)) } // a picture of yours in flight
        guard let assembly else { return }
        var run = Run()
        // Rule 2: the pointer off the window while Kanif photographs.
        if NSMouseInRect(NSEvent.mouseLocation, appKitRect, false) { await park(&run.home) }
        run.lastPicture = await grab()
        ScrollLog.line("auto-scroll, steps of \(fullStep) pt, ask at \(askAt) px")
        while phase == .scrolling, !Task.isCancelled, isRunning, !assembly.isFull {
            let targets = nextTargets(assembly)
            if targets.isEmpty {
                ScrollLog.line("every part at its end: finish")
                finish()
                return
            }
            if assembly.height >= askAt {
                ScrollLog.line("height \(assembly.height) ≥ \(askAt): ask")
                ask(.long)
                return
            }
            guard await mouseIsFree(for: targets, &run) else { return }
            let amount = max(24, min(fullStep, scrollingPoints(assembly)) * run.stepScale)
            let scrolled = await scroll(targets, by: amount, &run)
            run.count += 1
            let partsBefore = assembly.parts.count
            guard let seen = await observe(after: run.lastPicture, expectMove: scrolled.expectMove, assembly) else {
                ScrollLog.line("step \(run.count): picture failed: stop scrolling")
                phase = .paused
                return
            }
            guard phase == .scrolling, !Task.isCancelled else { return }
            let steps = join(seen, assembly, partsBefore: partsBefore, settling: run.stepScale == 1,
                             expected: seen.sawMove ? scrolled.expected : [:])
            let mainStep = steps[assembly.mainIndex]
            run.lastPicture = seen.frame
            ScrollLog.line("step \(run.count): \(amount) pt on \(targets.map { $0.isMain ? "content" : "panel \($0.x)" }), \(seen.pictures) more pictures → \(steps), height \(assembly.height)")
            ScrollLog.save(seen.frame, "step\(run.count)-\(mainStep)")
            report(mainStep)
            guard isRunning else { return }
            if assembly.parts.count != partsBefore {
                ScrollLog.line("panels beside the content: \(assembly.parts.map { "\($0.isMain ? "content" : "panel") \($0.x)+\($0.width) px" })")
                continue // they're tried at the next step
            }
            judge(targets, steps, mainStep: mainStep, scrolled: scrolled, bounced: seen.bounced, &run)
            switch mainStep {
            case .lost:
                guard await recover(by: amount, assembly, &run) else {
                    ScrollLog.line("lost 3 times in a row: ask")
                    ask(.lost)
                    return
                }
            case .added:
                run.stepScale = 1
                run.lostSteps = 0
                if scrolled.usedWheel, let sent = run.sentToContent, sent > 0, seen.moved.isEmpty {
                    run.ratios.append(CGFloat(assembly.main.lastShift) / (sent * scale))
                }
            default: break
            }
        }
    }

    /// A step: half the part, at least 300 points (a short window otherwise takes forever), at most four
    /// fifths of it, so that two pictures always overlap.
    private var fullStep: CGFloat { min(rect.height * 0.8, max(rect.height / 2, 300)) }

    /// 70 % of what really scrolls on screen (a pinned header and a box over the bottom may hide much of the
    /// part: VS Code, Claude), so that two pictures always share enough. Unknown before the first move.
    private func scrollingPoints(_ assembly: ScrollAssembly) -> CGFloat {
        // Unknown before the first move: a third of the part (a banner and a bar may take much of a small one).
        assembly.main.scrollingRows.map { CGFloat($0) / scale * 0.7 } ?? rect.height / 3
    }

    /// Rule 5: a panel not tried yet is scrolled alone (if the content moves instead, it isn't a part of
    /// its own); otherwise the content and the panels that scroll along, until each is at its end.
    private func nextTargets(_ assembly: ScrollAssembly) -> [ScrollAssembly.Part] {
        if let untried = assembly.parts.first(where: { !$0.isMain && !panelsTried.contains($0.x) }) { return [untried] }
        return assembly.parts.filter { !partsDone.contains($0.x) && ($0.isMain || panelsScrolling.contains($0.x)) }
    }

    /// Rule 2: the mouse is yours. Kanif needs the pointer only to scroll with the wheel: if you've taken it,
    /// it waits until you let it rest. False if the capture stopped meanwhile.
    private func mouseIsFree(for targets: [ScrollAssembly.Part], _ run: inout Run) async -> Bool {
        let wheeled = targets.filter { if case .wheel = driver(for: $0) { true } else { false } }
        if hypot(NSEvent.mouseLocation.x - run.home.x, NSEvent.mouseLocation.y - run.home.y) > 6 {
            if !wheeled.isEmpty {
                ScrollLog.line("you took the mouse: waiting until it rests")
                await waitForMouseRest()
                guard phase == .scrolling, !Task.isCancelled, isRunning else { return false }
            }
            run.home = NSEvent.mouseLocation
        }
        // The wheel acts on the window in front where it's sent: if another one covers that spot (you've
        // brought it forward), Kanif waits rather than scroll it.
        if wheeled.contains(where: { !isInFront(at: point(of: $0)) }) {
            ScrollLog.line("the window is covered where Kanif scrolls: waiting")
            waiting = "Waiting: the window is covered"
            defer { waiting = nil }
            while wheeled.contains(where: { !isInFront(at: point(of: $0)) }) {
                try? await Task.sleep(for: .milliseconds(200))
                guard phase == .scrolling, !Task.isCancelled, isRunning else { return false }
            }
            run.home = NSEvent.mouseLocation
        }
        return true
    }

    /// Whether the captured window is the one in front at `point` (global top-left points): the first
    /// ordinary window there, Kanif's own aside.
    private func isInFront(at point: CGPoint) -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0, (info[kCGWindowOwnerPID as String] as? pid_t) != me,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0).contains(point) else { continue }
            return (info[kCGWindowNumber as String] as? CGWindowID) == windowID
        }
        return false
    }

    private struct Scrolled {
        var usedWheel = false
        /// Parts scrolled directly whose scroll bar was already at its end.
        var atEnd = Set<Int>()
        /// Something was asked to move: rule 3 waits for the window to show it.
        var expectMove = false
        /// How far each part scrolled directly was moved, in pixels, by its left edge (rule 4 places it there
        /// unless the pictures show otherwise).
        var expected: [Int: Int] = [:]
    }

    /// Rule 1: each part directly when its app allows it, with the wheel otherwise; the pointer off the
    /// window again after the wheel (rule 2).
    private func scroll(_ targets: [ScrollAssembly.Part], by amount: CGFloat, _ run: inout Run) async -> Scrolled {
        var result = Scrolled()
        for part in targets {
            if case .bar(let bar) = driver(for: part) {
                switch await moveBar(part, bar, by: amount) {
                case .moved(let points):
                    result.expectMove = true
                    result.expected[part.x] = Int((points * scale).rounded())
                    continue
                case .atEnd:
                    result.atEnd.insert(part.x)
                    continue
                case .unreadable: break // this time, the wheel
                }
            }
            result.usedWheel = true
            result.expectMove = true
            if part.isMain {
                run.sentToContent = amount
                // Rule 4: an app that has scrolled steadily (the last three steps within 2 %) will go as far.
                let recent = run.ratios.suffix(3)
                if recent.count == 3, let low = recent.min(), let high = recent.max(), high - low <= 0.02 * high {
                    result.expected[part.x] = Int((amount * scale * recent.reduce(0, +) / 3).rounded())
                }
            }
            guard await wheel(amount, at: point(of: part), home: &run.home) else { break }
        }
        if result.usedWheel { await park(&run.home) }
        return result
    }

    /// Rule 4: the picture joined; after a bounce at the end (rule 7), the end taken from the picture at
    /// rest; a part that got new rows while gliding moved during this step, whatever the last picture says.
    private func join(_ seen: Seen, _ assembly: ScrollAssembly, partsBefore: Int, settling: Bool,
                      expected: [Int: Int]) -> [ScrollStitcher.Step] {
        let steps = assembly.add(seen.frame, previous: seen.previous, expected: expected)
        guard assembly.parts.count == partsBefore else { return steps }
        let bounced = seen.bounced.union(zip(assembly.parts, steps).compactMap { if case .back = $1 { $0.x } else { nil } })
        if !bounced.isEmpty, settling { assembly.settle(on: seen.frame) }
        return zip(assembly.parts, steps).map { part, step in
            switch step {
            case .still, .small, .back: seen.moved.contains(part.x) ? .added(0) : step
            default: step
            }
        }
    }

    /// Rules 5 and 7, for each part scrolled this step: a panel tried alone scrolls along if it moved and
    /// the content didn't; a part is at its end when its scroll bar is (twice: a page may load more once
    /// at the bottom), when it bounced back, or after three steps without new rows (the wheel). A scroll
    /// bar set twice with nothing moving: that part goes to the wheel (rule 1).
    private func judge(_ targets: [ScrollAssembly.Part], _ steps: [ScrollStitcher.Step], mainStep: ScrollStitcher.Step,
                       scrolled: Scrolled, bounced: Set<Int>, _ run: inout Run) {
        guard let assembly else { return }
        let contentMoved: Bool = { if case .added = mainStep { true } else if case .lost = mainStep { true } else { false } }()
        for (part, step) in zip(assembly.parts, steps) where targets.contains(where: { $0.x == part.x }) {
            let name = part.isMain ? "content" : "panel \(part.x)"
            if !part.isMain, !panelsTried.contains(part.x) {
                panelsTried.insert(part.x)
                switch step {
                case .added, .small: if !contentMoved { panelsScrolling.insert(part.x) }
                default: break
                }
                ScrollLog.line("\(name) tried: \(step), content \(mainStep) → \(panelsScrolling.contains(part.x) ? "scrolls along" : "stays")")
                continue
            }
            if case .lost = step { continue }
            if bounced.contains(part.x), run.stepScale == 1 { // even if it overshot by a few new rows
                partsDone.insert(part.x)
                ScrollLog.line("\(name) bounced back: at its end")
                continue
            }
            if case .added = step {
                run.idle[part.x] = 0
                run.ignored[part.x] = 0
                continue
            }
            let direct: Bool = { if case .bar = drivers[key(part)] ?? .wheel { true } else { false } }()
            if direct, !scrolled.atEnd.contains(part.x) {
                run.ignored[part.x, default: 0] += 1
                if run.ignored[part.x]! >= 2 {
                    drivers[key(part)] = .wheel
                    ScrollLog.line("\(name): scroll bar set twice, nothing moved: the wheel from now on")
                }
                continue
            }
            run.idle[part.x, default: 0] += 1
            if run.idle[part.x]! >= (direct ? 2 : 3) {
                partsDone.insert(part.x)
                ScrollLog.line("\(name) at its end")
            }
        }
    }

    /// Rule 6: back up by the step, and steps half as long from there (halved again at each loss, down to an
    /// eighth). False after three lost steps in a row.
    private func recover(by amount: CGFloat, _ assembly: ScrollAssembly, _ run: inout Run) async -> Bool {
        run.lostSteps += 1
        guard run.lostSteps < 3 else { return false }
        ScrollLog.line("lost: back up \(amount) pt, then half steps")
        if let main = assembly.parts.first(where: { $0.isMain }), case .bar(let bar) = driver(for: main),
           await moveBar(main, bar, by: -amount) != .unreadable {
        } else {
            _ = await wheel(-amount, at: scrollPoint, home: &run.home)
            await park(&run.home)
        }
        run.stepScale = max(0.125, run.stepScale / 2)
        run.lastPicture = nil
        return true
    }

    /// While you use the mouse (Kanif needs it to scroll with the wheel), until it has rested 1.5 s. The
    /// capsule says so; Done and Esc stop the capture meanwhile.
    private func waitForMouseRest() async {
        waiting = "Waiting while you use the mouse"
        defer { waiting = nil }
        var last = NSEvent.mouseLocation, resting = Date()
        while phase == .scrolling, !Task.isCancelled, isRunning {
            try? await Task.sleep(for: .milliseconds(100))
            let now = NSEvent.mouseLocation
            if hypot(now.x - last.x, now.y - last.y) > 3 {
                last = now
                resting = Date()
            } else if Date().timeIntervalSince(resting) >= 1.5 {
                return
            }
        }
    }

    private struct Seen {
        /// The last picture, and the one before it when both show the same place (what changed between
        /// them moves by itself).
        var frame: ScrollFrame
        var previous: ScrollFrame?
        /// Parts that got new rows, and parts that came back down, while the content moved on by itself.
        var moved = Set<Int>(), bounced = Set<Int>()
        var pictures = 0
        /// A picture showed the content moving from before the step (not just the deadline passing).
        var sawMove = false
    }

    /// The window once a step is over. One rule for every app and every way of scrolling: the step is over
    /// when the content is at rest (at the same place in two pictures in a row; what plays may go on), has
    /// moved from where it was before the step, and can be joined to what Kanif has:
    /// - an app redraws a moment after it's scrolled (even after its scroll bar says it's there): until a
    ///   picture shows the move, unless nothing comes for 0.6 s (the end, or a scroll the app ignored);
    /// - an app may move on by itself (easing its scrolling, carrying it on like a flick): each picture is
    ///   added on the way, so that however far it goes, it's followed;
    /// - at rest but not joinable yet (pictures still fading in, loading): up to 1.2 s from the step;
    /// - 2 s at most in all.
    /// Pictures come every 40 ms or so (a picture takes longer than that to take).
    private func observe(after before: ScrollFrame?, expectMove: Bool, _ assembly: ScrollAssembly) async -> Seen? {
        let scale = Int(self.scale.rounded())
        let started = Date()
        guard let first = await grab() else { return nil }
        var seen = Seen(frame: first)
        var prints = ScrollStitcher.Prints(first, scale: scale)
        let beforePrints = before.map { ScrollStitcher.Prints($0, scale: scale) }
        var reached = !expectMove || before == nil
        let partsBefore = assembly.parts.count
        while Date().timeIntervalSince(started) < 2, phase == .scrolling, !Task.isCancelled {
            if !reached, let before, let beforePrints {
                reached = seen.frame != before && ScrollStitcher.locate(prints, against: beforePrints, known: assembly.main.known)?.shift != 0
            }
            try? await Task.sleep(for: .milliseconds(40))
            guard let next = await grab() else { break }
            seen.pictures += 1
            let nextPrints = ScrollStitcher.Prints(next, scale: scale)
            let elapsed = Date().timeIntervalSince(started)
            // At rest: the same picture, or one Kanif places right where the last one was, or one whose rows that
            // don't move by themselves are mostly the same. Moving on: one it places for sure elsewhere.
            // Neither (an animation over much of it): wait, adding nothing.
            let known = assembly.main.known
            let between = ScrollStitcher.locate(nextPrints, against: prints, sureOnly: true, known: known)
            let atRest = next == seen.frame || between?.shift == 0
                || ScrollStitcher.moved(from: prints, to: nextPrints, previous: nil, known: known) == false
            if atRest {
                if !reached && elapsed >= 0.6 { reached = true }
                if reached, assembly.canPlace(next, previous: seen.frame) || elapsed >= 1.2 {
                    // Whether the content really moved (rule 4 may then place it where it was sent): judged
                    // on what doesn't move by itself, the fixed parts aside.
                    seen.sawMove = beforePrints.map {
                        ScrollStitcher.moved(from: $0, to: nextPrints, previous: prints, known: assembly.main.known) == true
                    } ?? true
                    seen.previous = seen.frame
                    seen.frame = next
                    return seen
                }
            } else if between != nil, reached || before == nil, assembly.parts.count == partsBefore {
                // Moving on by itself: the picture before is added on the way.
                let glide = assembly.add(seen.frame)
                if assembly.parts.count == partsBefore {
                    for (part, step) in zip(assembly.parts, glide) {
                        switch step {
                        case .added: seen.moved.insert(part.x)
                        case .back: seen.bounced.insert(part.x)
                        default: break
                        }
                    }
                }
                ScrollLog.line("    gliding: \(glide)")
            }
            seen.frame = next
            prints = nextPrints
        }
        return seen
    }

    /// Where the wheel acts for a part: where the window was clicked for the content, the middle of a panel.
    private func point(of part: ScrollAssembly.Part) -> CGPoint {
        part.isMain ? scrollPoint : CGPoint(x: rect.minX + (CGFloat(part.x) + CGFloat(part.width) / 2) / scale, y: rect.midY)
    }

    private func key(_ part: ScrollAssembly.Part) -> String { part.isMain ? "main" : "\(part.x)" }

    /// How a part is scrolled, found the first time: its scroll area's bar, if its app lets Kanif set it.
    private func driver(for part: ScrollAssembly.Part?) -> ScrollDriver {
        guard let part else { return .wheel }
        if let known = drivers[key(part)] { return known }
        let found = ScrollDriver.find(at: point(of: part), pid: pid)
        drivers[key(part)] = found
        if case .bar(let bar) = found, let position = bar.position {
            startPositions[key(part)] = position.y
            setPositions[key(part)] = position.y
        }
        ScrollLog.line("\(part.isMain ? "content" : "panel \(part.x)") scrolled \(found)")
        return found
    }

    private enum BarMove: Equatable { case moved(CGFloat), atEnd, unreadable }

    /// Rule 1, directly: the part's scroll bar set `amount` points further (positive: down), from where Kanif
    /// last put it (an app may report its new position a moment later); its range is read each time (a page
    /// may grow at the bottom).
    private func moveBar(_ part: ScrollAssembly.Part, _ bar: ScrollBar, by amount: CGFloat) async -> BarMove {
        var position = bar.position
        if position == nil {
            try? await Task.sleep(for: .milliseconds(60))
            position = bar.position
        }
        guard let position else {
            ScrollLog.line("\(part.isMain ? "content" : "panel \(part.x)"): scroll bar unreadable")
            return .unreadable
        }
        let from = setPositions[key(part)] ?? position.y
        let target = max(0, min(position.range, from + amount))
        if abs(target - from) < 0.5 { return .atEnd }
        setPositions[key(part)] = target
        bar.scroll(to: target)
        ScrollLog.line("    scroll bar: from \(Int(from)) to \(Int(target)) of \(Int(position.range)) pt")
        return .moved(target - from)
    }

    /// Puts the pointer off the window, where the pictures don't see it: beside the window on its screen;
    /// when the window fills the screen, at the middle of the screen's left edge. Never at the top: in full
    /// screen, macOS brings the menu bar down there, and the app its toolbar, pushing the page down. What
    /// may come out on the left (the Dock, Stage Manager) goes over the window without changing it.
    private func park(_ home: inout NSPoint) async {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let w = NSRect(x: windowFrame.minX, y: top - windowFrame.maxY, width: windowFrame.width, height: windowFrame.height)
        let screen = NSScreen.screens.first { $0.frame.intersects(w) } ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let beside = [NSPoint(x: w.midX, y: w.minY - 24), NSPoint(x: w.maxX + 24, y: w.midY), NSPoint(x: w.minX - 24, y: w.midY)]
        let spot = beside.first { visible.contains($0) } ?? NSPoint(x: screen.frame.minX + 1, y: screen.frame.midY)
        let point = CGPoint(x: spot.x, y: top - spot.y)
        CGWarpMouseCursorPosition(point)
        // Moving the pointer doesn't tell the app: it would go on lighting up what was under it (a link, a
        // glow following the pointer over cards) in every picture.
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(30))
        home = NSEvent.mouseLocation
    }

    /// Puts the pointer at `point` and sends `amount` points of wheel there (positive: down), in ticks of 80
    /// points, as one gesture (began, changed…, ended, like a trackpad): an app that keeps sending a
    /// gesture's wheel to the view it started on (Chromium, Electron) then doesn't send the next part's to
    /// this one. The gesture ends after a pause, like fingers held still before lifting, so that an app
    /// doesn't carry the scroll on like a flick (the Finder). False if the mouse was moved meanwhile (or
    /// the task cancelled).
    private func wheel(_ amount: CGFloat, at point: CGPoint, home: inout NSPoint, watchMouse: Bool = true) async -> Bool {
        guard isInFront(at: point) else {
            ScrollLog.line("not scrolled: another window is in front at \(point)")
            return false
        }
        CGWarpMouseCursorPosition(point)
        // Moving the pointer doesn't tell the app; a page inside an app (VS Code, a web view) only takes
        // the wheel once it knows the pointer is over it.
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(30))
        home = NSEvent.mouseLocation
        func post(_ delta: CGFloat, phase: CGScrollPhase) {
            guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                      wheel1: Int32(delta.rounded()), wheel2: 0, wheel3: 0) else { return }
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            event.location = point
            event.post(tap: .cgSessionEventTap)
        }
        var sent: CGFloat = 0
        while sent < abs(amount) {
            guard !watchMouse || !Task.isCancelled && hypot(NSEvent.mouseLocation.x - home.x, NSEvent.mouseLocation.y - home.y) <= 6 else {
                ScrollLog.line("only \(sent) of \(amount) pt sent at \(point) (mouse moved or cancelled)")
                if sent > 0 { post(0, phase: .ended) }
                return false
            }
            // Ticks of 80 points, then halving towards the end, like fingers slowing down before they lift:
            // an app that carries a gesture on (the Finder) then has little speed to carry.
            let left = abs(amount) - sent
            let tick = left > 160 ? 80 : max(1, (left / 2).rounded(.up))
            post(amount > 0 ? -tick : tick, phase: sent == 0 ? .began : .changed)
            sent += tick
            try? await Task.sleep(for: .milliseconds(8))
        }
        try? await Task.sleep(for: .milliseconds(60))
        post(0, phase: .ended)
        return true
    }

    // MARK: Buttons

    private enum Question { case short, long, lost }
    /// Below this height (points), an area may show too little that moves beside its fixed bars and
    /// banners for Kanif to follow: it warns before scrolling (rule 8).
    static let shortHeight: CGFloat = 480
    /// The question on screen, if any.
    private var question: ScrollQuestion?
    /// PROTOTYPE testing: the answers to give by themselves, in order ("stop", "more", "end", "again").
    private var testAnswers: [String]?

    /// Kanif stops to ask in a macOS alert: before scrolling an area too short to follow reliably,
    /// every few screens whether to go on (very long pages, and pages that load more forever, like
    /// YouTube), and when it can't follow the page. The alert doesn't
    /// hold Kanif up while it waits (no modal loop): its buttons answer through `answer`. The capsule and
    /// the preview float above alerts, so they step aside while it shows.
    private func ask(_ question: Question) {
        phase = .asking
        capsule?.orderOut(nil)
        previewPanel?.orderOut(nil)
        let title: String, text: String, buttons: [String]
        switch question {
        case .short:
            title = "This area is short"
            text = "It's \(Int(rect.height)) points tall. Fixed bars and banners may leave Kanif too little moving content to follow. For a reliable capture, make the window taller first."
            buttons = ["Cancel", "Capture Anyway"]
        case .long:
            title = "This page keeps going"
            text = "Kanif has captured \(screens) screens. This page is very long, or loads more as you scroll."
            buttons = ["Stop Here", "\(Self.screensPerAsk) More Screens", "To the End"]
        case .lost:
            title = "Kanif lost its place"
            text = "This page changes too much as it scrolls (videos, animations), so Kanif can't tell how far it went. Keep the \(screens == 1 ? "screen" : "\(screens) screens") captured so far, or try again."
            buttons = ["Stop Here", "Try Again"]
        }
        let panel = ScrollQuestion()
        self.question = panel
        panel.show(title: title, text: text, buttons: buttons, over: appKitRect) { [weak self] index in
            self?.answer(question, index)
        }
        ScrollLog.line("alert \(question) shown (\(screens) screens): \(panel.state)")
        if var answers = testAnswers { // PROTOTYPE testing
            let given = answers.isEmpty ? "stop" : answers.removeFirst()
            testAnswers = answers
            let index = ["stop": 0, "more": 1, "again": 1, "end": 2][given].map { min($0, buttons.count - 1) } ?? 0
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                ScrollLog.line("test: answering \(given), \(panel.state)")
                panel.press(index)
            }
        }
    }

    private func answer(_ question: Question, _ index: Int) {
        self.question = nil
        ScrollLog.line("alert answered: button \(index + 1), running \(isRunning), phase \(phase)")
        guard isRunning, phase == .asking else { return }
        targetApp?.activate()
        capsule?.orderFrontRegardless()
        previewPanel?.orderFrontRegardless()
        switch (question, index) {
        case (.short, 0): cancel()
        case (.short, _): startAutoScroll()
        case (_, 0): finish()
        case (.long, 1): moreScreens()
        case (.long, _): toTheEnd()
        case (.lost, _): continueScrolling()
        }
    }

    func continueScrolling() { startAutoScroll() }

    func moreScreens() {
        guard let assembly else { return }
        askAt = assembly.height + assembly.frameHeight * Self.screensPerAsk
        startAutoScroll()
    }

    /// No more questions: Kanif goes on until the end (or the tallest picture it keeps, 30,000 pixels).
    func toTheEnd() {
        askAt = .max
        startAutoScroll()
    }

    func finish() {
        guard isRunning else { return }
        stop()
        guard let assembly, let m = model,
              let space = colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let image = assembly.image(colorSpace: space) else {
            ScrollLog.line("finish: no picture")
            ScrollLog.end()
            return
        }
        ScrollLog.line("finish: picture \(image.width)×\(image.height) px, parts \(assembly.parts.map { "\($0.x)+\($0.width): \($0.stitcher.height) px" })")
        if testAnswers != nil { ScrollLog.saveResult(image) } // PROTOTYPE testing
        testAnswers = nil
        self.assembly = nil
        Task { await returnToStart(assembly) }
        ScreenshotUI.playShutter()
        ScreenshotUI.show(image, scale: scale, folder: m.captureFolderURL)
    }

    func cancel() {
        ScrollLog.line("cancel")
        testAnswers = nil
        stop()
        let assembly = self.assembly
        self.assembly = nil
        Task { await returnToStart(assembly) }
    }

    /// Done or cancelled: each part goes back to where it was when the capture started, and the pointer to
    /// where the window was clicked. Some apps scroll less than they're sent (the Finder, about four
    /// fifths), so it goes by its pictures: up by the distance measured, then, until the picture matches
    /// the first one, by what's left, scaled by how much the app really scrolled. Needs Accessibility.
    private func returnToStart(_ assembly: ScrollAssembly?) async {
        defer { if !isRunning { ScrollLog.end() } } // unless another capture has begun meanwhile
        guard let assembly, let start = startFrame, AXIsProcessTrusted() else { return }
        try? await Task.sleep(for: .milliseconds(100)) // a step of auto-scroll may still be ending
        var home = NSEvent.mouseLocation
        for part in assembly.parts where part.stitcher.travelled != 0 {
            let name = part.isMain ? "content" : "panel \(part.x)"
            if case .bar(let bar) = drivers[key(part)] ?? .wheel, let start = startPositions[key(part)] {
                bar.scroll(to: start)
                ScrollLog.line("back to the start: \(name) set back to \(start) pt")
                continue
            }
            let crop = { (frame: ScrollFrame) in
                part.width == frame.width ? frame : ScrollAssembly.crop(frame, part.x, part.width)
            }
            let startPrints = ScrollStitcher.Prints(crop(start), scale: Int(scale.rounded()))
            // Up in gestures of a screen and a half at most (an app may not follow one very long gesture),
            // until the first picture is in sight; then by what's left, scaled by how much the app really
            // scrolls for what it's sent.
            guard isInFront(at: point(of: part)) else {
                ScrollLog.line("back to the start: \(name) left where it is, another window is in front")
                continue
            }
            var left = CGFloat(part.stitcher.travelled) / scale // points still to go up, as far as Kanif knows
            var ratio: CGFloat = 1
            let chunk = rect.height * 1.5
            // Back where it started only when the picture says so for sure (the fixed and pinned parts, the
            // same everywhere, don't count), or when going up moves nothing any more (the top).
            var last = await grab().map { ScrollStitcher.Prints(crop($0), scale: Int(scale.rounded())) }
            for _ in 0..<60 where abs(left) > 1 {
                let send = max(-chunk, min(chunk, left / ratio))
                _ = await wheel(-send, at: point(of: part), home: &home, watchMouse: false)
                guard let now = await settledPicture() else { break }
                let prints = ScrollStitcher.Prints(crop(now), scale: Int(scale.rounded()))
                if send > 0, let last, ScrollStitcher.locate(prints, against: last, known: part.stitcher.known)?.shift == 0,
                   ScrollStitcher.locate(prints, against: last, sureOnly: true, known: part.stitcher.known) != nil {
                    ScrollLog.line("back to the start: \(name) doesn't go up any more: at the top")
                    left = 0
                    break
                }
                last = prints
                guard let found = ScrollStitcher.locate(prints, against: startPrints, sureOnly: true, known: part.stitcher.known) else {
                    left = max(left - send * ratio, CGFloat(part.stitcher.frameHeight) / scale / 2) // not in sight yet
                    continue
                }
                let stillToGo = CGFloat(found.shift) / scale
                if abs(send) > 1, abs(left) <= chunk { ratio = min(2, max(0.3, (left - stillToGo) / send)) }
                left = stillToGo
                if abs(found.shift) <= 2 { left = 0 }
            }
            ScrollLog.line("back to the start: \(name) \(left) pt off")
        }
        if NSMouseInRect(NSEvent.mouseLocation, appKitRect, false) == false { CGWarpMouseCursorPosition(scrollPoint) }
    }

    /// A picture once the content no longer moves (at most about 1 s).
    private func settledPicture() async -> ScrollFrame? {
        guard var frame = await grab() else { return nil }
        var prints = ScrollStitcher.Prints(frame, scale: Int(scale.rounded()))
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(40))
            guard let next = await grab() else { break }
            let nextPrints = ScrollStitcher.Prints(next, scale: Int(scale.rounded()))
            let still = next == frame || ScrollStitcher.locate(nextPrints, against: prints)?.shift == 0
            frame = next
            prints = nextPrints
            if still { break }
        }
        return frame
    }

    private func stop() {
        isRunning = false
        question?.close()
        question = nil
        timer?.invalidate()
        timer = nil
        autoTask?.cancel()
        autoTask = nil
        keyMonitors.forEach(NSEvent.removeMonitor)
        keyMonitors = []
        hideWindows()
    }

    /// Return: Done, Esc: cancel. Keys typed in other apps only reach Kanif with the Accessibility
    /// permission; the capsule's buttons always work.
    private func watchKeys() {
        let handle: (NSEvent) -> Bool = { [weak self] event in
            guard let self, self.isRunning, self.phase != .asking else { return false } // the alert has the keys
            switch event.keyCode {
            case 53: ScrollLog.line("Esc"); self.cancel(); return true
            case 36, 76: ScrollLog.line("Return"); self.finish(); return true
            default: return false
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { event in
            Task { @MainActor in _ = handle(event) }
        }) { keyMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            MainActor.assumeIsolated { handle(event) } ? nil : event
        }) { keyMonitors.append(local) }
    }

    // MARK: Preview

    /// The rows of the content kept since last time, scaled to the preview's width and added below.
    private func updatePreview() {
        guard let stitcher = assembly?.main else { return }
        if previewSource != ObjectIdentifier(stitcher) { // panels were found: the content alone from now on
            previewSource = ObjectIdentifier(stitcher)
            preview = []
            previewedRows = 0
            previewPixels = 0
        }
        let kept = stitcher.keptRows
        let pw = Int(Self.previewWidth * 2)
        let target = Int((Double(kept) * Double(pw) / Double(stitcher.width)).rounded())
        let height = target - previewPixels
        guard height > 0, kept > previewedRows else { return }
        if let image = Self.scaled(stitcher.keptPixels(from: previewedRows), width: stitcher.width, rows: kept - previewedRows,
                                   toWidth: pw, height: height, space: colorSpace) {
            preview.append(PreviewSlice(id: preview.count, image: image))
        }
        previewedRows = kept
        previewPixels = target
    }

    private static func scaled(_ pixels: ArraySlice<UInt8>, width: Int, rows: Int, toWidth pw: Int, height: Int?,
                               space: CGColorSpace?) -> CGImage? {
        let space = space ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard rows > 0, let provider = CGDataProvider(data: Data(pixels) as CFData),
              let source = CGImage(width: width, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                   space: space, bitmapInfo: info, provider: provider, decode: nil,
                                   shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let ph = height ?? max(1, Int((Double(rows) * Double(pw) / Double(width)).rounded()))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: info.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: pw, height: ph))
        return ctx.makeImage()
    }

    // MARK: Windows

    private var appKitRect: NSRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return NSRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }

    private var appKitScrollPoint: NSPoint {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return NSPoint(x: scrollPoint.x, y: top - scrollPoint.y)
    }

    private func showWindows() {
        hideWindows()
        let area = appKitRect
        let screen = NSScreen.screens.first { NSMouseInRect(NSPoint(x: area.midX, y: area.midY), $0.frame, false) } ?? NSScreen.screens[0]
        let visible = screen.visibleFrame

        let frame = NSWindow(contentRect: area.insetBy(dx: -3, dy: -3), styleMask: .borderless, backing: .buffered, defer: false)
        frame.contentView = ScrollAreaFrameView()
        frame.isOpaque = false
        frame.backgroundColor = .clear
        frame.hasShadow = false
        frame.ignoresMouseEvents = true // the wheel goes through to the window
        frame.level = .statusBar
        frame.sharingType = .none
        frame.isReleasedWhenClosed = false
        frame.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        frame.orderFrontRegardless()
        frameWindow = frame

        let capsule = panel(NSHostingView(rootView: ScrollCaptureHUDView(session: self)))
        let size = capsule.frame.size
        let x = min(max(area.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        var origin = NSPoint(x: x, y: area.minY - size.height - 10)
        if origin.y < visible.minY { origin.y = area.maxY + 10 }
        if origin.y + size.height > visible.maxY { origin.y = area.minY + 16 } // inside, at the bottom
        if NSRect(origin: origin, size: size).insetBy(dx: -20, dy: -20).contains(appKitScrollPoint) {
            origin.y = area.maxY - size.height - 16 // not under the point the wheel acts on
        }
        capsule.setFrameOrigin(origin)
        capsule.orderFrontRegardless()
        self.capsule = capsule

        let previewView = ScrollPreviewView(session: self, height: min(area.height, 520))
        let previewPanel = panel(NSHostingView(rootView: previewView))
        let pw = previewPanel.frame.width
        var px = area.maxX + 12
        if px + pw > visible.maxX { px = area.minX - 12 - pw }
        if px < visible.minX { px = area.maxX - pw - 12 } // inside, on the right
        if NSRect(x: px, y: area.maxY - previewPanel.frame.height, width: pw, height: previewPanel.frame.height)
            .insetBy(dx: -20, dy: -20).contains(appKitScrollPoint) {
            px = area.minX + 12
        }
        previewPanel.setFrameOrigin(NSPoint(x: px, y: area.maxY - previewPanel.frame.height))
        previewPanel.orderFrontRegardless()
        self.previewPanel = previewPanel
    }

    private func panel(_ host: NSView) -> NSPanel {
        let size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = host
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.sharingType = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }

    private func hideWindows() {
        [frameWindow, capsule, previewPanel].forEach { $0?.orderOut(nil) }
        frameWindow = nil
        capsule = nil
        previewPanel = nil
    }

    /// Developer aid: a session in a given state, for the capsule's snapshot.
    static func preview(_ phase: Phase, screens: Int, warning: String? = nil) -> ScrollCapture {
        let s = ScrollCapture()
        s.phase = phase
        s.screens = screens
        s.warning = warning
        return s
    }
}

/// How Kanif scrolls a part of a window.
/// - `.bar`: through Accessibility, by setting the part's scroll bar, as if dragging it: the content moves
///   at once by exactly that much, without the pointer (nothing lights up under it, nothing glides on).
///   Apps built on AppKit (the Finder, Notes…) and WebKit (Safari, Mail…) allow it.
/// - `.wheel`: mouse wheel at the point, with the pointer there: for the others (Chrome, and apps built on
///   it: VS Code, Slack…), which don't show Accessibility a scroll bar.
enum ScrollDriver: CustomStringConvertible {
    case bar(ScrollBar)
    case wheel

    var description: String {
        switch self {
        case .bar: "directly, through its scroll bar"
        case .wheel: "with the wheel"
        }
    }

    /// The nearest scroll area around the element under `point` (global top-left points) with a scroll bar
    /// Kanif may set, and contents whose height is known.
    @MainActor static func find(at point: CGPoint, pid: pid_t) -> ScrollDriver {
        guard AXIsProcessTrusted() else { return .wheel }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success, var element = hit else { return .wheel }
        for _ in 0..<40 {
            if ScrollBar.string(element, kAXRoleAttribute) == kAXScrollAreaRole {
                if let bar = ScrollBar(area: element), bar.position != nil { return .bar(bar) }
                return .wheel
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let next = parent, CFGetTypeID(next) == AXUIElementGetTypeID() else { break }
            element = next as! AXUIElement
        }
        return .wheel
    }
}

/// A scroll area's vertical scroll bar, as Accessibility shows it: its value goes from 0 (top) to 1
/// (bottom); with the height of the contents and of the area, it gives the position in points.
struct ScrollBar {
    let area: AXUIElement
    let bar: AXUIElement

    init?(area: AXUIElement) {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(area, kAXVerticalScrollBarAttribute as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let bar = value as! AXUIElement
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(bar, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue else { return nil }
        self.area = area
        self.bar = bar
    }

    /// Where the contents are scrolled to (points from their top) and how far they can go.
    var position: (y: CGFloat, range: CGFloat)? {
        var contents: CFTypeRef?, value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(area, kAXContentsAttribute as CFString, &contents) == .success,
              let first = (contents as? [AXUIElement])?.first, let content = Self.size(first)?.height,
              let viewport = Self.size(area)?.height,
              AXUIElementCopyAttributeValue(bar, kAXValueAttribute as CFString, &value) == .success,
              let fraction = (value as? NSNumber)?.doubleValue else { return nil }
        let range = max(0, content - viewport)
        return (CGFloat(fraction) * range, range)
    }

    /// Scrolls the contents to `y` points from their top (kept within their range).
    func scroll(to y: CGFloat) {
        guard let position, position.range > 0 else { return }
        let fraction = max(0, min(1, y / position.range))
        AXUIElementSetAttributeValue(bar, kAXValueAttribute as CFString, NSNumber(value: Double(fraction)))
    }

    static func string(_ e: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    static func size(_ e: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &value) == .success, let value else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value as! AXValue, .cgSize, &size) ? size : nil
    }
}

/// A macOS alert that doesn't stop Kanif while it waits: its window shows like any alert, above the other
/// windows (a full-screen one too), with the pointer on its default button; a button, or Return for the
/// default one, answers.
@MainActor
final class ScrollQuestion: NSObject {
    private let alert = NSAlert()
    private var answered: ((Int) -> Void)?

    /// `area`: where the capture is (global AppKit points): the alert goes on that screen.
    func show(title: String, text: String, buttons: [String], over area: NSRect, answered: @escaping (Int) -> Void) {
        self.answered = answered
        alert.messageText = title
        alert.informativeText = text
        for (index, name) in buttons.enumerated() {
            let button = alert.addButton(withTitle: name)
            button.tag = index
            button.target = self
            button.action = #selector(pressed(_:))
        }
        alert.layout()
        let window = alert.window
        window.level = .modalPanel
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let screen = NSScreen.screens.first { $0.frame.intersects(area) } ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2,
                                      y: visible.minY + visible.height * 2 / 3 - window.frame.height / 2))
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if let button = alert.buttons.first {
            let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            let point = CGPoint(x: frame.midX, y: top - frame.midY)
            CGWarpMouseCursorPosition(point)
            CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
    }

    /// For the log: shown, in front (key), the pointer on the default button.
    var state: String {
        let window = alert.window
        let onDefault = alert.buttons.first.map { button in
            NSMouseInRect(NSEvent.mouseLocation, window.convertToScreen(button.convert(button.bounds, to: nil)), false)
        } ?? false
        return "visible \(window.isVisible), key \(window.isKeyWindow), pointer on default \(onDefault)"
    }

    /// PROTOTYPE testing: a button pressed as if clicked.
    func press(_ index: Int) {
        guard index < alert.buttons.count else { return }
        alert.buttons[index].performClick(nil)
    }

    func close() {
        answered = nil
        alert.window.orderOut(nil)
    }

    @objc private func pressed(_ sender: NSButton) {
        let answered = self.answered
        close()
        answered?(sender.tag)
    }
}

// MARK: - PROTOTYPE testing

extension ScrollCapture {
    /// With the file ~/Library/Logs/Kanif/Scrolling Capture/.test present (nobody else's business: it's
    /// for testing the prototype), the distributed notification "tools.kanif.scroll-test", its object
    /// "pid x y answers" (the point in global top-left points; answers like "more,end"), starts a capture
    /// of that app's window under the point, as if it had been clicked there, and answers the questions
    /// by itself. The tall picture is saved in the capture's log folder too.
    static func listenForTests(_ m: ToolboxModel) {
        DistributedNotificationCenter.default().addObserver(forName: .init("tools.kanif.scroll-test"), object: nil,
                                                            queue: .main) { note in
            let flag = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Logs/Kanif/Scrolling Capture/.test")
            guard FileManager.default.fileExists(atPath: flag.path), let words = (note.object as? String)?.split(separator: " ") else { return }
            // "resize pid title left top width height": the app's window whose title has `title` moved and
            // resized (points), and brought to the front.
            if words.first == "resize", words.count == 7, let pid = Int32(words[1]) {
                let n = words.dropFirst(3).compactMap { Double($0) }
                guard n.count == 4 else { return }
                MainActor.assumeIsolated { resize(pid: pid, titled: String(words[2]), to: CGRect(x: n[0], y: n[1], width: n[2], height: n[3])) }
                return
            }
            // "pid x y answers title": a capture at that point, only if the window there is in front and its
            // title has `title` (a test window, never one of the user's).
            guard words.count == 5, let pid = Int32(words[0]), let x = Double(words[1]), let y = Double(words[2]) else { return }
            let answers = words[3].split(separator: ",").map(String.init)
            MainActor.assumeIsolated {
                Task { await shared.test(pid: pid, point: CGPoint(x: x, y: y), answers: answers, titled: String(words[4]), model: m) }
            }
        }
    }

    private static func resize(pid: pid_t, titled title: String, to frame: CGRect) {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return }
        for window in windows {
            var name: CFTypeRef?
            guard AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &name) == .success,
                  (name as? String)?.contains(title) == true else { continue }
            var newOrigin = frame.origin, newSize = frame.size
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &newOrigin)!)
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &newSize)!)
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &newOrigin)!)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString) // in front of the app's other windows
            NSRunningApplication(processIdentifier: pid)?.activate()
            return
        }
    }

    private func test(pid: pid_t, point: CGPoint, answers: [String], titled title: String, model m: ToolboxModel) async {
        let skipped = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Kanif/Scrolling Capture/.skipped")
        func skip(_ why: String) { try? why.write(to: skipped, atomically: true, encoding: .utf8) }
        guard !isRunning else { return skip("a capture is running") }
        // The window in front at the point, whoever's it is (Kanif's own aside).
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        func bounds(_ info: [String: Any]) -> CGRect? {
            (info[kCGWindowBounds as String] as? [String: CGFloat]).map {
                CGRect(x: $0["X"] ?? 0, y: $0["Y"] ?? 0, width: $0["Width"] ?? 0, height: $0["Height"] ?? 0)
            }
        }
        guard let info = list.first(where: { info in
                  (info[kCGWindowLayer as String] as? Int) == 0 && (info[kCGWindowOwnerPID as String] as? Int32) != getpid()
                      && bounds(info)?.contains(point) == true
              }),
              (info[kCGWindowOwnerPID as String] as? Int32) == pid,
              let id = info[kCGWindowNumber as String] as? CGWindowID,
              let window = bounds(info) else { return skip("the window in front at \(point) isn't one of pid \(pid)") }
        // Its title, through Accessibility: the app's window with that frame.
        var value: CFTypeRef?
        let windows = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value) == .success
            ? value as? [AXUIElement] ?? [] : []
        let titles: [String] = windows.compactMap { w in
            var t: CFTypeRef?, p: CFTypeRef?, s: CFTypeRef?
            var origin = CGPoint.zero, size = CGSize.zero
            guard AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t) == .success,
                  AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &p) == .success,
                  AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &s) == .success,
                  AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size),
                  CGRect(origin: origin, size: size) == window else { return nil }
            return t as? String
        }
        guard titles.contains(where: { $0.contains(title) }) else {
            return skip("the window in front at \(point) isn't titled \(title)")
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let click = NSPoint(x: point.x, y: top - point.y)
        let zone = ScrollZones.zone(at: click, pid: pid).map { $0.intersection(NSRect(x: window.minX, y: top - window.maxY,
                                                                                      width: window.width, height: window.height)) }
        testAnswers = answers
        await start(windowID: id, pid: pid, window: window, zone: zone.flatMap { $0.width >= 40 && $0.height >= 40 ? $0 : nil },
                    click: click, model: m)
    }
}

/// The part of a window that scrolls under a point, as its app describes it to Accessibility: the
/// nearest scroll area around the element under the point. Nil without the permission, or when the
/// app doesn't say (then the whole window is used).
enum ScrollZones {
    @MainActor static func zone(at point: NSPoint, in window: ZoneSelector.ScreenWindow) -> NSRect? {
        zone(at: point, pid: window.ownerPID)
    }

    @MainActor static func zone(at point: NSPoint, pid: pid_t) -> NSRect? {
        guard AXIsProcessTrusted() else { return nil }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(top - point.y), &hit) == .success,
              var element = hit else { return nil }
        for _ in 0..<40 {
            if string(element, kAXRoleAttribute) == kAXScrollAreaRole, let f = frame(element), f.width >= 40, f.height >= 40 {
                return NSRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let next = parent, CFGetTypeID(next) == AXUIElementGetTypeID() else { break }
            element = next as! AXUIElement
        }
        return nil
    }

    private static func string(_ e: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    /// Global points, top-left origin.
    private static func frame(_ e: AXUIElement) -> CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }
}

/// The part's outline: white dashes over a faint dark line, like the selector's.
private final class ScrollAreaFrameView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
        path.lineWidth = 1.5
        NSColor.black.withAlphaComponent(0.35).setStroke()
        path.stroke()
        path.setLineDash([6, 4], count: 2, phase: 0)
        NSColor.white.setStroke()
        path.stroke()
    }
}

/// The long picture so far, shrunk, its newest end at the bottom.
struct ScrollPreviewView: View {
    @ObservedObject var session: ScrollCapture
    let height: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Preview").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                Text(session.screens == 1 ? "1 screen" : "\(session.screens) screens")
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
            }
            VStack(spacing: 0) {
                if session.preview.isEmpty, let first = session.previewFirst {
                    Image(decorative: first, scale: 2)
                } else {
                    ForEach(session.preview) { Image(decorative: $0.image, scale: 2) }
                }
            }
            .frame(width: ScrollCapture.previewWidth, height: height - 40, alignment: .bottom)
            .clipped()
        }
        .padding(10)
        .frame(width: ScrollCapture.previewWidth + 20)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.13).opacity(0.94)))
        .padding(4)
    }
}

struct ScrollCaptureHUDView: View {
    @ObservedObject var session: ScrollCapture

    var body: some View {
        HStack(spacing: 10) {
            Button { session.cancel() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.12)))
            }
            .buttonStyle(.plain)
            .help("Cancel (Esc)")

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(session.warning != nil ? KanifColor.orange.color : .white)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            .frame(width: 300, alignment: .leading)

            HStack(spacing: 8) { buttons }
                .frame(width: 236, alignment: .trailing) // the same width in every state
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(Color(white: 0.13).opacity(0.94))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
        .padding(4) // room for the window shadow
    }

    @ViewBuilder private var buttons: some View {
            switch session.phase {
            case .scrolling:
                button("Done", primary: true) { session.finish() }
            case .paused:
                button("Continue", symbol: "arrow.down") { session.continueScrolling() }
                button("Done", primary: true) { session.finish() }
            case .asking:
                EmptyView() // the alert asks; the capsule is hidden meanwhile
            case .manual:
                button("Auto-scroll", symbol: "arrow.down") { session.continueScrolling() }
                button("Done", primary: true) { session.finish() }
            }
    }

    private var screensText: String { session.screens == 1 ? "1 screen" : "\(session.screens) screens" }

    private var title: String {
        if let warning = session.warning { return warning }
        if let waiting = session.waiting { return waiting }
        switch session.phase {
        case .scrolling: return "Scrolling…"
        case .paused: return "Paused"
        case .asking: return "Waiting for your answer"
        case .manual: return "Scroll the window yourself"
        }
    }

    private var detail: String {
        if session.waiting != nil { return "\(screensText) · goes on by itself · Esc to stop" }
        switch session.phase {
        case .scrolling: return "\(screensText) · Return: done · Esc: cancel"
        case .paused: return "\(screensText) · scroll yourself, or Continue"
        case .asking: return "\(screensText) so far"
        case .manual: return "\(screensText) · or allow Kanif in Accessibility to scroll"
        }
    }

    private func button(_ title: String, symbol: String? = nil, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, primary ? 12 : 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(primary ? KanifColor.blue.color : Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }

    /// Developer aid: `Kanif --snapshot-scroll-hud file.png` renders the capsule in its states.
    @MainActor static func render(to path: String) {
        let sessions = [
            ScrollCapture.preview(.scrolling, screens: 3),
            ScrollCapture.preview(.asking, screens: 5),
            ScrollCapture.preview(.paused, screens: 7),
            ScrollCapture.preview(.paused, screens: 4, warning: "Lost track: scroll back up a little"),
            ScrollCapture.preview(.manual, screens: 1),
        ]
        let view = VStack(alignment: .leading, spacing: 10) {
            ForEach(sessions.indices, id: \.self) { ScrollCaptureHUDView(session: sessions[$0]) }
        }
        .padding(20)
        .background(Color(white: 0.9))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

// MARK: - Log (PROTOTYPE debugging)

/// Every Scrolling Capture writes what it does to ~/Library/Logs/Kanif/Scrolling Capture/<date>/log.txt,
/// with the pictures it gave the stitcher (PNG, at most 150, skipped when the disk falls behind), so a
/// bad result can be replayed exactly. Prototype only: to remove before it ships.
enum ScrollLog {
    nonisolated(unsafe) private static var folder: URL?
    nonisolated(unsafe) private static var file: FileHandle?
    nonisolated(unsafe) private static var start = Date()
    nonisolated(unsafe) private static var saved = 0
    nonisolated(unsafe) private static var pending = 0
    private static let queue = DispatchQueue(label: "Kanif.ScrollLog")
    /// Pictures are encoded apart, so that the log never waits for them (nor Kanif for the log).
    private static let pictures = DispatchQueue(label: "Kanif.ScrollLog.pictures")
    private static let counts = NSLock()

    static func begin() {
        counts.lock()
        defer { counts.unlock() }
        queue.sync {
            try? file?.close()
            let format = DateFormatter()
            format.dateFormat = "yyyy-MM-dd HH.mm.ss"
            let name = format.string(from: Date())
            let dir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Logs/Kanif/Scrolling Capture/\(name)", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("log.txt")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            folder = dir
            file = try? FileHandle(forWritingTo: url)
            start = Date()
            saved = 0
            pending = 0
        }
        line("Kanif \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"), Scrolling Capture")
    }

    static func line(_ text: String) {
        let t = String(format: "%8.3f  ", Date().timeIntervalSince(start))
        queue.async { file?.write(Data((t + text + "\n").utf8)) }
    }

    /// The picture, as given to the stitcher, numbered in order.
    static func save(_ frame: ScrollFrame, _ label: String) {
        counts.lock()
        let index: Int? = folder != nil && saved < 150 && pending < 3 ? { saved += 1; pending += 1; return saved }() : nil
        let folder = self.folder
        counts.unlock()
        guard let index, let folder else {
            line("  (picture \(label) not saved)")
            return
        }
        pictures.async {
            defer { counts.lock(); pending -= 1; counts.unlock() }
            let name = String(format: "%03d-", index) + label.replacingOccurrences(of: "/", with: "-") + ".png"
            let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            guard let provider = CGDataProvider(data: Data(frame.pixels) as CFData),
                  let image = CGImage(width: frame.width, height: frame.height, bitsPerComponent: 8, bitsPerPixel: 32,
                                      bytesPerRow: frame.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false,
                                      intent: .defaultIntent),
                  let dest = CGImageDestinationCreateWithURL(folder.appendingPathComponent(name) as CFURL,
                                                             "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
        }
    }

    /// PROTOTYPE testing: the tall picture, as result.png.
    static func saveResult(_ image: CGImage) {
        queue.async {
            guard let folder, let dest = CGImageDestinationCreateWithURL(folder.appendingPathComponent("result.png") as CFURL,
                                                                         "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
        }
    }

    static func end() {
        ScrollStitcher.trace = nil
        line("end")
        queue.async {
            try? file?.close()
            file = nil
        }
    }
}
