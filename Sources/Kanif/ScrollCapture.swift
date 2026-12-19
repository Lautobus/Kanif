import AppKit
import ApplicationServices
import ScreenCaptureKit
import SwiftUI

/// Scrolling Capture, "like Capture Window": the window under the pointer lights up (or only the part of
/// it that scrolls there, when its app says so through Accessibility); a click in it chooses it. Kanif then
/// scrolls it in one steady move, from where it is to the end, while it films the window (ScreenCaptureKit:
/// the window alone, so Kanif's capsule, frame and preview, and windows passing in front, are never in it).
/// Each picture of the film is joined as it comes (ScrollAssembly), and the tall picture goes to macOS's
/// thumbnail like any capture. The window goes back where it was.
/// The rules it follows, and their limits: Kanif-atelier/capture-defilante/conception.md.
/// Without the Accessibility permission, you scroll yourself and the film follows.
@MainActor
final class ScrollCapture: ObservableObject {
    static let shared = ScrollCapture()

    enum Phase { case scrolling, manual }

    @Published private(set) var phase: Phase = .scrolling
    @Published private(set) var screens = 1
    @Published private(set) var warning: String?
    /// Why Kanif is waiting, if it is: you're using the mouse it needs.
    @Published private(set) var waiting: String?
    @Published private(set) var preview: [PreviewSlice] = []
    @Published private(set) var previewFirst: CGImage?

    struct PreviewSlice: Identifiable {
        let id: Int
        let image: CGImage
    }

    static let previewWidth: CGFloat = 170
    /// How fast Kanif scrolls: screens (of the part captured) per second.
    static var screensPerSecond: CGFloat = 3

    private var engine: ScrollEngine?
    private var feed: WindowFeed?
    private var poster: ScrollPoster?
    /// The first picture: where to come back to at the end.
    private var startFrame: ScrollFrame?
    /// The part's scroll bar, when its app lets Kanif set it, and where it was: the way back.
    private var startBar: (bar: ScrollBar, y: CGFloat)?
    private var pid: pid_t = 0
    private var filter: SCContentFilter?
    private var config: SCStreamConfiguration?
    /// The part captured, in pixels of the window picture.
    private var crop: CGRect = .zero
    private var colorSpace: CGColorSpace?
    /// The part, in global points, top-left origin.
    private var rect: CGRect = .zero
    /// Where the window was clicked (global points, top-left origin).
    private var scrollPoint: CGPoint = .zero
    /// Where the pointer is while Kanif scrolls with the wheel: where you clicked across, a quarter of the
    /// way down the part (rows are kept further down, once the pointer's glow on them has gone).
    private var wheelPoint: CGPoint { CGPoint(x: scrollPoint.x, y: rect.minY + rect.height / 4) }
    /// Where your pointer was when the capture started: it goes back there.
    private var yourPointer: CGPoint?
    /// The whole window (global points, top-left origin).
    private var windowFrame: CGRect = .zero
    private var windowID: CGWindowID = 0
    private var scale: CGFloat = 2
    private var model: ToolboxModel?
    private var steering: Timer?
    private var steer = Steer()
    private var frameWindow: NSWindow?
    private var capsule: NSPanel?
    private var previewPanel: NSPanel?
    private var keyMonitors: [Any] = []
    private(set) var isRunning = false
    #if SCROLL_LAB
    /// Lab: the tall picture goes here instead of macOS's thumbnail; every picture of the film too.
    var labDelivered: ((CGImage?, ScrollCapture.Report) -> Void)?
    var labSamples: ((CMSampleBuffer) -> Void)?
    var labBar: ScrollBar?
    var labLog: ((String) -> Void)?
    /// Lab: the wheel allowed (he said yes to a test that takes his pointer); where the content ended up
    /// against the first picture once back (rows; 0: exactly where it started).
    var labAllowWheel = false
    var labBack: Int?
    private var labBegan = Date()
    #endif

