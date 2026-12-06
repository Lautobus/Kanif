import AppKit
import ScreenCaptureKit

/// Full-screen overlay to pick a rectangle precisely: the screen is frozen, a crosshair follows the
/// pointer, and a loupe magnifies the pixels around it.
/// First click locks the first corner, then the selection follows the pointer (no need to hold the
/// button); the second click locks the other corner and confirms. Pressing and dragging also works.
/// Arrow keys move the pointer by one point (Shift: 10); Return acts like a click. Esc cancels.
/// In pick mode (Color Picker), a single click picks the color of the pixel under the crosshair.
/// In window mode, the window under the pointer lights up and a click chooses it.
@MainActor
final class ZoneSelector {
    static let shared = ZoneSelector()

    enum Mode { case zone, pick, window }

    /// A window on screen when the selector opened: its frame (global AppKit points) and its app.
    struct ScreenWindow {
        let frame: NSRect
        let ownerPID: pid_t
        let ownerName: String
    }

    private var windows: [SelectionWindow] = []
    private var zoneContinuation: CheckedContinuation<CGRect?, Never>?
    private var pickContinuation: CheckedContinuation<NSColor?, Never>?
    private(set) var mode: Mode = .zone
    /// Pointer position set by the arrow keys, until the mouse really moves.
    var pointerOverride: NSPoint?
    /// Verb shown in the hints: "capture", "copy", "record"…
    private(set) var action = "capture"
    /// Window mode: the windows on screen, front to back, and the one under the pointer.
    private(set) var screenWindows: [ScreenWindow] = []
    private var windowContinuation: CheckedContinuation<ScreenWindow?, Never>?
    var hoveredWindow: ScreenWindow? {
        let p = pointer
        return screenWindows.first { NSMouseInRect(p, $0.frame, false) }
    }

    var pointer: NSPoint { pointerOverride ?? NSEvent.mouseLocation }
    private var isActive: Bool { zoneContinuation != nil || pickContinuation != nil || windowContinuation != nil }

    /// The chosen rectangle in global points with a top-left origin (what `screencapture -R` expects),
    /// or nil if cancelled.
    func select(action: String = "capture") async -> CGRect? {
        guard !isActive else { return nil }
        self.action = action
        mode = .zone
        let shots = await Self.captureScreens()
        return await withCheckedContinuation { (continuation: CheckedContinuation<CGRect?, Never>) in
            zoneContinuation = continuation
            present(shots)
        }
    }

