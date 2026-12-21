import AppKit
import ApplicationServices
import ScreenCaptureKit
import SwiftUI

/// Scrolling Capture, "like Capture Window": the window under the pointer lights up (or only the part of it
/// that scrolls there, when its app says so through Accessibility); a click in it chooses it.
///
/// The capture itself is Ruban's (Ruban 0.6.1, in the Ruban folder, taken as it is): `Camera` films the
/// window with ScreenCaptureKit and joins each picture to the one before it (`WindowRibbon`, `Ribbon`);
/// `Glide` scrolls with plain wheel events where the pointer is, put once where you clicked; `NativePane`
/// and `Companion` scroll the panels beside it. This class drives them as Ruban's `Studio` does (`pulse`,
/// `receive`, `couple`, `advancePane`, `finish`, line for line). Kanif adds only: the window chosen with
/// its selector (and the part of it that lit up), its capsule and preview, the picture copied or saved as
/// the other captures' (the row's value, or its bar), and the window and the pointer back where they were.
/// Without the Accessibility permission, you scroll yourself and the film follows.
@MainActor
final class ScrollCapture: ObservableObject {
    static let shared = ScrollCapture()

    enum Phase { case scrolling, manual }

    @Published private(set) var phase: Phase = .scrolling
    @Published private(set) var screens = 1
    @Published private(set) var warning: String?
    /// What the capture is doing, as Ruban's status says it.
    @Published private(set) var status = "Connecting to the window…"
    /// The tall picture so far, shrunk (PreviewFeed): the rows joined, piece after piece, then the end still
    /// moving under them. Only the end that can show is kept.
    @Published private(set) var joined: [PreviewPiece] = []
    @Published private(set) var moving: CGImage?

    struct PreviewPiece: Identifiable {
        let id: Int
        let image: CGImage
    }

    /// The preview: the picture's width and its tallest, and its plate and the room for its shadow around it
    /// (points).
    nonisolated static let previewWidth = CGFloat(PreviewFeed.width) / 2
    nonisolated static let previewTallest: CGFloat = 520
    nonisolated static let previewChrome = 2 * (KanifUI.Space.s + KanifUI.Plate.shadowRoom)
    private(set) var isRunning = false

    // Ruban's capture (Studio's own state, same names).
    private let speed = 2400.0
    private var automatic = true
    private var camera: Camera?
    private var picked: SCWindow?
    /// The part filmed, in AppKit screen points.
    private var area = CGRect.zero
    private var timer: Timer?
    private let gesture = Glide()
    private var destination = NSPoint.zero
    private var retriedFocus = false
    private var noMovementAttempts = 0
    private var centers = [Double]()
    private var native = [NativePane]()
    private var companions = [Int: Companion]()
    private var triedTogether = false
    private var primaryAxis: NativePane?
    private var positions = [Int]()
    private var pending = [Int]()
    private var activePane = 0
    private var anyMotion = false
    private var established = false, didMove = false, blocked = false, paused = false
    private var lost = 0, back = 0
    private var lastGood = 0.0, started = 0.0, entered = 0.0, lastWindowCheck = 0.0
    private var anchor = NSPoint.zero
    private var slowdown = 1.0
    private var fallbackSince = 0.0
    private var readingHeight = 1
    private var latestFrame = 0.0
    private var movedPointer = false
    private var screenTop: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    // Kanif's own.
    private var model: ToolboxModel?
    /// What becomes of the picture: the row's value, or the bar's.
    private var result = CaptureResult.save
    /// Where your pointer was when the capture started: it goes back there.
    private var yourPointer: CGPoint?
    private var capsule: NSPanel?
    private var previewPanel: NSPanel?
    /// Where the preview may grow, once placed.
    private var previewRoom: (frame: CGRect, fromTop: Bool)?
    private var previewPlaced = false
    private var pieces = 0
    private var keyMonitors: [Any] = []