    static func run(_ m: ToolboxModel) async {
        guard Capture.hasPermission(m), !shared.isRunning else { return }
        m.closePanel()
        try? await Task.sleep(for: KanifUI.clearOfScreen)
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
    func start(windowID: CGWindowID, pid: pid_t, window: CGRect, zone appKitZone: NSRect?, click: NSPoint,
               model m: ToolboxModel?) async {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let zone = appKitZone.map { CGRect(x: $0.minX, y: top - $0.maxY, width: $0.width, height: $0.height) } ?? window
        let app = NSRunningApplication(processIdentifier: pid)
        app?.activate()
        self.pid = pid
        try? await Task.sleep(for: KanifUI.appInFront) // the selector gone, the window's app in front
        await begin(windowID: windowID, window: window, zone: zone, click: CGPoint(x: click.x, y: top - click.y), model: m)
    }

    private func begin(windowID: CGWindowID, window: CGRect, zone: CGRect, click: CGPoint, model m: ToolboxModel?) async {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false),
              let scWindow = content.windows.first(where: { $0.windowID == windowID }) else {
            return
        }
        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let s = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = Int((filter.contentRect.width * s).rounded())
        config.height = Int((filter.contentRect.height * s).rounded())
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.queueDepth = 6
        // The part's scroll bar, when its app lets Kanif set it: the way to scroll it, and where it goes back.
        startBar = nil
        if AXIsProcessTrusted(), case .bar(let bar) = ScrollDriver.find(at: click, pid: pid), let y = bar.position?.y {
            startBar = (bar, y)
        }
        #if SCROLL_LAB
        if let labBar, let y = labBar.position?.y { startBar = (labBar, y) }
        #endif
        // The part inside the window's picture, in pixels; without its scroll bar along the right edge (the
        // knob shows while it scrolls, and would be left in pieces down the picture).
        var zone = zone
        if let bar = startBar?.bar.frame, bar.minX > zone.midX, bar.minX < zone.maxX {
            zone.size.width = bar.minX - zone.minX
        }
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
        // Rule 2: the pointer off the window, once, before the first picture: what's under it would light up.
        yourPointer = CGEvent(source: nil)?.location
        if NSMouseInRect(NSEvent.mouseLocation, appKitRect, false) { park() }
        guard let first = await grab() else {
            return
        }
        startFrame = first
        preview = []
        previewFirst = ScrollEngine.scaled(first.pixels[...], width: first.width, rows: first.height,
                                           toWidth: Int(Self.previewWidth * 2), height: nil, space: colorSpace)
        screens = 1
        warning = nil
        let engine = ScrollEngine(first: first, scale: Int(scale.rounded()), space: colorSpace,
                                  previewWidth: Int(Self.previewWidth * 2), crop: crop)
        engine.onPreview = { [weak self] slice, restart in
            guard let self else { return }
            if restart { preview = [] }
            preview.append(PreviewSlice(id: preview.count, image: slice))
        }
        self.engine = engine
        let feed = WindowFeed(crop: crop)
        let labTap: ((CMSampleBuffer) -> Void)? = {
            #if SCROLL_LAB
            return labSamples
            #else
            return nil
            #endif
        }()
        feed.onSample = { sample in
            labTap?(sample)
            engine.offer(sample)
        }
        self.feed = feed
        do {
            try await feed.start(filter: filter, configuration: config)
        } catch {
            self.engine = nil
            self.feed = nil
            return
        }
        isRunning = true
        #if SCROLL_LAB
        labBegan = Date()
        #endif
        steer = Steer()
        #if SCROLL_LAB
        if labDelivered == nil { showWindows() }
        #else
        showWindows()
        #endif
        watchKeys()
        steering = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.steerStep() }
        }
        if AXIsProcessTrusted() {
            startAutoScroll()
        } else {
            phase = .manual
            // macOS's own prompt; once allowed, Auto-scroll works.
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
    }

    // MARK: Pictures

    /// One picture of the part, at once (before the film starts, and to come back to the start).
    private func grab() async -> ScrollFrame? {
        guard let filter, let config,
              let sample = try? await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config),
              let buffer = sample.imageBuffer else { return nil }
        // The screen's own profile, as ScreenCaptureKit labels the buffer (see ZoneSelector.frozenImage).
        if colorSpace == nil { colorSpace = CVImageBufferGetColorSpace(buffer)?.takeUnretainedValue() }
        return WindowFeed.frame(buffer, crop: crop)
    }

    // MARK: Kanif scrolls

    func continueScrolling() { startAutoScroll() }

    private func startAutoScroll() {
        guard isRunning else { return }
        guard AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary) else {
            phase = .manual
            return
        }
        warning = nil
        phase = .scrolling
        #if SCROLL_LAB
        // The lab never uses the wheel: it would need your pointer.
        if labDelivered != nil, startBar == nil, !labAllowWheel {
            end("lab: no bar")
            return
        }
        #endif
        if poster == nil {
            let poster = ScrollPoster(point: wheelPoint, bar: startBar?.bar)
            engine?.scrolledSoFar = { [weak poster] in poster?.sentPath ?? 0 }
            self.poster = poster
        }
        steer = Steer()
        steer.started = Date()
        poster?.start()
    }

    /// How Kanif drives the scrolling, from what the film shows (rules 3, 6 and 7):
    /// - cruise: one steady speed, reached and left smoothly;
    /// - a picture it can't place: it holds still; still lost 0.5 s later, it goes back up slowly until it
    ///   finds its place again, then goes on at half speed for a moment;
    /// - the end: nothing moved for 0.5 s while it scrolled.
    private struct Steer {
        enum Mode { case cruise, hold(Date), back(Date) }
        var mode = Mode.cruise
        var started = Date()
        /// Until when it goes at half speed, after getting lost.
        var slowUntil = Date.distantPast
        /// The wheel: what was sent and how far the content had moved, at each look (the last second); how
        /// far it moves for what's sent while it scrolls freely (over 0.2 s); looks in a row where it moved
        /// far less.
        var looks: [(at: Date, sent: CGFloat, travelled: Int)] = []
        var follows: [CGFloat] = []
        var resisting = 0
        /// How far the content moves for what's sent, scrolling freely (the median of what was seen).
        var ratio: CGFloat? {
            guard follows.count >= 4 else { return nil }
            return follows.sorted()[follows.count / 2]
        }
    }

    private func steerStep() {
        guard isRunning, let engine else { return }
        let state = engine.state
        report(state)
        if state.full {
            end("full")
            return
        }
        guard phase == .scrolling, let poster else { return }
        let now = Date()
        // As fast as asked, but never more than a fifth of what scrolls on screen per picture joined: two
        // pictures joined in a row always share most of what they show.
        let scrollingPoints = CGFloat(state.scrollingRows ?? Int(rect.height * scale)) / scale
        let cruise = min(rect.height * Self.screensPerSecond, scrollingPoints * 0.2 / CGFloat(max(0.004, state.pace)))
        let sinceStart = now.timeIntervalSince(steer.started)
        let lastMoved = max(state.lastMoved ?? .distantPast, steer.started)
        switch steer.mode {
        case .cruise:
            // You have the mouse (the wheel waits for it): nothing to judge meanwhile.
            if poster.yours != nil {
                waiting = "Waiting while you use the mouse"
                steer.started = now
                return
            }
            waiting = nil
            // The end, with the wheel: the content no longer follows what's sent (a tenth of a second where it
            // moved less than a third of the usual). At the end of a page, an app stretches it a little for
            // each push, like a trackpad does: waiting for it to stop moving would push into the void.
            if poster.way == .wheel {
                let sent = poster.sentForward
                steer.looks.append((now, sent, state.travelled))
                steer.looks.removeAll { now.timeIntervalSince($0.at) > 1 }
                // Over the last 0.2 s: pictures are joined a moment after they're sent, sometimes a few at once.
                let before = steer.looks.last { now.timeIntervalSince($0.at) >= 0.2 }
                let sentNow = before.map { sent - $0.sent } ?? 0
                let movedNow = before.map { CGFloat(state.travelled - $0.travelled) / scale } ?? 0
                if sentNow > 40, movedNow >= 0, state.lostRun == 0 {
                    let follows = movedNow / sentNow
                    if let usual = steer.ratio, follows < usual / 3 {
                        steer.resisting += 1
                        if steer.resisting >= 2 {
                            end("the content no longer follows: \(follows) for \(usual)")
                            return
                        }
                    } else {
                        steer.resisting = 0
                        if sinceStart > 0.4 { steer.follows.append(follows) }
                    }
                }
            }
            // The end: the bar at its end and the content still; or nothing moved for 0.5 s (0.9 s at the
            // start: it may have been at its end already).
            let still = now.timeIntervalSince(lastMoved)
            if poster.atEnd && still > 0.25 || still > (state.lastMoved == nil || state.lastMoved! < steer.started ? 0.9 : 0.5) {
                end("still \(still) atEnd \(poster.atEnd)")
                return
            }
            // Lost for longer than a third of what scrolls on screen takes to pass: hold still.
            if state.lostRun > 0, let placed = state.lastPlaced, now.timeIntervalSince(placed) > Double(scrollingPoints * 0.35 / cruise) {
                poster.speed = 0
                steer.mode = .hold(now)
                return
            }
            // Slower while the page changes as it moves, never to a stop (a page that stops sends no new
            // picture, and what waits would never be looked at again): down to 30 % while rows wait to
            // settle, down to 15 % as what overlaps looks less alike (full speed from 85 %, 15 % at 55 %).
            let rowsWaiting = Double(state.heldBack) / Double(max(1, state.scrollingRows ?? 1))
            let forRows = rowsWaiting > 0.1 ? max(0.3, 1 - (rowsWaiting - 0.1) * 3) : 1
            let forLikeness = min(1, max(0.15, (state.likeness - 0.55) / 0.30))
            poster.speed = cruise * (now < steer.slowUntil ? 0.5 : 1) * CGFloat(min(forRows, forLikeness))
        case .hold(let since):
            if state.lostRun == 0 {
                steer.mode = .cruise
                steer.slowUntil = now.addingTimeInterval(1.5)
            } else if now.timeIntervalSince(since) > 0.5 {
                poster.speed = -cruise / 3
                steer.mode = .back(now)
            }
        case .back(let since):
            if state.lostRun == 0 {
                poster.speed = 0
                steer.mode = .cruise
                steer.slowUntil = now.addingTimeInterval(1.5)
            } else if now.timeIntervalSince(since) > 2.5 {
                warning = "Kanif lost its place: here is what it had"
                end("lost")
            }
        }
    }

    private func report(_ state: ScrollEngine.State) {
        screens = max(1, Int((Double(state.height) / Double(max(1, state.frameHeight))).rounded(.up)))
    }

    // MARK: The end

    /// Kanif stops scrolling, lets the window come to rest, and joins its last picture at rest (its
    /// bottom rows, held back while scrolling, come from it).
    /// How far the content moved for what the wheel sent, scrolling freely: the way back is measured with it.
    private var wheelRatio: CGFloat?

    private func end(_ why: String = "") {
        wheelRatio = steer.ratio
        #if SCROLL_LAB
        labLog?("end: \(why) · \(engine.map { "\($0.state)" } ?? "-") · sent \(poster?.sentForward ?? 0) atEnd \(poster?.atEnd ?? false)")
        #endif
        guard isRunning else { return }
        isRunning = false
        Task { await deliver() }
    }

    func finish() { end("finish") }

    private func deliver() async {
        steering?.invalidate()
        steering = nil
        poster?.stop()
        try? await Task.sleep(for: .milliseconds(150))
        await feed?.stop()
        feed = nil
        let last = await grab()
        let engine = self.engine
        self.engine = nil
        let image = await engine?.finish(on: last, space: colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!)
        closeUp()
        #if SCROLL_LAB
        if let labDelivered {
            let report = Report(engine: engine?.state, way: poster?.way, sent: poster?.sentForward ?? 0,
                                scrolled: Date().timeIntervalSince(labBegan))
            await returnToStart(engine)
            poster = nil
            try? await Task.sleep(for: .milliseconds(400))
            if let start = startFrame, let now = await grab() {
                let s = Int(scale.rounded())
                labBack = ScrollStitcher.locate(ScrollStitcher.Prints(now, scale: s), against: ScrollStitcher.Prints(start, scale: s))?.shift
            }
            labDelivered(image, report)
            return
        }
        #endif
        if let image, let m = model {
            ScreenshotUI.playShutter()
            ScreenshotUI.show(image, scale: scale, folder: m.captureFolderURL)
        }
        await returnToStart(engine)
        poster = nil
    }

    func cancel() {
        guard isRunning else { return }
        isRunning = false
        Task {
            steering?.invalidate()
            steering = nil
            poster?.stop()
            await feed?.stop()
            feed = nil
            let engine = self.engine
            self.engine = nil
            closeUp()
            await returnToStart(engine)
            poster = nil
        }
    }

    #if SCROLL_LAB
    struct Report {
        let engine: ScrollEngine.State?
        let way: ScrollPoster.Way?
        let sent: CGFloat
        let scrolled: Double
    }
    #endif

    /// Rule 9: back where the part was when the capture started. Directly, to the exact place, when its scroll
    /// bar can be set; otherwise up by the distance the film measured (scaled by how far the app scrolls
    /// for what it's sent), then by what's left, compared with the first picture.
    private func returnToStart(_ engine: ScrollEngine?) async {
        guard let poster else { return }
        defer {
            // The pointer, back where you had it, if the wheel moved it.
            if let yourPointer, poster.way == .wheel { CGWarpMouseCursorPosition(yourPointer) }
        }
        guard let engine, AXIsProcessTrusted(), let start = startFrame else { return }
        let travelled = engine.travelled
        guard travelled > 0 else { return }
        if poster.way == .bar, let startBar {
            startBar.bar.scroll(to: startBar.y)
            return
        }
        let s = Int(scale.rounded())
        // How far the content moves for what's sent, measured while it scrolled freely (not while it was
        // pushed against the end, where it barely moves).
        let ratio = min(2, max(0.5, wheelRatio ?? 1))
        // Up by a little less than the way down, so as not to pass the start (an app stretches a page past
        // its top too); then by what's left, as the pictures show it.
        await poster.glide(by: -CGFloat(travelled) / scale / ratio * 0.97, speed: rect.height * 6)
        let startPrints = ScrollStitcher.Prints(start, scale: s)
        for _ in 0..<3 {
            try? await Task.sleep(for: .milliseconds(150))
            guard let now = await grab() else { break }
            guard let found = ScrollStitcher.locate(ScrollStitcher.Prints(now, scale: s), against: startPrints, sureOnly: true) else { break }
            if abs(found.shift) <= 2 * s { break }
            // `shift` > 0: the content is still higher than at the start, it goes up by that much (and down
            // when it's lower).
            await poster.glide(by: -CGFloat(found.shift) / scale / ratio, speed: rect.height * 3)
        }
    }

    private func closeUp() {
        steering?.invalidate()
        steering = nil
        keyMonitors.forEach(NSEvent.removeMonitor)
        keyMonitors = []
        hideWindows()
    }

    /// Puts the pointer off the window, where the pictures don't see it: beside the window on its screen;
    /// when the window fills the screen, at the middle of the screen's left edge. Never at the top: in full
    /// screen, macOS brings the menu bar down there, and the app its toolbar, pushing the page down.
    private func park() {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let w = NSRect(x: windowFrame.minX, y: top - windowFrame.maxY, width: windowFrame.width, height: windowFrame.height)
        let screen = NSScreen.screens.first { $0.frame.intersects(w) } ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let beside = [NSPoint(x: w.midX, y: w.minY - 24), NSPoint(x: w.maxX + 24, y: w.midY), NSPoint(x: w.minX - 24, y: w.midY)]
        let spot = beside.first { visible.contains($0) } ?? NSPoint(x: screen.frame.minX + 1, y: screen.frame.midY)
        let point = CGPoint(x: spot.x, y: top - spot.y)
        CGWarpMouseCursorPosition(point)
        // Moving the pointer doesn't tell the app: it would go on lighting up what was under it.
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    /// Return: Done, Esc: cancel. Keys typed in other apps only reach Kanif with the Accessibility
    /// permission; the capsule's buttons always work.
    private func watchKeys() {
        let handle: (NSEvent) -> Bool = { [weak self] event in
            guard let self, self.isRunning else { return false }
            switch event.keyCode {
            case 53: self.cancel(); return true
            case 36, 76: self.finish(); return true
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
        let screen = Floating.screen(at: NSPoint(x: area.midX, y: area.midY))
        let visible = screen.visibleFrame

        let frame = Floating.window(ScrollAreaFrameView(), .outline, frame: area.insetBy(dx: -3, dy: -3)) // the wheel goes through
        frame.orderFrontRegardless()
        frameWindow = frame

        let capsule = Floating.window(NSHostingView(rootView: ScrollCaptureHUDView(session: self)), .control)
        let size = capsule.frame.size
        let x = min(max(area.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        var origin = NSPoint(x: x, y: area.minY - size.height - 10)
        if origin.y < visible.minY { origin.y = area.maxY + 10 }
        if origin.y + size.height > visible.maxY { origin.y = area.minY + 16 } // inside, at the bottom
        if NSRect(origin: origin, size: size).insetBy(dx: -20, dy: -20).contains(appKitScrollPoint) {
            origin.y = area.maxY - size.height - 16 // not under the point the scrolling is aimed at
        }
        capsule.setFrameOrigin(origin)
        capsule.orderFrontRegardless()
        self.capsule = capsule

        let previewView = ScrollPreviewView(session: self, height: min(area.height, 520))
        let previewPanel = Floating.window(NSHostingView(rootView: previewView), .control)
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

/// The film of the window: ScreenCaptureKit's stream of it, a picture each time it's drawn anew (up to 60 a
/// second). Each picture goes to `onSample`, on the stream's own queue.
final class WindowFeed: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let crop: CGRect
    var onSample: ((CMSampleBuffer) -> Void)?
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "tools.kanif.scroll.film", qos: .userInteractive)

    init(crop: CGRect) { self.crop = crop }

    func start(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws {
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let info = (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              sample.imageBuffer != nil else { return }
        onSample?(sample)
    }

    /// The part of a picture, as ScrollAssembly reads it.
    static func frame(_ buffer: CVPixelBuffer, crop: CGRect) -> ScrollFrame? {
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
}

/// Joins the film as it comes, on its own queue: always the newest picture (those that came while it was
/// busy are skipped: each one overlaps the last one kept by far). Rule 4, with one change for a film: the
/// rows that come into view are kept once they've reached the middle of what scrolls, not as they appear at
/// the bottom, so that what fades in or loads as it comes into view has had time to show.
final class ScrollEngine: @unchecked Sendable {
    struct State {
        var height = 0, frameHeight = 1
        var full = false
        /// The last picture where the content had moved, and the last one placed (new rows or not).
        var lastMoved: Date?, lastPlaced: Date?
        /// Pictures in a row that couldn't be placed.
        var lostRun = 0
        var scrollingRows: Int?
        var pictures = 0, joined = 0, lost = 0
        /// How long joining a picture takes, on average (seconds): the scrolling never goes faster than
        /// what can be followed.
        var pace: Double = 0.02
        /// How far the content has moved since the start, in pixels.
        var travelled = 0
        /// Rows that reached where they're kept but still change (pixels): Kanif slows down for them.
        var heldBack = 0
        /// The share of what overlapped that looked alike at the last move: low, the page changes as it
        /// moves (fading in, loading), and Kanif slows down for it.
        var likeness = 1.0
    }

    /// Share of what scrolls on screen that rows travel up before they're kept.
    static let held = 0.5

    private let assembly: ScrollAssembly
    private let queue = DispatchQueue(label: "tools.kanif.scroll.join", qos: .userInitiated)
    private let lock = NSLock()
    private var pending: CMSampleBuffer?
    private var draining = false
    private var done = false
    private var _state = State()
    private let space: CGColorSpace?
    private let previewWidth: Int
    private var previewedRows = 0, previewPixels = 0
    /// The stitcher the preview follows: the content's, which changes once if panels are found beside it.
    private var previewSource: ObjectIdentifier?
    /// How far Kanif has scrolled in all, both ways (points), when it scrolls: a picture can't have moved
    /// farther than that since the last one placed.
    var scrolledSoFar: (() -> CGFloat)?
    private var scrolledAtLastPlaced: CGFloat = 0
    private let scale: Int

    /// The newest rows of the content, shrunk for the preview, on the main thread; `true`: start again
    /// (the content was found to be narrower than the whole part).
    var onPreview: (@MainActor (CGImage, Bool) -> Void)?
    let crop: CGRect

    init(first: ScrollFrame, scale: Int, space: CGColorSpace?, previewWidth: Int, crop: CGRect) {
        assembly = ScrollAssembly(first: first, scale: scale)
        self.scale = scale
        self.space = space
        self.previewWidth = previewWidth
        self.crop = crop
        _state.height = first.height
        _state.frameHeight = first.height
    }

    var state: State { lock.withLock { _state } }
    var travelled: Int { queue.sync { assembly.main.travelled } }

    /// A picture of the film: kept as the newest, joined as soon as the queue is free.
    func offer(_ sample: CMSampleBuffer) {
        lock.lock()
        guard !done else { lock.unlock(); return }
        pending = sample
        _state.pictures += 1
        let start = !draining
        draining = true
        lock.unlock()
        if start { queue.async { self.drain() } }
    }

    private func drain() {
        while true {
            lock.lock()
            guard let sample = pending, !done else {
                draining = false
                lock.unlock()
                return
            }
            pending = nil
            lock.unlock()
            guard let buffer = sample.imageBuffer, let frame = WindowFeed.frame(buffer, crop: crop) else { continue }
            join(frame)
        }
    }

    private func join(_ frame: ScrollFrame) {
        guard frame.width == assembly.width, frame.height == assembly.frameHeight else { return }
        let began = Date()
        // The farthest the content can have moved since the last picture placed: what was scrolled since
        // (half as much again, an app may scroll more than it's sent), plus 120 points (a picture shows the
        // window a moment before it's joined).
        let scrolled = scrolledSoFar?()
        var within: ClosedRange<Int>?
        if let scrolled {
            let since: CGFloat = scrolled - scrolledAtLastPlaced
            let points: CGFloat = since * 1.5 + 120
            let reach = Int(points * CGFloat(scale))
            within = -reach...reach
        }
        let steps = assembly.add(frame, held: Self.held, within: within)
        if let scrolled, case .added = steps[assembly.mainIndex] { scrolledAtLastPlaced = scrolled }
        let took = Date().timeIntervalSince(began)
        let step = steps[assembly.mainIndex]
        let now = Date()
        lock.withLock {
            switch step {
            case .added, .small, .back:
                _state.lastMoved = now
                _state.lastPlaced = now
                _state.lostRun = 0
                _state.joined += 1
            case .still:
                _state.lastPlaced = now
                _state.lostRun = 0
            case .lost:
                _state.lastMoved = now
                _state.lostRun += 1
                _state.lost += 1
            }
            _state.pace = _state.pace * 0.8 + took * 0.2
            _state.travelled = assembly.main.travelled
            _state.heldBack = assembly.main.heldBack
            _state.likeness = assembly.main.likeness
            _state.height = assembly.height
            _state.full = assembly.isFull
            _state.scrollingRows = assembly.main.scrollingRows
        }
        if case .added = step { updatePreview() }
    }

    /// The last picture, at rest: joined, then the tall picture.
    func finish(on last: ScrollFrame?, space: CGColorSpace) async -> CGImage? {
        lock.withLock { done = true; pending = nil }
        return await withCheckedContinuation { continuation in
            queue.async {
                if let last, last.width == self.assembly.width, last.height == self.assembly.frameHeight {
                    self.assembly.rest(on: last)
                }
                continuation.resume(returning: self.assembly.image(colorSpace: space))
            }
        }
    }

    private func updatePreview() {
        let stitcher = assembly.main
        var restart = false
        if previewSource != ObjectIdentifier(stitcher) {
            restart = previewSource != nil
            previewSource = ObjectIdentifier(stitcher)
            previewedRows = 0
            previewPixels = 0
        }
        let kept = stitcher.keptRows
        let target = Int((Double(kept) * Double(previewWidth) / Double(stitcher.width)).rounded())
        let height = target - previewPixels
        // A slice every 40 preview pixels or so: not one image per picture of the film.
        guard height >= 40 || (height > 0 && previewPixels == 0), kept > previewedRows else { return }
        guard let image = Self.scaled(stitcher.keptPixels(from: previewedRows), width: stitcher.width, rows: kept - previewedRows,
                                      toWidth: previewWidth, height: height, space: space) else { return }
        previewedRows = kept
        previewPixels = target
        let onPreview = self.onPreview
        DispatchQueue.main.async { MainActor.assumeIsolated { onPreview?(image, restart) } }
    }

    static func scaled(_ pixels: ArraySlice<UInt8>, width: Int, rows: Int, toWidth pw: Int, height: Int?,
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
}

/// Scrolls a part of a window steadily, at `speed` points a second (positive: down), easing to each new
/// speed (about a tenth of a second), 120 times a second. Rule 1, two ways:
/// - `.bar`: directly, by setting the part's scroll bar through Accessibility (AppKit and WebKit apps: the
///   Finder, Safari, Mail…): the content goes exactly where Kanif puts it, without the pointer;
/// - `.wheel`: for the others (Chrome and the apps made with it: VS Code, Slack, Claude…), one long
///   trackpad gesture at the pointer, put once over the part and left still. If you take the mouse, Kanif
///   stops sending and waits until it has rested a second, then puts the pointer back and goes on.
/// macOS gives no way to aim scrolling at a window without the pointer: an app's views only take what
/// comes through the window under it.
final class ScrollPoster: @unchecked Sendable {
    enum Way: String { case bar, wheel }

    let way: Way
    private let bar: ScrollBar?
    private let point: CGPoint
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "tools.kanif.scroll.drive", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var _speed: CGFloat = 0
    private var current: CGFloat = 0
    private var remainder: CGFloat = 0
    private var _sentForward: CGFloat = 0
    private var _sent: CGFloat = 0
    /// The wheel: a gesture under way; the pointer put at `point`; when you last moved the mouse.
    private var inGesture = false
    private var pointerPlaced = false
    private var _yours: Date?
    /// The bar: where Kanif has put it (points from the top), how far it goes (read again now and then: a
    /// page may grow at the bottom), and whether it has reached the end.
    private var barY: CGFloat = 0
    private var barRange: CGFloat = 0
    private var rangeRead = DispatchTime(uptimeNanoseconds: 0)
    private var _atEnd = false

    /// The bar belongs to Kanif itself (the lab's test window): AppKit wants it set on the main thread.
    private let barIsOurs: Bool

    init(point: CGPoint, bar: ScrollBar?) {
        self.point = point
        self.bar = bar
        var owner: pid_t = 0
        if let bar { AXUIElementGetPid(bar.area, &owner) }
        barIsOurs = owner == getpid()
        way = bar == nil ? .wheel : .bar
        if let position = bar?.position {
            barY = position.y
            barRange = position.range
        }
    }

    var speed: CGFloat {
        get { lock.withLock { _speed } }
        set { lock.withLock { _speed = newValue } }
    }
    /// Points sent down, in all.
    var sentForward: CGFloat { lock.withLock { _sentForward } }
    /// Points sent, both ways, in all.
    var sentPath: CGFloat { lock.withLock { _sentPath } }
    private var _sentPath: CGFloat = 0
    /// The bar is at its end (nothing more below).
    var atEnd: Bool { lock.withLock { _atEnd } }
    /// You're using the mouse: since when (the wheel waits until it has rested a second).
    var yours: Date? { lock.withLock { _yours } }

    func start() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: .nanoseconds(1_000_000_000 / 120), leeway: .microseconds(500))
        var last = DispatchTime.now()
        timer.setEventHandler { [weak self] in
            let now = DispatchTime.now()
            let dt = min(0.05, Double(now.uptimeNanoseconds - last.uptimeNanoseconds) / 1e9)
            last = now
            self?.tick(dt, now)
        }
        self.timer = timer
        timer.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        let end = lock.withLock { () -> Bool in
            _speed = 0; current = 0; remainder = 0
            defer { inGesture = false }
            return inGesture
        }
        if end { post(0, .ended) }
    }

    /// Sends `points` (negative: up) at `speed`, slowing down on the last stretch, then stops.
    func glide(by points: CGFloat, speed: CGFloat) async {
        guard abs(points) >= 1 else { return }
        start()
        let target = lock.withLock { _sent } + points
        while true {
            let left = lock.withLock { target - _sent }
            if points > 0 ? left <= 0.5 : left >= -0.5 { break }
            lock.withLock { _speed = (points > 0 ? 1 : -1) * max(min(speed, abs(left) * 8), 120) }
            try? await Task.sleep(for: .milliseconds(8))
        }
        stop()
    }

    private func tick(_ dt: Double, _ now: DispatchTime) {
        if way == .wheel, !pointerIsOurs() { return }
        // How far the bar goes, read again now and then (a page may grow), outside the lock: for Kanif's own
        // window it's read on the main thread, which may be waiting for the lock.
        var range: CGFloat?
        if way == .bar, now.uptimeNanoseconds > rangeRead.uptimeNanoseconds + 300_000_000 {
            rangeRead = now
            let read = { [bar] in bar?.position?.range }
            range = barIsOurs ? DispatchQueue.main.sync(execute: read) : read()
        }
        lock.lock()
        if let range { barRange = range }
        current += (_speed - current) * CGFloat(1 - exp(-dt / 0.1))
        if abs(current) < 1, _speed == 0 { current = 0 }
        var whole: CGFloat
        if way == .bar {
            let next = max(0, min(barRange, barY + current * CGFloat(dt)))
            whole = next - barY
            _atEnd = next >= barRange - 0.5
            barY = next
        } else {
            let exact = current * CGFloat(dt) + remainder
            whole = exact.rounded(.towardZero)
            remainder = exact - whole
        }
        if whole != 0 {
            _sent += whole
            _sentPath += abs(whole)
            if whole > 0 { _sentForward += whole }
        }
        var phase: CGScrollPhase?
        if way == .wheel {
            if whole != 0 { phase = inGesture ? .changed : .began; inGesture = true }
            else if inGesture, _speed == 0, current == 0 { phase = .ended; inGesture = false }
        }
        let y = barY, barEnd = barRange
        lock.unlock()
        switch way {
        case .bar:
            if whole != 0, barEnd > 0, let bar {
                let set = { _ = AXUIElementSetAttributeValue(bar.bar, kAXValueAttribute as CFString, NSNumber(value: Double(y / barEnd))) }
                if barIsOurs { DispatchQueue.main.async(execute: set) } else { set() }
            }
        case .wheel:
            if let phase { post(whole, phase) }
        }
    }

    /// The wheel: the pointer at `point`, unless you've taken the mouse (then false, until it has rested a
    /// second: the pointer goes back and a new gesture starts).
    private func pointerIsOurs() -> Bool {
        let at = CGEvent(source: nil)?.location ?? point
        lock.lock()
        if !pointerPlaced {
            pointerPlaced = true
            lock.unlock()
            place()
            return true
        }
        guard hypot(at.x - point.x, at.y - point.y) > 4 else {
            _yours = nil
            lastSeen = nil
            lock.unlock()
            return true
        }
        let endGesture = inGesture
        inGesture = false
        current = 0
        remainder = 0
        var putBack = false
        if let seen = lastSeen, hypot(at.x - seen.x, at.y - seen.y) <= 2, let since = _yours {
            if Date().timeIntervalSince(since) > 1 { putBack = true; _yours = nil; lastSeen = nil }
        } else {
            _yours = Date()
            lastSeen = at
        }
        lock.unlock()
        if endGesture { post(0, .ended) }
        if putBack { place() }
        return false
    }
    private var lastSeen: CGPoint?

    private func place() {
        CGWarpMouseCursorPosition(point)
        // Moving the pointer doesn't tell the app; a page only takes the wheel once it knows the pointer is
        // over it.
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    private func post(_ delta: CGFloat, _ phase: CGScrollPhase) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                  wheel1: Int32(-delta), wheel2: 0, wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
        event.location = point
        event.post(tap: .cgSessionEventTap)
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
    /// The same area as the one lit while the window was chosen (ScrollZones.area).
    @MainActor static func find(at point: CGPoint, pid: pid_t) -> ScrollDriver {
        guard let area = ScrollZones.area(at: point, pid: pid, timeout: 0.3) else { return .wheel }
        if let bar = ScrollBar(area: area), bar.position != nil { return .bar(bar) }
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

    /// The scroll bar itself, in global points (top-left origin).
    var frame: CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(bar, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(bar, kAXSizeAttribute as CFString, &size) == .success,
              let position, let size else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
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


/// The part of a window that scrolls under a point, as its app describes it to Accessibility: the
/// nearest scroll area around the element under the point. Nil without the permission, or when the
/// app doesn't say (then the whole window is used).
enum ScrollZones {
    @MainActor static func zone(at point: NSPoint, in window: ZoneSelector.ScreenWindow) -> NSRect? {
        zone(at: point, pid: window.ownerPID)
    }

    /// Quick (0.15 s at most): it follows the pointer.
    @MainActor static func zone(at point: NSPoint, pid: pid_t) -> NSRect? {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        guard let area = area(at: CGPoint(x: point.x, y: top - point.y), pid: pid, timeout: 0.15), let f = frame(area) else { return nil }
        return NSRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
    }

    /// The nearest scroll area around the element under `point` (global top-left points), at least
    /// 40 points each way: the one lookup of both what lights up while a window is chosen and what
    /// is scrolled, so that they are the same part. `timeout`: how long the app may take to answer.
    @MainActor static func area(at point: CGPoint, pid: pid_t, timeout: Float) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success, var element = hit else { return nil }
        for _ in 0..<40 {
            if ScrollBar.string(element, kAXRoleAttribute) == kAXScrollAreaRole, let f = frame(element), f.width >= 40, f.height >= 40 {
                return element
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let next = parent, CFGetTypeID(next) == AXUIElementGetTypeID() else { break }
            element = next as! AXUIElement
        }
        return nil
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
        VStack(alignment: .leading, spacing: KanifUI.Space.s) {
            HStack {
                Text("Preview").font(.system(size: KanifUI.Size.secondary, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                Text(counted(session.screens, "screen"))
                    .font(.system(size: KanifUI.Size.small).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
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
        .padding(KanifUI.Space.s)
        .frame(width: ScrollCapture.previewWidth + 2 * KanifUI.Space.s)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.13).opacity(0.94)))
        .padding(4)
    }
}

struct ScrollCaptureHUDView: View {
    @ObservedObject var session: ScrollCapture

    var body: some View {
        // On Kanif's plate, as the recording capsule and the capture bar: light or dark with Kanif.
        HStack(spacing: KanifUI.Space.s) {
            SymbolButton(symbol: "xmark", help: "Cancel (Esc)", size: KanifUI.Glyph.small) { session.cancel() }

            VStack(alignment: .leading, spacing: KanifUI.Space.xxs) {
                Text(title)
                    .font(.system(size: KanifUI.Size.secondary, weight: .semibold))
                    .foregroundStyle(session.warning != nil ? KanifUI.errorColor : KanifUI.inkColor)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: KanifUI.Size.small).monospacedDigit())
                    .foregroundStyle(KanifUI.secondaryColor)
                    .lineLimit(1)
            }
            .frame(width: 300, alignment: .leading)

            HStack(spacing: KanifUI.Space.s) { buttons }
                .frame(width: 236, alignment: .trailing) // the same width in every state
        }
        .padding(.leading, KanifUI.Space.xs)
        .padding(.trailing, KanifUI.Space.s)
        .frame(height: KanifUI.Plate.height)
        .plate()
        .padding(KanifUI.Plate.shadowRoom)
    }

    @ViewBuilder private var buttons: some View {
            switch session.phase {
            case .scrolling:
                button("Done", primary: true) { session.finish() }
            case .manual:
                button("Auto-scroll", symbol: "arrow.down") { session.continueScrolling() }
                button("Done", primary: true) { session.finish() }
            }
    }

    private var screensText: String { counted(session.screens, "screen") }

    private var title: String {
        if let warning = session.warning { return warning }
        if let waiting = session.waiting { return waiting }
        switch session.phase {
        case .scrolling: return "Scrolling…"
        case .manual: return "Scroll the window yourself"
        }
    }

    private var detail: String {
        if session.waiting != nil { return "\(screensText) · goes on once the mouse rests · Esc to stop" }
        switch session.phase {
        case .scrolling: return "\(screensText) · Return: done · Esc: cancel"
        case .manual: return "\(screensText) · or allow Kanif in Accessibility to scroll"
        }
    }

    /// Kanif's buttons: blue for Done, what the capsule is for; soft gray for the others.
    private func button(_ title: String, symbol: String? = nil, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: KanifUI.Space.xs) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
        }
        .buttonStyle(KanifButtonStyle(prominent: primary))
    }

    /// Developer aid: `Kanif --snapshot-scroll-hud file.png` renders the capsule in its states.
    @MainActor static func render(to path: String) {
        let sessions = [
            ScrollCapture.preview(.scrolling, screens: 3),
            ScrollCapture.preview(.scrolling, screens: 4, warning: "Kanif lost its place: here is what it had"),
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