    /// The window the user clicks (its frame in global points, top-left origin, for
    /// `screencapture -R`, and its app), or nil if cancelled.
    func selectWindow(action: String) async -> (rect: CGRect, app: pid_t)? {
        guard !isActive else { return nil }
        self.action = action
        mode = .window
        screenWindows = Self.windowsOnScreen() // before the overlay covers them
        let shots = await Self.captureScreens()
        let chosen = await withCheckedContinuation { (continuation: CheckedContinuation<ScreenWindow?, Never>) in
            windowContinuation = continuation
            present(shots)
        }
        screenWindows = []
        guard let chosen, let primary = NSScreen.screens.first else { return nil }
        let f = chosen.frame
        return (CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height).integral, chosen.ownerPID)
    }

    func finishWindow(_ chosen: ScreenWindow?) {
        close()
        let continuation = windowContinuation
        windowContinuation = nil
        continuation?.resume(returning: chosen)
    }

    /// Ordinary app windows on screen, front to back (no menu bar, Dock, desktop or Kanif's own).
    private static func windowsOnScreen() -> [ScreenWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  cg.width >= 40, cg.height >= 40 else { return nil }
            let frame = NSRect(x: cg.minX, y: primary.frame.maxY - cg.maxY, width: cg.width, height: cg.height)
            return ScreenWindow(frame: frame, ownerPID: pid, ownerName: info[kCGWindowOwnerName as String] as? String ?? "")
        }
    }

    /// The color (sRGB) of the pixel the user clicks, or nil if cancelled.
    func pickColor() async -> NSColor? {
        guard !isActive else { return nil }
        mode = .pick
        let shots = await Self.captureScreens()
        return await withCheckedContinuation { (continuation: CheckedContinuation<NSColor?, Never>) in
            pickContinuation = continuation
            present(shots)
        }
    }

    private func present(_ shots: [CGDirectDisplayID: CGImage]) {
        for screen in NSScreen.screens {
            windows.append(SelectionWindow(screen: screen, image: shots[screen.displayID], selector: self))
        }
        NSApp.activate(ignoringOtherApps: true)
        windows.forEach { $0.orderFrontRegardless() }
        let mouse = NSEvent.mouseLocation
        let start = windows.first { NSMouseInRect(mouse, $0.frame, false) } ?? windows.first
        start?.makeKey()
        start?.makeFirstResponder(start?.overlay)
        NSCursor.crosshair.set()
        refresh()
    }

    private func close() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        pointerOverride = nil
        NSCursor.arrow.set()
    }

    func refresh() { windows.forEach { $0.overlay.needsDisplay = true } }

    /// `rect` in global AppKit points (bottom-left origin). nil cancels (in any mode).
    func finish(_ rect: NSRect?) {
        if windowContinuation != nil {
            finishWindow(nil)
            return
        }
        close()
        if let pick = pickContinuation {
            pickContinuation = nil
            pick.resume(returning: nil)
            return
        }
        guard let continuation = zoneContinuation else { return }
        zoneContinuation = nil
        guard let rect, let primary = NSScreen.screens.first else {
            continuation.resume(returning: nil)
            return
        }
        let flipped = CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        continuation.resume(returning: flipped.integral)
    }

    func finishPick(_ color: NSColor?) {
        close()
        let continuation = pickContinuation
        pickContinuation = nil
        continuation?.resume(returning: color)
    }

    static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? color
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    /// Moves the real pointer by whole points, for precise aiming with the loupe.
    func nudge(dx: CGFloat, dy: CGFloat) {
        guard let primary = NSScreen.screens.first else { return }
        let current = pointer
        var next = NSPoint(x: current.x + dx, y: current.y + dy)
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(current, $0.frame, false) }) {
            next.x = min(max(next.x, screen.frame.minX), screen.frame.maxX - 1)
            next.y = min(max(next.y, screen.frame.minY), screen.frame.maxY - 1)
        }
        pointerOverride = next
        CGWarpMouseCursorPosition(CGPoint(x: next.x, y: primary.frame.maxY - next.y))
        CGAssociateMouseAndMouseCursorPosition(1)
        windows.forEach { $0.overlay.pointerMoved() }
        refresh()
    }

    private static func captureScreens() async -> [CGDirectDisplayID: CGImage] {
        var shots: [CGDirectDisplayID: CGImage] = [:]
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            return shots
        }
        for display in content.displays {
            let scale = NSScreen.screens.first { $0.displayID == display.displayID }?.backingScaleFactor ?? 2
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false
            let filter = SCContentFilter(display: display, excludingWindows: [])
            if let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                shots[display.displayID] = image
            }
        }
        return shots
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

final class SelectionWindow: NSWindow {
    let overlay: SelectionOverlay