    static func run(_ m: ToolboxModel) async {
        guard Capture.hasPermission(m), !shared.isRunning else { return }
        m.closePanel()
        try? await Task.sleep(for: KanifUI.clearOfScreen)
        let selector = ZoneSelector.shared
        let setting = m.afterSelecting[.scroll]?.result
        selector.hoverZone = { point, window in ScrollZones.zone(at: point, in: window) }
        let chosen = await selector.selectWindow(setting == nil ? .ask : .scroll, scrolling: true)
        selector.hoverZone = nil
        guard let chosen, let click = selector.windowClick, let result = setting ?? selector.result else {
            m.reactivatePreviousApp()
            return
        }
        shared.result = result == .copy ? .copy : .save
        await shared.begin(windowID: chosen.windowID, zone: selector.windowZone, click: click, model: m)
    }

    /// The window chosen, the part of it that lit up (AppKit points; nil: the whole window), where it was
    /// clicked (AppKit points). Ruban's `begin`, from the window it would have picked.
    private func begin(windowID: CGWindowID, zone appKitZone: NSRect?, click: NSPoint, model m: ToolboxModel) async {
        guard let windows = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true).windows,
              let target = windows.first(where: { $0.windowID == windowID }) else {
            m.reactivatePreviousApp()
            return
        }
        model = m
        yourPointer = CGEvent(source: nil)?.location
        let window = target.frame // global points, top-left origin
        // The part that lit up, inside the window (top-left origin, from the window's corner); the whole
        // window when nothing lit up, as Ruban films it.
        var zone: CGRect?
        if let z = appKitZone {
            let local = CGRect(x: z.minX - window.minX, y: (screenTop - z.maxY) - window.minY, width: z.width, height: z.height)
                .intersection(CGRect(origin: .zero, size: window.size))
            if local.width >= 80, local.height >= 80, local.width < window.width - 2 || local.height < window.height - 2 { zone = local }
        }
        let filmed = zone.map { CGRect(x: window.minX + $0.minX, y: window.minY + $0.minY, width: $0.width, height: $0.height) } ?? window
        area = CGRect(x: filmed.minX, y: screenTop - filmed.maxY, width: filmed.width, height: filmed.height)
        automatic = AXIsProcessTrusted()
        let device = Camera()
        camera = device
        picked = target
        isRunning = true
        retriedFocus = false
        noMovementAttempts = 0
        pending = []; centers = []; anyMotion = false
        WindowTarget.raise(target)
        do {
            try await Task.sleep(nanoseconds: 220_000_000)
            movedPointer = false
            // Panels side by side (Ruban): only when the whole window is filmed.
            native = zone == nil ? NativePane.discover(target) : []
            companions = [:]; triedTogether = false; primaryAxis = nil
            device.setAreas(native.map(\.rect))
            positions = []
            // Where the wheel acts: where you clicked (Ruban: the window's text area, or its middle).
            destination = area.contains(click) ? click : NSPoint(x: area.midX, y: area.midY)
            device.focus((destination.x - area.minX) / area.width)
            blocked = false; established = false; didMove = false
            paused = false
            gesture.usePhases = false; fallbackSince = 0
            lastWindowCheck = 0; lost = 0; back = 0; entered = 0; slowdown = 1
            joined = []; moving = nil; screens = 1; warning = nil
            phase = automatic ? .scrolling : .manual
            status = "Connecting to the window…"
            device.read = { [weak self, weak device] info in
                guard let self, let device, self.camera === device else { return }
                self.receive(info)
            }
            device.problem = { [weak self, weak device] error in
                guard let self, let device, self.camera === device else { return }
                self.finish(why: error)
            }
            try await device.start(target, zone: zone)
            guard camera === device else { return }
            started = now
            showWindows()
            watchKeys()
            schedule(frequency: 60) { [weak self] in self?.pulse() }
            if !automatic {
                // macOS's own prompt; once allowed, Kanif scrolls by itself at the next capture.
                _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            }
        } catch {
            _ = await device.stop()
            camera = nil; picked = nil; isRunning = false
            m.reactivatePreviousApp()
        }
    }

    private func schedule(frequency: Double, _ block: @escaping @MainActor () -> Void) {
        timer?.invalidate()
        let t = Timer(timeInterval: 1 / frequency, repeats: true) { _ in
            MainActor.assumeIsolated { block() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Ruban's capture loop (Studio)

    private func receive(_ info: Reading) {
        latestFrame = now
        if !established {
            established = true; lastGood = now
            readingHeight = info.height
            centers = info.centers
            if centers.count != native.count { native = [] }
            activePane = info.active
            pending = centers.indices.filter { $0 != activePane }
            if centers.count > 1 {
                destination.x = area.minX + centers[activePane] * area.width
            }
            placePreview()
        }
        // Kanif: the preview follows the film, whatever the wheel does.
        if let update = info.preview { showPreview(update) }
        positions = info.offsets
        pending.removeAll { companions[$0]?.exhausted == true }
        if info.offsets.contains(where: { $0 > 0 }) { anyMotion = true }
        if info.active != activePane && automatic { return }
        screens = max(1, Int((Double(info.height) / Double(max(1, readingHeight))).rounded(.up)))
        lost = info.lost; back = info.back
        if info.delta != 0 {
            lastGood = now; didMove = true; anyMotion = true
            let ratio = Double(abs(info.delta)) / Double(max(100, readingHeight))
            slowdown = ratio > 0.21 ? max(0.16, slowdown * 0.70) : min(1.0, slowdown + 0.035)
        }
        if info.atLimit { finish(why: "Size limit reached: here is the part joined.") }
    }

    private func rest(_ message: String) {
        gesture.end(); entered = 0
        status = message
    }

    private func inFront(_ point: NSPoint, _ id: CGWindowID) -> Bool {
        let first = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        if first == Int(id) { return true }
        guard first <= 0, let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        let p = CGPoint(x: point.x, y: screenTop - point.y)
        for w in windows {
            guard let box = w[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: box), rect.contains(p),
                  (w[kCGWindowAlpha as String] as? Double ?? 0) > 0 else { continue }
            return (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id
        }
        return false
    }

    private func advancePane() -> Bool {
        guard !pending.isEmpty else { return false }
        gesture.end()
        activePane = pending.removeFirst()
        companions[activePane] = nil
        let x = centers[activePane]
        camera?.focus(x)
        destination = NSPoint(x: area.minX + x * area.width, y: area.maxY - area.height * 0.57)
        movedPointer = false; didMove = false; noMovementAttempts = 0
        fallbackSince = 0; entered = 0; lost = 0; back = 0; blocked = false
        lastGood = now; slowdown = 1; gesture.usePhases = false
        status = "Next panel"
        return true
    }

    // At the first gesture, look at the points of the window really in sight, once the selection is
    // closed and the app in front.
    private func couple(_ target: SCWindow) {
        guard !triedTogether, !pending.isEmpty else { return }
        triedTogether = true
        let p = NSEvent.mouseLocation
        let point = CGPoint(x: p.x, y: screenTop - p.y)
        primaryAxis = native.indices.contains(activePane) ? native[activePane] : NativePane.atPoint(point, in: target)
        var known = primaryAxis.map { [$0.bar] } ?? []
        for i in pending {
            let aim = NSPoint(x: area.minX + centers[i] * area.width, y: area.maxY - area.height * 0.52)
            guard inFront(aim, target.windowID) else { continue }
            let pt = CGPoint(x: aim.x, y: screenTop - aim.y)
            let bar = native.indices.contains(i) ? native[i] : NativePane.atPoint(pt, in: target)
            if let bar {
                if known.contains(where: { CFEqual($0, bar.bar) }) { continue }
                known.append(bar.bar)
            }
            companions[i] = Companion(index: i, point: pt, axis: bar)
        }
    }

    private func pulse() {
        guard let picked, let pid = picked.owningApplication?.processID else { return }
        if !established {
            if now - started > 4 { finish(why: "No picture came: check the window and the permissions.") }
            return
        }
        if now - lastWindowCheck > 0.35 {
            lastWindowCheck = now
            guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], picked.windowID) as? [[String: Any]],
                  let dict = list.first?[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: dict),
                  abs(frame.width - picked.frame.width) < 2, abs(frame.height - picked.frame.height) < 2,
                  abs(frame.minX - picked.frame.minX) < 2, abs(frame.minY - picked.frame.minY) < 2 else {
                finish(why: "The window moved or changed size: capture stopped."); return
            }
        }
        if (didMove || entered > 0 && now - entered > 0.55) && (lost >= 3 || (lost > 0 && now - lastGood > 0.32)) {
            rest("Lost track: scroll back up a little")
            blocked = true; return
        }
        if blocked {
            if lost == 0 { blocked = false } else { return }
        }
        if paused {
            if status == "Lost track: scroll back up a little" { status = "Paused · follows your scrolling" }
            return
        }
        if !automatic || !AXIsProcessTrusted() {
            rest(back > 0 ? "Going back · \(back) px already captured" : "Scroll the window yourself")
            return
        }
        if !movedPointer {
            let center = destination
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid && inFront(center, picked.windowID) && NSEvent.pressedMouseButtons == 0 {
                let point = CGPoint(x: center.x, y: screenTop - center.y)
                CGWarpMouseCursorPosition(point)
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cgSessionEventTap)
                movedPointer = true
                return
            }
            if !retriedFocus && now - started > 0.25 && now - started < 0.60 {
                retriedFocus = true
                WindowTarget.raise(picked)
            }
            if now - started < 0.88 { return }
            movedPointer = true
        }
        let pointer = NSEvent.mouseLocation
        let modifiers = NSEvent.modifierFlags.intersection([.command, .option, .control, .shift])
        guard area.insetBy(dx: 4, dy: 4).contains(pointer), NSEvent.pressedMouseButtons == 0,
              modifiers.isEmpty, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              inFront(pointer, picked.windowID) else {
            rest(NSWorkspace.shared.frontmostApplication?.processIdentifier != pid ? "Bring the chosen window to the front" : "Put the pointer in the window"); return
        }
        if entered == 0 || hypot(pointer.x - anchor.x, pointer.y - anchor.y) > 6 {
            gesture.end(); anchor = pointer; entered = now
            lastGood = now; status = "Keep the pointer still…"; return
        }
        guard now - entered >= 0.22 else { return }
        // With no move at all, try the gesture with phases once.
        if !didMove && !gesture.usePhases && now - entered > 0.75 {
            gesture.end()
            gesture.usePhases = true
            fallbackSince = now
        }
        if now - max(entered + 0.22, lastGood, fallbackSince) > (didMove ? 0.58 : 0.55) {
            // A last reading confirms the end, even if the last picture came before the native scroll bar's answer.
            pending.removeAll { companions[$0]?.exhausted == true || (positions[$0] > 0 && (companions[$0]?.axis?.value ?? 0) >= 0.999999) }
            if advancePane() { return }
            if anyMotion {
                finish(why: "")
                return
            }
            if noMovementAttempts == 0 && centers.count <= 1 {
                noMovementAttempts += 1
                gesture.end()
                gesture.usePhases = false
                destination = NSPoint(x: area.minX + area.width * 0.62, y: area.maxY - area.height * 0.34)
                movedPointer = false
                entered = 0
                return
            }
            paused = true
            rest("Nothing moves: scroll by hand")
            return
        }
        let progress = centers.count > 1 ? " · " + String(centers.count - pending.count) + "/" + String(centers.count) : ""
        status = lost > 0 && didMove ? "Joining…" : "Scrolling…" + progress
        // Not too many rows at once while a slow app draws.
        let age = now - latestFrame
        let lagFactor = !didMove || age < 0.054 ? 1.0 : max(0.12, 0.054 / age)
        let ramp = min(1.0, 0.38 + max(0, now - entered - 0.22) * 6)
        let rate = min(speed, area.height * 6.0) * slowdown * lagFactor * ramp * (lost > 0 && didMove ? 0.15 : 1)
        if !triedTogether && !pending.isEmpty { couple(picked) }
        if !companions.isEmpty && (age < 0.15 || !didMove) && lost == 0 {
            let scale = camera?.pixelScale ?? 1
            for i in pending {
                guard let c = companions[i], inFront(NSPoint(x: c.point.x, y: screenTop - c.point.y), picked.windowID) else { continue }
                c.update(now: now, pixels: positions[i], rate: rate * Double(scale), height: readingHeight, pid: pid, id: picked.windowID)
            }
        }
        gesture.move(to: CGPoint(x: pointer.x, y: screenTop - pointer.y), owner: pid, speed: rate, time: now)
    }

    // MARK: The end

    func finish() { finish(why: "") }
    func cancel() { finish(why: "", discard: true) }

    /// Ruban's `finish`: the film stops, the tall picture is put together. Then Kanif's: the picture copied or
    /// to macOS's thumbnail, as the row or the bar said (unless cancelled), the window back where it was, the
    /// pointer too.
    private func finish(why: String = "", discard: Bool = false) {
        guard let device = camera, let target = picked else { return }
        camera = nil
        gesture.end(); timer?.invalidate(); timer = nil
        native = []; companions = [:]; primaryAxis = nil
        closeUp()
        picked = nil
        let travelled = (positions.indices.contains(activePane) ? positions[activePane] : 0) - back
        let sent = gesture.sent
        Task {
            let image = await device.stop()
            if !discard, let image, let m = model {
                Capture.deliver(image.image, scale: device.pixelScale, result, m)
            }
            await returnToStart(Self.pointsBack(travelled: travelled, scale: device.pixelScale, sent: sent), target: target)
            isRunning = false
        }
    }

    /// How far to scroll back up, in points of wheel: what the film measured (`travelled`, pixels), converted
    /// with how far the content moved for what was sent (`sent`, points): an app may scroll less or more than
    /// it's sent (the Finder, about four fifths). Within half and twice; one for one when nothing was sent.
    nonisolated static func pointsBack(travelled: Int, scale: CGFloat, sent: Int) -> Int {
        let moved = CGFloat(travelled) / max(1, scale)
        guard moved > 0 else { return 0 }
        guard sent > 0 else { return Int(moved.rounded()) }
        let ratio = min(2, max(0.5, moved / CGFloat(sent)))
        return Int((moved / ratio).rounded())
    }

    /// The window back where it was (Kanif): up by `points` of wheel, with the same plain events as Ruban's,
    /// where the pointer is, if it's still in the window and the window in front; then the pointer back where
    /// you had it.
    private func returnToStart(_ points: Int, target: SCWindow) async {
        defer { if let yourPointer, movedPointer { CGWarpMouseCursorPosition(yourPointer) } }
        guard automatic, AXIsProcessTrusted(), points > 0 else { return }
        let pointer = NSEvent.mouseLocation
        guard area.insetBy(dx: 4, dy: 4).contains(pointer), inFront(pointer, target.windowID) else { return }
        let location = CGPoint(x: pointer.x, y: screenTop - pointer.y)
        var left = points
        while left > 0 {
            let amount = min(left, 90)
            left -= amount
            guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(amount), wheel2: 0, wheel3: 0) else { break }
            e.location = location
            e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            e.post(tap: .cgSessionEventTap)
            try? await Task.sleep(for: .milliseconds(8))
        }
    }

    private func closeUp() {
        keyMonitors.forEach(NSEvent.removeMonitor)
        keyMonitors = []
        [capsule, previewPanel].forEach { $0?.orderOut(nil) }
        capsule = nil
        previewPanel = nil
        previewRoom = nil
        previewPlaced = false
    }

    /// Return: Done, Esc: cancel. Keys typed in other apps only reach Kanif with the Accessibility
    /// permission; the capsule's buttons always work.
    private func watchKeys() {
        let handle: (NSEvent) -> Bool = { [weak self] event in
            guard let self, self.camera != nil else { return false }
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

    /// No Accessibility yet: macOS's prompt (the capture goes on following your scrolling).
    func continueScrolling() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    // MARK: Windows

    /// The capsule below the part filmed (above it, or inside at the bottom, when there's no room); never over
    /// the point where the wheel acts: the wheel goes to the window under the pointer, and Ruban checks that
    /// it's the one chosen. The preview comes with the first picture (`placePreview`).
    private func showWindows() {
        closeUp()
        let screen = Floating.screen(at: NSPoint(x: area.midX, y: area.midY))
        let visible = screen.visibleFrame

        let capsule = Floating.window(NSHostingView(rootView: ScrollCaptureHUDView(session: self)), .control)
        let size = capsule.frame.size
        let x = min(max(area.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        var origin = NSPoint(x: x, y: area.minY - size.height - 10)
        if origin.y < visible.minY { origin.y = area.maxY + 10 }
        if origin.y + size.height > visible.maxY { origin.y = area.minY + 16 } // inside, at the bottom
        if NSRect(origin: origin, size: size).insetBy(dx: -20, dy: -20).contains(destination) {
            origin.y = area.maxY - size.height - 16
        }
        capsule.setFrameOrigin(origin)
        capsule.orderFrontRegardless()
        self.capsule = capsule
        placePreview()
    }

    // MARK: Preview

    /// Once the capsule is up and the first picture has said where the film's panels are: the preview's place,
    /// clear of every point where the wheel may act (where you clicked, the panels' middles, Ruban's second
    /// try) and of the capsule.
    private func placePreview() {
        guard !previewPlaced, established, let capsule else { return }
        previewPlaced = true
        let x = { (c: Double) in self.area.minX + c * self.area.width }
        var avoid = [destination, NSPoint(x: x(0.62), y: area.maxY - area.height * 0.34)]
        for c in centers {
            avoid += [0.52, 0.57].map { NSPoint(x: x(c), y: area.maxY - area.height * $0) } + [NSPoint(x: x(c), y: destination.y)]
        }
        let visible = Floating.screen(at: NSPoint(x: area.midX, y: area.midY)).visibleFrame
        guard let room = Self.previewSlot(width: Self.previewWidth + Self.previewChrome, area: area, visible: visible, avoid: avoid,
                                          capsule: capsule.frame, tallest: Self.previewTallest + Self.previewChrome) else { return }
        let host = NSHostingView(rootView: ScrollPreviewView(session: self))
        host.sizingOptions = [] // its size is the one set here, as it grows
        let start = NSRect(x: room.frame.minX, y: room.fromTop ? room.frame.maxY - Self.previewChrome : room.frame.minY,
                           width: room.frame.width, height: Self.previewChrome)
        previewPanel = Floating.window(host, .control, frame: start)
        previewRoom = room
        fitPreview()
    }

    /// Kanif: the tall picture so far in the preview (see PreviewFeed); the pieces above what can show go.
    private func showPreview(_ update: PreviewFeed.Update) {
        if update.restart { joined = [] }
        if let added = update.added {
            pieces += 1
            joined.append(PreviewPiece(id: pieces, image: added))
        }
        moving = update.live
        var room = Int(Self.previewTallest) * 2 - (moving?.height ?? 0)
        var first = joined.count
        while first > 0 && room > 0 {
            first -= 1
            room -= joined[first].image.height
        }
        if first > 0 { joined.removeFirst(first) }
        fitPreview()
    }

    /// The preview as tall as its picture, up to the room it has: it grows from its top down (or from its bottom
    /// up, low in the window), and shows when there's a picture.
    private func fitPreview() {
        guard let panel = previewPanel, let room = previewRoom else { return }
        let picture = CGFloat(joined.reduce(0) { $0 + $1.image.height } + (moving?.height ?? 0)) / 2
        guard picture > 0 else { return }
        let height = min(room.frame.height, (picture + Self.previewChrome).rounded(.up))
        var frame = panel.frame
        if abs(frame.height - height) >= 1 {
            if room.fromTop { frame.origin.y = frame.maxY - height }
            frame.size.height = height
            panel.setFrame(frame, display: true)
        }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// Where the preview goes (AppKit points): beside the part filmed when it fits there, else inside it, in the
    /// corner where it can be the tallest without covering a point where the wheel acts (`avoid`) or the capsule.
    /// `fromTop`: it grows down from the frame's top, else up from its bottom. nil: no room anywhere.
    nonisolated static func previewSlot(width: CGFloat, area: CGRect, visible: CGRect, avoid: [CGPoint], capsule: CGRect,
                                        tallest: CGFloat) -> (frame: CGRect, fromTop: Bool)? {
        let gap: CGFloat = 8, clear: CGFloat = 24
        let top = min(area.maxY, visible.maxY), bottom = max(area.minY, visible.minY)
        let fits = { (x: CGFloat) in x >= visible.minX && x + width <= visible.maxX }
        // How tall it can be at `x`, from `edge` towards `limit`.
        func room(_ x: CGFloat, _ edge: CGFloat, _ fromTop: Bool, _ limit: CGFloat) -> CGFloat {
            var room = min(tallest, fromTop ? edge - limit : limit - edge)
            for p in avoid where p.x > x - clear && p.x < x + width + clear {
                if fromTop, p.y < edge + clear { room = min(room, edge - p.y - clear) }
                if !fromTop, p.y > edge - clear { room = min(room, p.y - edge - clear) }
            }
            let c = capsule.insetBy(dx: -gap, dy: -gap)
            if !capsule.isEmpty, c.maxX > x, c.minX < x + width {
                if fromTop, c.minY < edge { room = min(room, edge - c.maxY) }
                if !fromTop, c.maxY > edge { room = min(room, c.minY - edge) }
            }
            return room
        }
        // Beside, from the top of the part filmed down.
        for x in [area.maxX + gap, area.minX - gap - width] where fits(x) {
            let r = room(x, top, true, visible.minY)
            if r >= 200 { return (CGRect(x: x, y: top - r, width: width, height: r), true) }
        }
        // Inside: from the top, then from the bottom, on the right, then on the left; the tallest.
        var best: (frame: CGRect, fromTop: Bool)?
        for fromTop in [true, false] {
            for x in [area.maxX - gap - width, area.minX + gap] where fits(x) {
                let edge = fromTop ? top - gap : bottom + gap
                let r = room(x, edge, fromTop, fromTop ? bottom + gap : top - gap)
                if r >= 120, r > best?.frame.height ?? 0 {
                    best = (CGRect(x: x, y: fromTop ? edge - r : edge, width: width, height: r), fromTop)
                }
            }
        }
        return best
    }

    /// Developer aid: a session in a given state, for the capsule's and the preview's snapshots.
    static func preview(_ phase: Phase, screens: Int, status: String, warning: String? = nil,
                        picture: [PreviewFeed.Update] = []) -> ScrollCapture {
        let s = ScrollCapture()
        s.phase = phase
        s.screens = screens
        s.status = status
        s.warning = warning
        picture.forEach(s.showPreview)
        return s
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
        guard let area = area(at: CGPoint(x: point.x, y: top - point.y), pid: pid, timeout: 0.15), let f = WindowTarget.frame(area) else { return nil }
        return NSRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height)
    }

    /// The nearest scroll area around the element under `point` (global top-left points), at least
    /// 40 points each way. `timeout`: how long the app may take to answer.
    @MainActor static func area(at point: CGPoint, pid: pid_t, timeout: Float) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success, var element = hit else { return nil }
        for _ in 0..<40 {
            if WindowTarget.attribute(element, kAXRoleAttribute) as? String == kAXScrollAreaRole,
               let f = WindowTarget.frame(element), f.width >= 40, f.height >= 40 {
                return element
            }
            guard let next = WindowTarget.attribute(element, kAXParentAttribute), CFGetTypeID(next) == AXUIElementGetTypeID() else { break }
            element = next as! AXUIElement
        }
        return nil
    }
}

/// The tall picture so far, shrunk, its newest end at the bottom: it grows as the page goes by. On Kanif's plate,
/// as the capsule; its window gives its height.
struct ScrollPreviewView: View {
    @ObservedObject var session: ScrollCapture
    private let picture = RoundedRectangle(cornerRadius: KanifUI.Plate.radius - KanifUI.Space.s, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            ForEach(session.joined) { Image(decorative: $0.image, scale: 2) }
            if let moving = session.moving { Image(decorative: moving, scale: 2) }
        }
        .frame(width: ScrollCapture.previewWidth)
        .frame(maxHeight: .infinity, alignment: .bottom)
        .clipShape(picture)
        .overlay(picture.strokeBorder(KanifUI.lineColor, lineWidth: 0.5)) // a white page on a white plate
        .padding(KanifUI.Space.s)
        .plate()
        .padding(KanifUI.Plate.shadowRoom)
    }
}

/// The tall picture so far, shrunk to `width` pixels, as the film goes (on the camera's queue): the rows joined
/// since last time, to add below the others, and the end still moving under them, as Ruban's `Ribbon` holds
/// them. It follows the part scrolled now; another (the next panel) starts it again.
final class PreviewFeed {
    /// Two pixels a point: 170 points wide.
    static let width = 340
    /// Seconds between two updates: the picture grows smoothly, the film isn't held up.
    static let interval = 0.1

    struct Update {
        /// Drop the pieces before: another part is filmed.
        let restart: Bool
        let added: CGImage?
        let live: CGImage?
    }

    let width: Int
    private var track = -1
    /// The rows shown already, and their height in the preview.
    private var rows = 0, pixels = 0

    init(width: Int) { self.width = width }

    func update(_ ribbon: WindowRibbon) -> Update? {
        let i = ribbon.active
        guard ribbon.tracks.indices.contains(i) else { return nil }
        let t = ribbon.tracks[i]
        guard t.width > 0, let live = t.live else { return nil }
        let restart = i != track
        if restart {
            track = i
            rows = 0
            pixels = 0
        }
        var added: CGImage?
        let settled = t.settledRows
        let target = Int((Double(settled) * Double(width) / Double(t.width)).rounded())
        if settled > rows, target > pixels {
            added = Self.shrink(Raster(w: t.width, h: settled - rows, data: t.settled(from: rows)), from: 0, width: width,
                                height: target - pixels)
            rows = settled
            pixels = target
        }
        let height = Int((Double(live.picture.h - live.from) * Double(width) / Double(t.width)).rounded())
        return Update(restart: restart, added: added, live: Self.shrink(live.picture, from: live.from, width: width, height: height))
    }

    /// The rows of `picture` from `from` on, drawn `width` × `height`.
    static func shrink(_ picture: Raster, from: Int, width: Int, height: Int) -> CGImage? {
        guard height > 0, from < picture.h,
              let part = picture.image.cropping(to: CGRect(x: 0, y: from, width: picture.w, height: picture.h - from)),
              let small = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 4 * width,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        small.interpolationQuality = .high
        small.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
        return small.makeImage()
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

    private var title: String { session.warning ?? session.status }

    private var detail: String {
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
            ScrollCapture.preview(.scrolling, screens: 3, status: "Scrolling…"),
            ScrollCapture.preview(.scrolling, screens: 4, status: "Lost track: scroll back up a little"),
            ScrollCapture.preview(.scrolling, screens: 2, status: "Keep the pointer still…"),
            ScrollCapture.preview(.manual, screens: 1, status: "Scroll the window yourself"),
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