    init(screen: NSScreen, image: CGImage?, selector: ZoneSelector) {
        let frame = screen.frame
        overlay = SelectionOverlay(frame: NSRect(origin: .zero, size: frame.size), image: image,
                                   scale: screen.backingScaleFactor, selector: selector)
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(frame, display: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let root = NSView(frame: NSRect(origin: .zero, size: frame.size))
        root.wantsLayer = true
        if let image {
            // The frozen screen, drawn by the GPU; the overlay draws on top.
            let background = NSView(frame: root.bounds)
            background.wantsLayer = true
            background.layer?.contents = image
            background.layer?.contentsGravity = .resize
            background.autoresizingMask = [.width, .height]
            root.addSubview(background)
        }
        overlay.autoresizingMask = [.width, .height]
        root.addSubview(overlay)
        contentView = root
        initialFirstResponder = overlay
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class SelectionOverlay: NSView {
    private let image: CGImage?
    private let scale: CGFloat
    private weak var selector: ZoneSelector?
    /// Corners of the selection, in whole view points; both are included in the selection.
    private var anchor: NSPoint?
    private var current: NSPoint?
    /// First corner locked: the second one follows the pointer.
    private var following = false
    /// The button went down for the second corner: confirm when it comes up.
    private var confirmOnRelease = false
    /// The first press was dragged (classic drag selection): confirm when it comes up.
    private var pressDragged = false

    private let loupeDiameter: CGFloat = 132
    private let loupePoints: CGFloat = 15 // points shown across the loupe (odd: one is centered)

    init(frame: NSRect, image: CGImage?, scale: CGFloat, selector: ZoneSelector) {
        self.image = image
        self.scale = scale
        self.selector = selector
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isOpaque: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach { removeTrackingArea($0) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self))
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    // MARK: Geometry

    /// Pointer in this view, floored to whole points; nil when it is on another screen.
    private var localPointer: NSPoint? {
        guard let window, let selector else { return nil }
        let global = selector.pointer
        let frame = window.frame
        guard global.x >= frame.minX, global.x < frame.maxX, global.y >= frame.minY, global.y < frame.maxY else { return nil }
        return NSPoint(x: floor(global.x - frame.minX), y: floor(global.y - frame.minY))
    }

    private func point(of event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        return NSPoint(x: min(max(floor(p.x), 0), bounds.width - 1), y: min(max(floor(p.y), 0), bounds.height - 1))
    }

    private var selection: NSRect? {
        guard let a = anchor, let c = current else { return nil }
        return NSRect(x: min(a.x, c.x), y: min(a.y, c.y), width: abs(a.x - c.x) + 1, height: abs(a.y - c.y) + 1)
    }

    // MARK: Events

    func pointerMoved() {
        if following, let p = localPointer { current = p }
    }

    override func mouseMoved(with event: NSEvent) {
        selector?.pointerOverride = nil
        pointerMoved()
        selector?.refresh()
    }

    override func mouseDown(with event: NSEvent) {
        selector?.pointerOverride = nil
        let p = point(of: event)
        if selector?.mode == .pick {
            selector?.finishPick(color(at: p))
            return
        }
        if selector?.mode == .window {
            if let chosen = selector?.hoveredWindow { selector?.finishWindow(chosen) }
            return
        }
        if following {
            current = p
            confirmOnRelease = true // second click
        } else {
            anchor = p
            current = p
            following = true
            pressDragged = false
        }
        selector?.refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        selector?.pointerOverride = nil
        current = point(of: event)
        if let a = anchor, let c = current, abs(c.x - a.x) + abs(c.y - a.y) > 4 { pressDragged = true }
        selector?.refresh()
    }

    override func mouseUp(with event: NSEvent) {
        guard confirmOnRelease || pressDragged else { return } // a plain first click just locks the corner
        current = point(of: event)
        confirmOrReset()
    }

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 53: // Esc
            selector?.finish(nil)
        case 36, 76: // Return: like a click where the pointer is
            guard let p = localPointer else { return }
            if selector?.mode == .window {
                if let chosen = selector?.hoveredWindow { selector?.finishWindow(chosen) }
            } else if selector?.mode == .pick {
                selector?.finishPick(color(at: p))
            } else if following {
                current = p
                confirmOrReset()
            } else {
                anchor = p
                current = p
                following = true
                selector?.refresh()
            }
        case 123: selector?.nudge(dx: -step, dy: 0)
        case 124: selector?.nudge(dx: step, dy: 0)
        case 125: selector?.nudge(dx: 0, dy: -step)
        case 126: selector?.nudge(dx: 0, dy: step)
        default: super.keyDown(with: event)
        }
    }

    private func confirmOrReset() {
        following = false
        confirmOnRelease = false
        pressDragged = false
        if let rect = selection, rect.width >= 3, rect.height >= 3, let window {
            selector?.finish(rect.offsetBy(dx: window.frame.minX, dy: window.frame.minY))
        } else {
            anchor = nil
            current = nil
            selector?.refresh()
        }
    }

    /// Color of the frozen screen at a point (its center pixel), in sRGB.
    private func color(at p: NSPoint) -> NSColor? {
        guard let image else { return nil }
        let x = min(max(Int((p.x + 0.5) * scale), 0), image.width - 1)
        let y = min(max(Int((bounds.height - p.y - 0.5) * scale), 0), image.height - 1)
        guard let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        return NSBitmapImageRep(cgImage: pixel).colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        if selector?.mode == .window {
            drawWindowMode(in: ctx)
            return
        }
        let picking = selector?.mode == .pick
        let rect = picking ? nil : selection

        // Dim everything but the selection (not when picking a color: colors stay true).
        if !picking {
            ctx.setFillColor(NSColor.black.withAlphaComponent(rect == nil ? 0.15 : 0.35).cgColor)
            ctx.addRect(bounds)
            if let rect { ctx.addRect(rect) }
            ctx.fillPath(using: .evenOdd)
        }

        if let rect {
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1)
            ctx.stroke(rect.insetBy(dx: -0.5, dy: -0.5))
            let labelY = rect.maxY + 16 < bounds.maxY - 30 ? rect.maxY + 14 : rect.maxY - 16
            drawPill("\(Int(rect.width)) × \(Int(rect.height))", center: NSPoint(x: rect.midX, y: labelY))
        }

        guard let p = localPointer else { return }
        drawCrosshair(at: p, in: ctx)
        drawLoupe(at: p, in: ctx)
        let verb = selector?.action ?? "capture"
        let hint = picking
            ? "Click to copy the color · arrows: move by one point · ↩: same as a click · Esc: cancel"
            : following
            ? "Click the second corner to \(verb) · arrows: move by one point · Esc: cancel"
            : "Click the first corner · arrows: move by one point · ↩: same as a click · Esc: cancel"
        drawPill(hint, center: NSPoint(x: bounds.midX, y: bounds.maxY - 48))
    }

    /// Everything dimmed but the window under the pointer, outlined, with its app and size.
    private func drawWindowMode(in ctx: CGContext) {
        let hovered = selector?.hoveredWindow
        let local = hovered.flatMap { w in window.map { w.frame.offsetBy(dx: -$0.frame.minX, dy: -$0.frame.minY) } }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.addRect(bounds)
        if let local { ctx.addRect(local) }
        ctx.fillPath(using: .evenOdd)
        if let local, let hovered {
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(local.insetBy(dx: -1, dy: -1))
            if local.intersects(bounds) {
                let visible = local.intersection(bounds)
                drawPill("\(hovered.ownerName) · \(Int(hovered.frame.width)) × \(Int(hovered.frame.height))",
                         center: NSPoint(x: visible.midX, y: visible.midY))
            }
        }
        if localPointer != nil {
            let verb = selector?.action ?? "record"
            drawPill("Click a window to \(verb) it · Esc: cancel", center: NSPoint(x: bounds.midX, y: bounds.maxY - 48))
        }
    }

    private func drawCrosshair(at p: NSPoint, in ctx: CGContext) {
        let x = p.x + 0.5, y = p.y + 0.5
        for (width, color) in [(3.0, NSColor.black.withAlphaComponent(0.28)), (1.0, NSColor.white.withAlphaComponent(0.85))] {
            ctx.setLineWidth(width)
            ctx.setStrokeColor(color.cgColor)
            ctx.strokeLineSegments(between: [CGPoint(x: bounds.minX, y: y), CGPoint(x: bounds.maxX, y: y),
                                             CGPoint(x: x, y: bounds.minY), CGPoint(x: x, y: bounds.maxY)])
        }
    }

    private func drawLoupe(at p: NSPoint, in ctx: CGContext) {
        let d = loupeDiameter
        let gap: CGFloat = 26
        // Below-right of the pointer; flipped when it would leave the screen.
        var origin = NSPoint(x: p.x + gap, y: p.y - gap - d)
        if origin.x + d > bounds.maxX - 6 { origin.x = p.x - gap - d }
        if origin.y < bounds.minY + 36 { origin.y = p.y + gap }
        let loupe = NSRect(origin: origin, size: NSSize(width: d, height: d))

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 12, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fillEllipse(in: loupe)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addEllipse(in: loupe)
        ctx.clip()
        let n = loupePoints
        let half = floor(n / 2)
        if let image {
            // Source square around the pointer, in image pixels (image rows go top to bottom).
            let sourcePoints = CGRect(x: p.x - half, y: p.y - half, width: n, height: n)
            let source = CGRect(x: sourcePoints.minX * scale, y: (bounds.height - sourcePoints.maxY) * scale,
                                width: n * scale, height: n * scale)
            let visible = source.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
            if !visible.isNull, let crop = image.cropping(to: visible) {
                let k = d / source.width
                let dest = CGRect(x: loupe.minX + (visible.minX - source.minX) * k,
                                  y: loupe.maxY - (visible.maxY - source.minY) * k,
                                  width: visible.width * k, height: visible.height * k)
                ctx.interpolationQuality = .none // sharp, square pixels
                ctx.draw(crop, in: dest)
            }
        }
        // Crosshair in the loupe, leaving the aimed point visible.
        let cell = d / n
        let target = NSRect(x: loupe.midX - cell / 2, y: loupe.midY - cell / 2, width: cell, height: cell)
        ctx.setStrokeColor(NSColor.systemRed.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeLineSegments(between: [
            CGPoint(x: loupe.minX, y: target.midY), CGPoint(x: target.minX, y: target.midY),
            CGPoint(x: target.maxX, y: target.midY), CGPoint(x: loupe.maxX, y: target.midY),
            CGPoint(x: target.midX, y: loupe.minY), CGPoint(x: target.midX, y: target.minY),
            CGPoint(x: target.midX, y: target.maxY), CGPoint(x: target.midX, y: loupe.maxY),
        ])
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.stroke(target.insetBy(dx: -0.5, dy: -0.5))
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.6).cgColor)
        ctx.stroke(target.insetBy(dx: -1.5, dy: -1.5))
        ctx.restoreGState()

        // Ring.
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(3)
        ctx.strokeEllipse(in: loupe.insetBy(dx: 1.5, dy: 1.5))
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: loupe.insetBy(dx: -0.5, dy: -0.5))

        // Under the loupe: the color when picking, else the coordinates (top-left origin, like macOS).
        if selector?.mode == .pick, let color = color(at: p) {
            drawPill(ZoneSelector.hex(color), center: NSPoint(x: loupe.midX, y: loupe.minY - 14), swatch: color)
        } else if let window, let primary = NSScreen.screens.first {
            let gx = Int(window.frame.minX + p.x)
            let gy = Int(primary.frame.maxY - (window.frame.minY + p.y) - 1)
            drawPill("X \(gx)   Y \(gy)", center: NSPoint(x: loupe.midX, y: loupe.minY - 14))
        }
    }

    private func drawPill(_ text: String, center: NSPoint, swatch: NSColor? = nil) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        let swatchWidth: CGFloat = swatch == nil ? 0 : size.height + 5
        let box = NSRect(x: center.x - (size.width + swatchWidth) / 2 - 7, y: center.y - size.height / 2 - 3,
                         width: size.width + swatchWidth + 14, height: size.height + 6)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
        if let swatch {
            let square = NSRect(x: box.minX + 6, y: box.minY + 3, width: size.height, height: size.height)
            swatch.setFill()
            NSBezierPath(roundedRect: square, xRadius: 3, yRadius: 3).fill()
            NSColor.white.withAlphaComponent(0.6).setStroke()
            NSBezierPath(roundedRect: square.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3).stroke()
        }
        string.draw(at: NSPoint(x: box.minX + 7 + swatchWidth, y: box.minY + 3))
    }
}
