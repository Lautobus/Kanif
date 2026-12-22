import AppKit
import ScreenCaptureKit
import SwiftUI

/// What an area selection gives back.
struct ZoneShot {
    /// Global points, top-left origin (what `screencapture -R` expects).
    let rect: CGRect
    /// The frozen screen inside the area, in pixels; nil when the screen couldn't be frozen.
    let image: CGImage?
    /// Pixels per point of the screen the area is on.
    let scale: CGFloat
}

/// What a selection to read gives back (Extract Text, QR Code's Read): the area chosen, or Open
/// Image… from the plate at the bottom of the screen.
enum ZoneChoice {
    case area(ZoneShot)
    case openImage
}

/// What a click on the chosen area (or window) does: its verb in the hints, its pictogram on it.
enum ZoneAction {
    case capture, copy, record, copyText, readCode, scroll
    /// Nothing at once: the bar asks (see CaptureBar), and only the bar acts.
    case ask

    var verb: String {
        switch self {
        case .ask: "choose"
        case .readCode: "read its QR code"
        case .capture: "capture"
        case .copy: "copy"
        case .record: "record"
        case .copyText: "copy its text"
        case .scroll: "start scrolling"
        }
    }

    var symbol: String {
        switch self {
        case .capture: "camera.fill"
        case .copy: "doc.on.clipboard.fill"
        case .record: "record.circle"
        case .copyText: "text.viewfinder"
        case .readCode: "qrcode.viewfinder"
        case .ask: "viewfinder"
        case .scroll: "arrow.down.to.line"
        }
    }
}

extension ZoneAction {
    /// What a setting asks for: one result at once, or the bar.
    init(_ result: CaptureResult?) {
        switch result {
        case .copy: self = .copy
        case .save: self = .capture
        case .record: self = .record
        case nil: self = .ask
        }
    }
}

/// Full-screen overlay to pick an area, a window or a pixel precisely. The screen is frozen when it
/// opens, a crosshair follows the pointer and a loupe magnifies the pixels around it; the result is
/// taken from that frozen screen, so you get exactly what you aimed at.
/// Area: drag across it, or click one corner then the other. The area then stays on screen: its
/// handles resize it, dragging inside moves it, and a click inside (or Return) confirms. Pressing
/// outside starts another area. Arrow keys move the pointer by one point (Shift: 10); Return acts
/// like a click. Esc cancels.
/// Pick mode (Colors…): a click takes the color of the pixel under the crosshair; for the Studio's
/// Pick, several clicks in a row, with a plate at the bottom (Gathering).
/// Window mode: the window under the pointer lights up and a click chooses it.
/// Screen mode: the whole screen is chosen already, only the bar is left.
/// With the `ask` action, what is chosen stays on screen with a bar beside it (Copy, Save…,
/// Record): the area can still be adjusted, another window chosen, and only the bar acts.
@MainActor
final class ZoneSelector {
    static let shared = ZoneSelector()

    enum Mode { case zone, pick, window, screen }

    /// Pick mode, several colors in a row (the Studio's Pick): up to `room`, until ↩ or Add to Palette.
    enum Gathering: Equatable {
        case palette(room: Int)
    }

    /// A window on screen when the selector opened: its frame (global AppKit points), id and app.
    struct ScreenWindow {
        let frame: NSRect
        let windowID: CGWindowID
        let ownerPID: pid_t
        let ownerName: String
    }

    private var windows: [SelectionWindow] = []
    private var zoneContinuation: CheckedContinuation<ZoneShot?, Never>?
    private var pickContinuation: CheckedContinuation<[NSColor]?, Never>?
    private var windowContinuation: CheckedContinuation<ScreenWindow?, Never>?
    private var screenContinuation: CheckedContinuation<NSScreen?, Never>?
    /// What the bar was told to do with the last choice (the `ask` action).
    private(set) var result: CaptureResult?
    /// Window mode, `ask`: the window clicked, which the bar is about; where, and what lit up there.
    private(set) var chosenWindow: ScreenWindow?
    private var chosenClick: NSPoint?
    private var chosenZone: NSRect?
    /// Scrolling Capture's window: the click says where it scrolls, and its bar has no Record.
    private(set) var scrolling = false
    private(set) var mode: Mode = .zone
    /// Pointer position set by the arrow keys, until the mouse really moves.
    var pointerOverride: NSPoint?
    /// Window mode: where the window was clicked (global AppKit points). Scrolling Capture scrolls there.
    private(set) var windowClick: NSPoint?
    /// Window mode, Scrolling Capture: the part of the hovered window that lights up instead of the
    /// whole window (the part that scrolls under the pointer), when the provider knows it.
    var hoverZone: ((NSPoint, ScreenWindow) -> NSRect?)?
    private var zoneCache: (point: NSPoint, windowID: CGWindowID, zone: NSRect?)?
    /// What lights up under the pointer: the window, or its part given by `hoverZone`.
    var hoveredRect: NSRect? {
        guard let window = hoveredWindow else { return nil }
        guard let hoverZone else { return window.frame }
        if chosenWindow != nil, let chosenZone { return chosenZone } // the part clicked, while the bar asks
        let p = pointer
        if let cache = zoneCache, cache.windowID == window.windowID, hypot(cache.point.x - p.x, cache.point.y - p.y) < 3 {
            return cache.zone ?? window.frame
        }
        let zone = hoverZone(p, window).map { $0.intersection(window.frame) }.flatMap { $0.width >= 40 && $0.height >= 40 ? $0 : nil }
        zoneCache = (p, window.windowID, zone)
        return zone ?? window.frame
    }
    /// Window mode: what was lit up when the window was clicked.
    private(set) var windowZone: NSRect?
    /// What a click on the area or the window does.
    private(set) var action: ZoneAction = .capture
    /// Selecting to read: the plate at the bottom of each screen offers Open Image… (and ⌘O).
    private(set) var offersImage = false
    /// Pick mode: what is being gathered, if more than one color (nil: one click, as Color).
    private(set) var gathering: Gathering?
    /// Pick mode: the colors taken so far (sRGB), in order.
    private(set) var gathered: [NSColor] = []
    /// Open Image… was chosen instead of an area.
    private(set) var imageChosen = false
    /// Window mode: the windows on screen, front to back, and the one under the pointer.
    private(set) var screenWindows: [ScreenWindow] = []
    var hoveredWindow: ScreenWindow? {
        if let chosenWindow { return chosenWindow }
        return windowUnderPointer
    }
    private var windowUnderPointer: ScreenWindow? {
        let p = pointer
        return screenWindows.first { NSMouseInRect(p, $0.frame, false) }
    }

    var pointer: NSPoint { pointerOverride ?? NSEvent.mouseLocation }
    private var isActive: Bool { zoneContinuation != nil || pickContinuation != nil || windowContinuation != nil || screenContinuation != nil }
    private var overlays: [SelectionOverlay] { windows.map(\.overlay) }

    /// The chosen area, or nil if cancelled.
    func select(_ action: ZoneAction) async -> ZoneShot? {
        guard !isActive else { return nil }
        self.action = action
        result = nil
        mode = .zone
        let shots = await Self.captureScreens()
        return await withCheckedContinuation { (continuation: CheckedContinuation<ZoneShot?, Never>) in
            zoneContinuation = continuation
            present(shots)
        }
    }

    /// An area to read, or Open Image… from the plate at the bottom of the screen (⌘O); nil if cancelled.
    func selectToRead(_ action: ZoneAction) async -> ZoneChoice? {
        guard !isActive else { return nil }
        offersImage = true
        imageChosen = false
        defer { offersImage = false }
        if let shot = await select(action) { return .area(shot) }
        return imageChosen ? .openImage : nil
    }

    /// Open Image… on the plate, or ⌘O: the frozen screen goes, the tool opens an image instead.
    func chooseImage() {
        imageChosen = true
        cancel()
    }

    /// The window the user clicks: its frame in global points, top-left origin (for
    /// `screencapture -R`), its id (for `screencapture -l`) and its app; nil if cancelled.
    /// `scrolling`: Scrolling Capture's (see `scrolling`).
    func selectWindow(_ action: ZoneAction, scrolling: Bool = false) async -> (rect: CGRect, windowID: CGWindowID, app: pid_t)? {
        guard !isActive else { return nil }
        self.action = action
        self.scrolling = scrolling
        defer { self.scrolling = false }
        result = nil
        chosenWindow = nil
        chosenClick = nil
        chosenZone = nil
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
        return (CGRect(x: f.minX, y: primary.frame.maxY - f.maxY, width: f.width, height: f.height).integral,
                chosen.windowID, chosen.ownerPID)
    }

    /// The whole screen, with the bar on each display: the one whose bar is used, or nil if cancelled.
    func selectScreen() async -> NSScreen? {
        guard !isActive else { return nil }
        action = .ask
        result = nil
        mode = .screen
        let shots = await Self.captureScreens()
        return await withCheckedContinuation { (continuation: CheckedContinuation<NSScreen?, Never>) in
            screenContinuation = continuation
            present(shots)
        }
    }

    /// Window mode, `ask`: a click on a window makes it the bar's; a click on another one, that one.
    func chooseWindow() {
        chosenWindow = nil
        chosenZone = nil
        chosenWindow = windowUnderPointer
        chosenClick = chosenWindow == nil ? nil : pointer
        chosenZone = chosenWindow == nil ? nil : hoveredRect
        overlays.forEach { $0.pointerMoved() }
        refresh()
    }

    /// A button of the bar, or its key, on one of the overlays.
    func take(_ result: CaptureResult, from overlay: SelectionOverlay) {
        self.result = result
        switch mode {
        case .zone: overlay.confirm()
        case .window: if let chosenWindow { finishWindow(chosenWindow) }
        case .screen: finishScreen(NSScreen.screens.first { $0.frame == overlay.screenFrame })
        case .pick: break
        }
    }

    /// The color (sRGB) of the pixel the user clicks, or nil if cancelled.

    /// The colors (sRGB) the user clicks: one (`nil`), or several for the palette; nil if cancelled.
    func pickColors(_ gathering: Gathering?) async -> [NSColor]? {
        guard !isActive else { return nil }
        mode = .pick
        self.gathering = gathering
        gathered = []
        defer {
            self.gathering = nil
            gathered = []
        }
        let shots = await Self.captureScreens()
        return await withCheckedContinuation { (continuation: CheckedContinuation<[NSColor]?, Never>) in
            pickContinuation = continuation
            present(shots)
        }
    }

    /// A click (or ↩) while picking: the color under the crosshair (nil when the screen couldn't be
    /// frozen). One color ends at once; a palette takes it while there is room.
    func picked(_ color: NSColor?) {
        switch gathering {
        case nil:
            finishPick(color.map { [$0] })
        case .palette(let room):
            guard let color, gathered.count < room else { return NSSound.beep() }
            gathered.append(color)
            platesChanged()
        }
    }

    /// ⌫ while gathering: the last color taken goes.
    func dropLast() {
        guard gathering != nil, !gathered.isEmpty else { return NSSound.beep() }
        gathered.removeLast()
        platesChanged()
    }

    /// ↩ or Add to Palette: the colors taken so far.
    func finishGathering() {
        guard case .palette = gathering, !gathered.isEmpty else { return NSSound.beep() }
        finishPick(gathered)
    }

    private func platesChanged() {
        overlays.forEach { $0.updateBar() }
        refresh()
    }

    // MARK: Ending

    /// `rect` in global AppKit points (bottom-left origin); `image` is the frozen screen inside it.
    func finishZone(_ rect: NSRect, image: CGImage?, scale: CGFloat) {
        close()
        guard let continuation = zoneContinuation else { return }
        zoneContinuation = nil
        guard let primary = NSScreen.screens.first else {
            continuation.resume(returning: nil)
            return
        }
        let flipped = CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        continuation.resume(returning: ZoneShot(rect: flipped.integral, image: image, scale: scale))
    }

    func finishWindow(_ chosen: ScreenWindow?) {
        windowClick = chosen == nil ? nil : chosenClick ?? pointer // asking, where the window was clicked, not the bar
        windowZone = chosen == nil ? nil : hoveredRect
        chosenWindow = nil
        chosenClick = nil
        chosenZone = nil
        zoneCache = nil
        close()
        let continuation = windowContinuation
        windowContinuation = nil
        continuation?.resume(returning: chosen)
    }

    private func finishScreen(_ screen: NSScreen?) {
        close()
        let continuation = screenContinuation
        screenContinuation = nil
        continuation?.resume(returning: screen)
    }

    func finishPick(_ colors: [NSColor]?) {
        close()
        let continuation = pickContinuation
        pickContinuation = nil
        continuation?.resume(returning: colors)
    }

    /// Esc, in any mode.
    func cancel() {
        close()
        if let continuation = zoneContinuation {
            zoneContinuation = nil
            continuation.resume(returning: nil)
        }
        if let continuation = pickContinuation {
            pickContinuation = nil
            continuation.resume(returning: nil)
        }
        if let continuation = windowContinuation {
            windowContinuation = nil
            continuation.resume(returning: nil)
        }
        if let continuation = screenContinuation {
            screenContinuation = nil
            continuation.resume(returning: nil)
        }
    }

    // MARK: Overlays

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
        overlays.forEach { $0.pointerMoved() } // a window already under the pointer lights up
        refresh()
    }

    private func close() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        chosenWindow = nil
        pointerOverride = nil
        NSCursor.arrow.set()
    }

    func refresh() { overlays.forEach { $0.needsDisplay = true } }

    /// An area was started on one screen: the other screens drop theirs.
    func areaStarted(in overlay: SelectionOverlay) {
        overlays.filter { $0 !== overlay }.forEach { $0.reset() }
    }

    /// Keys go to the screen that holds an area, else to the one under the pointer (the key window
    /// is the screen where the selector opened, not always the one in use).
    func handleKey(_ event: NSEvent, from overlay: SelectionOverlay) {
        let p = pointer
        let target = overlays.first { $0.hasArea }
            ?? overlays.first { NSMouseInRect(p, $0.screenFrame, false) }
            ?? overlay
        target.handleKey(event)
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
        overlays.forEach { $0.pointerMoved() }
        refresh()
    }

    // MARK: Screen

    /// Ordinary app windows on screen, front to back (no menu bar, Dock, desktop or Kanif's own;
    /// none invisible or smaller than 40 points). The one list of windows: what the selector offers,
    /// and what the scrolling capture checks is in front.
    static func windowsOnScreen() -> [ScreenWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  let number = info[kCGWindowNumber as String] as? Int,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  cg.width >= 40, cg.height >= 40 else { return nil }
            let frame = NSRect(x: cg.minX, y: primary.frame.maxY - cg.maxY, width: cg.width, height: cg.height)
            return ScreenWindow(frame: frame, windowID: CGWindowID(number), ownerPID: pid,
                                ownerName: info[kCGWindowOwnerName as String] as? String ?? "")
        }
    }

    /// Freezes every display. The image keeps the screen's own pixels and colour profile (on a
    /// MacBook's screen, "Color LCD"), so an area is the same file as macOS's ⇧⌘3 or ⇧⌘4 would
    /// make, pixel for pixel. ScreenCaptureKit's `captureImage` hands back an image labelled sRGB
    /// instead, so the raw buffer is taken, with the screen's profile attached to it.
    private static func captureScreens() async -> [CGDirectDisplayID: CGImage] {
        var shots: [CGDirectDisplayID: CGImage] = [:]
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            return shots
        }
        for display in content.displays {
            let screen = NSScreen.screens.first { $0.displayID == display.displayID }
            let scale = screen?.backingScaleFactor ?? 2
            let config = SCStreamConfiguration()
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.showsCursor = false
            let filter = SCContentFilter(display: display, excludingWindows: [])
            if let sample = try? await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config),
               let image = frozenImage(sample) {
                shots[display.displayID] = image
            }
        }
        return shots
    }

    /// The buffer's pixels as they are (8-bit BGRA, opaque: it is a screen), labelled with the
    /// colour space ScreenCaptureKit gives the buffer: the screen's own, since none is asked for.
    private static func frozenImage(_ sample: CMSampleBuffer) -> CGImage? {
        guard let buffer = sample.imageBuffer,
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              let space = CVImageBufferGetColorSpace(buffer)?.takeUnretainedValue() else { return nil }

        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let height = CVPixelBufferGetHeight(buffer), bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        // A copy: ScreenCaptureKit reuses its buffers.
        guard let provider = CGDataProvider(data: Data(bytes: base, count: bytesPerRow * height) as CFData) else { return nil }
        return CGImage(width: CVPixelBufferGetWidth(buffer), height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    // MARK: Developer aid

    /// Sets the state a snapshot needs (see SelectionSnapshot), without opening anything.
    func prepareSnapshot(mode: Mode, action: ZoneAction, pointer: NSPoint, windows: [ScreenWindow] = [], offersImage: Bool = false,
                         scrolling: Bool = false, gathering: Gathering? = nil, gathered: [NSColor] = []) {
        self.mode = mode
        self.gathering = gathering
        self.gathered = gathered
        self.action = action
        self.scrolling = scrolling
        self.offersImage = offersImage
        pointerOverride = pointer
        screenWindows = windows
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
        overlay = SelectionOverlay(frame: NSRect(origin: .zero, size: frame.size), screenFrame: frame, image: image,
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

/// One screen of the selector: the frozen screen's dimming, the area, the crosshair and the loupe.
final class SelectionOverlay: NSView {
    /// The screen this overlay covers, in global AppKit points.
    let screenFrame: NSRect
    private let image: CGImage?
    private let scale: CGFloat
    private weak var selector: ZoneSelector?

    // Drawing an area: its corners, in whole view points, both included in the area.
    private var anchor: NSPoint?
    private var current: NSPoint?
    /// First corner locked by a plain click: the other one follows the pointer.
    private var following = false
    /// The button went down for the second corner: the area is done when it comes up.
    private var confirmOnRelease = false
    /// The first press was dragged (classic drag selection): the area is done when it comes up.
    private var pressDragged = false

    /// The area being adjusted, in whole view points (it covers the points from minX to maxX - 1).
    private var area: NSRect?
    private enum Drag {
        case none
        /// A handle, and the gap between the pointer and the edge it grabbed.
        case handle(Handle, grab: CGVector)
        /// Pressed inside the area: a click confirms, a drag moves it.
        case inside(start: NSPoint, origin: NSPoint, moved: Bool)
    }
    private var drag: Drag = .none

    /// The pointer is over the area (or, in window mode, over a window): it shows what a click does.
    private var hot = HotState()
    private var hoverTimer: Timer?
    private var hoveredWindowID: CGWindowID?
    private var hoveredRect: NSRect?

    private let loupeDiameter: CGFloat = 132
    private let loupePoints: CGFloat = 15 // points shown across the loupe (odd: one is centered)
    private let minimumSide: CGFloat = 3

    var hasArea: Bool { area != nil || anchor != nil }

    /// The bar, once something is chosen and the action is to ask.
    private var bar: CaptureBarHost?
    private var asks: Bool { selector?.action == .ask }
    /// Selecting to read: Open Image… at the bottom of the screen, from the start.
    private var imageBar: BarHost<ImageBar>?
    private var offersImage: Bool { selector?.offersImage == true && selector?.mode == .zone }
    /// The Studio's Pick taking several colors: the plate at the bottom, as Open Image…'s, and how many
    /// colors it shows.
    private var pickPlate: BarHost<PickPlate>?
    private var pickPlateCount: Int?

    init(frame: NSRect, screenFrame: NSRect, image: CGImage?, scale: CGFloat, selector: ZoneSelector) {
        self.screenFrame = screenFrame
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

    override func cursorUpdate(with event: NSEvent) { updateCursor() }

    /// Drops the area (another screen started one).
    func reset() {
        anchor = nil
        current = nil
        following = false
        confirmOnRelease = false
        pressDragged = false
        area = nil
        drag = .none
        setHot(false, animated: false)
        updateBar()
        needsDisplay = true
    }

    // MARK: The bar

    /// What the bar is about on this screen: the area (but while it moves), the window clicked,
    /// or the whole screen.
    private var barSubject: NSRect? {
        guard asks, let selector else { return nil }
        switch selector.mode {
        case .zone:
            guard let area, case .none = drag else { return nil }
            return area
        case .window:
            guard let chosen = selector.chosenWindow else { return nil }
            let local = chosen.frame.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
            // On the screen that shows most of the window.
            let shown = local.intersection(bounds)
            let area = shown.width * shown.height, whole = chosen.frame.width * chosen.frame.height
            return area * 2 >= whole || screenFrame.contains(NSPoint(x: chosen.frame.midX, y: chosen.frame.midY)) ? local : nil
        case .screen: return bounds
        case .pick: return nil
        }
    }

    /// Puts the bar beside what is chosen, or takes it away; the plate of Open Image… while selecting to read.
    func updateBar() {
        updateImageBar()
        updatePickPlate()
        guard let subject = barSubject else {
            bar?.removeFromSuperview()
            bar = nil
            return
        }
        let record = selector?.scrolling != true
        let bar = bar ?? CaptureBarHost(record: record, choose: { [weak self] result in
            guard let self else { return }
            self.selector?.take(result, from: self)
        }, cancel: { [weak self] in self?.selector?.cancel() })
        let size = CaptureBar.size(record: record)
        let origin = selector?.mode == .screen
            ? NSPoint(x: (bounds.midX - size.width / 2).rounded(), y: 96) // over the Dock
            : CaptureBar.origin(for: subject, in: bounds, size: size)
        bar.setFrameOrigin(origin)
        if bar.superview == nil { addSubview(bar) }
        self.bar = bar
    }

    /// Centred at the bottom of each screen, over the Dock, as the bar of a whole screen, until an
    /// area is started: then the area's clicks are the area's (⌘O still opens an image).
    private func updateImageBar() {
        guard offersImage, area == nil, anchor == nil else {
            imageBar?.removeFromSuperview()
            imageBar = nil
            return
        }
        let plate = imageBar ?? BarHost(ImageBar(open: { [weak self] in self?.selector?.chooseImage() },
                                                 cancel: { [weak self] in self?.selector?.cancel() }), size: ImageBar.size)
        plate.setFrameOrigin(NSPoint(x: (bounds.midX - ImageBar.size.width / 2).rounded(), y: 96))
        if plate.superview == nil { addSubview(plate) }
        imageBar = plate
    }

    /// Made again only when a color is taken or dropped (not as the pointer moves, which would reset
    /// its buttons' hover): its width follows the colors.
    private func updatePickPlate() {
        guard let selector, selector.mode == .pick, selector.gathering != nil else {
            pickPlate?.removeFromSuperview()
            pickPlate = nil
            pickPlateCount = nil
            return
        }
        guard pickPlate == nil || pickPlateCount != selector.gathered.count else { return }
        pickPlate?.removeFromSuperview()
        pickPlateCount = selector.gathered.count
        let size = PickPlate.size(count: selector.gathered.count)
        let plate = BarHost(PickPlate(colors: selector.gathered, hex: { ColorWindow.shared.hex(RGBColor($0)) },
                                      add: { [weak selector] in selector?.finishGathering() },
                                      cancel: { [weak selector] in selector?.cancel() }), size: size)
        plate.setFrameOrigin(NSPoint(x: (bounds.midX - size.width / 2).rounded(), y: 96))
        addSubview(plate)
        pickPlate = plate
    }

    private var pointerOnBar: Bool {
        guard let p = exactPointer else { return false }
        return [bar?.frame, imageBar?.frame, pickPlate?.frame].contains { $0?.insetBy(dx: -4, dy: -4).contains(p) == true }
    }

    // MARK: Geometry

    /// Pointer in this view, floored to whole points; nil when it is on another screen.
    private var localPointer: NSPoint? {
        guard let selector else { return nil }
        let global = selector.pointer
        let frame = screenFrame
        guard global.x >= frame.minX, global.x < frame.maxX, global.y >= frame.minY, global.y < frame.maxY else { return nil }
        return NSPoint(x: floor(global.x - frame.minX), y: floor(global.y - frame.minY))
    }

    /// Pointer in this view, not rounded (for hit tests on the handles).
    private var exactPointer: NSPoint? {
        guard let selector, NSMouseInRect(selector.pointer, screenFrame, false) else { return nil }
        return NSPoint(x: selector.pointer.x - screenFrame.minX, y: selector.pointer.y - screenFrame.minY)
    }

    private func point(of event: NSEvent) -> NSPoint {
        let p = convert(event.locationInWindow, from: nil)
        return NSPoint(x: min(max(floor(p.x), 0), bounds.width - 1), y: min(max(floor(p.y), 0), bounds.height - 1))
    }

    /// The area while it is being drawn.
    private var drawnArea: NSRect? {
        guard let a = anchor, let c = current else { return nil }
        return NSRect(x: min(a.x, c.x), y: min(a.y, c.y), width: abs(a.x - c.x) + 1, height: abs(a.y - c.y) + 1)
    }

    enum Handle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

        var movesLeft: Bool { self == .topLeft || self == .left || self == .bottomLeft }
        var movesRight: Bool { self == .topRight || self == .right || self == .bottomRight }
        var movesTop: Bool { self == .topLeft || self == .top || self == .topRight }
        var movesBottom: Bool { self == .bottomLeft || self == .bottom || self == .bottomRight }
        var isCorner: Bool { (movesLeft || movesRight) && (movesTop || movesBottom) }

        /// Where the handle sits: on the outline, and the middle ones on the lines through the center
        /// (all drawn on half points, see paintAreaFrame).
        func position(in r: NSRect) -> NSPoint {
            let x = movesLeft ? r.minX - 0.5 : movesRight ? r.maxX + 0.5 : floor(r.midX) + 0.5
            let y = movesBottom ? r.minY - 0.5 : movesTop ? r.maxY + 0.5 : floor(r.midY) + 0.5
            return NSPoint(x: x, y: y)
        }
    }

    /// The handles drawn on an area: the corners, and the middle of each side when there is room.
    private func handles(of r: NSRect) -> [Handle] {
        Handle.allCases.filter { h in
            if h.isCorner { return true }
            return (h == .top || h == .bottom) ? r.width >= 36 : r.height >= 36
        }
    }

    private func handle(at p: NSPoint, of r: NSRect) -> Handle? {
        handles(of: r).first { h in
            let c = h.position(in: r)
            return hypot(c.x - p.x, c.y - p.y) <= 7
        }
    }

    // MARK: Events

    func pointerMoved() {
        if following, let p = localPointer { current = p }
        updateHover()
        updateBar()
    }

    override func mouseMoved(with event: NSEvent) {
        selector?.pointerOverride = nil
        pointerMoved()
        updateCursor()
        selector?.refresh()
    }

    override func mouseDown(with event: NSEvent) {
        selector?.pointerOverride = nil
        let p = point(of: event)
        switch selector?.mode {
        case .pick:
            selector?.picked(color(at: p))
            return
        case .window:
            chooseHoveredWindow()
            return
        case .screen:
            return // only the bar acts
        default:
            break
        }
        if let area {
            let exact = convert(event.locationInWindow, from: nil)
            if let h = handle(at: exact, of: area) {
                // The edge's own point: the first point inside the area on the left and bottom sides,
                // the last one on the right and top sides.
                let target = NSPoint(x: h.movesRight ? area.maxX - 1 : area.minX, y: h.movesTop ? area.maxY - 1 : area.minY)
                drag = .handle(h, grab: CGVector(dx: target.x - p.x, dy: target.y - p.y))
                setHot(false, animated: true)
                updateCursor()
                updateBar()
                return
            }
            if area.contains(exact) {
                drag = .inside(start: p, origin: area.origin, moved: false)
                return
            }
            self.area = nil // pressing outside starts another area
            setHot(false, animated: false)
            updateBar()
        }
        if following {
            current = p
            confirmOnRelease = true // second click
        } else {
            anchor = p
            current = p
            following = true
            pressDragged = false
            selector?.areaStarted(in: self)
            updateImageBar()
        }
        selector?.refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        selector?.pointerOverride = nil
        let p = point(of: event)
        switch drag {
        case .handle(let h, let grab):
            resize(h, to: NSPoint(x: p.x + grab.dx, y: p.y + grab.dy))
        case .inside(let start, let origin, let moved):
            let dx = p.x - start.x, dy = p.y - start.y
            if moved || abs(dx) + abs(dy) > 3, let area {
                let x = min(max(origin.x + dx, 0), bounds.width - area.width)
                let y = min(max(origin.y + dy, 0), bounds.height - area.height)
                self.area = NSRect(x: x, y: y, width: area.width, height: area.height)
                drag = .inside(start: start, origin: origin, moved: true)
                setHot(false, animated: true)
                updateBar() // out of the way while the area moves
                NSCursor.closedHand.set()
            }
        case .none:
            current = p
            if let a = anchor, abs(p.x - a.x) + abs(p.y - a.y) > 4 { pressDragged = true }
        }
        selector?.refresh()
    }

    override func mouseUp(with event: NSEvent) {
        switch drag {
        case .handle:
            drag = .none
            updateHover()
            updateCursor()
            updateBar()
            selector?.refresh()
            return
        case .inside(_, _, let moved):
            drag = .none
            if moved || asks { // asking, a plain click does nothing
                updateHover()
                updateCursor()
                updateBar()
                selector?.refresh()
            } else {
                confirm()
            }
            return
        case .none:
            break
        }
        guard confirmOnRelease || pressDragged else { return } // a plain first click just locks the corner
        current = point(of: event)
        finishDrawing()
    }

    override func keyDown(with event: NSEvent) {
        selector?.handleKey(event, from: self)
    }

    private func chooseHoveredWindow() {
        if asks {
            selector?.chooseWindow()
        } else if let chosen = selector?.hoveredWindow {
            selector?.finishWindow(chosen)
        }
    }

    func handleKey(_ event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        // The bar's keys, the same as everywhere on a Mac.
        if bar != nil, event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c": selector?.take(.copy, from: self); return
            case "s": selector?.take(.save, from: self); return
            default: break
            }
        }
        if offersImage, event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "o" {
            selector?.chooseImage()
            return
        }
        switch event.keyCode {
        case 53: // Esc
            selector?.cancel()
        case 51 where selector?.gathering != nil, 117 where selector?.gathering != nil: // Delete, while gathering: the last taken goes
            selector?.dropLast()
        case 36, 76: // Return: confirms the area, else acts like a click where the pointer is
            if case .palette? = selector?.gathering { // for a palette: adds what is taken
                selector?.finishGathering()
                return
            }
            if selector?.mode == .screen { return }
            if selector?.mode == .window {
                // Asking, Return chooses the window under the pointer, then leaves the rest to the bar.
                if !asks || selector?.chosenWindow == nil { chooseHoveredWindow() }
                return
            }
            if area != nil {
                if !asks { confirm() }
                return
            }
            guard let p = localPointer else { return }
            if selector?.mode == .pick {
                selector?.picked(color(at: p))
            } else if following {
                current = p
                finishDrawing()
            } else {
                anchor = p
                current = p
                following = true
                selector?.areaStarted(in: self)
                selector?.refresh()
            }
        case 123: selector?.nudge(dx: -step, dy: 0)
        case 124: selector?.nudge(dx: step, dy: 0)
        case 125: selector?.nudge(dx: 0, dy: -step)
        case 126: selector?.nudge(dx: 0, dy: step)
        default: super.keyDown(with: event)
        }
    }

    /// Both corners are set: the area stays on screen, to adjust or confirm.
    private func finishDrawing() {
        following = false
        confirmOnRelease = false
        pressDragged = false
        if let r = drawnArea, r.width >= minimumSide, r.height >= minimumSide {
            area = r
        }
        anchor = nil
        current = nil
        updateHover()
        updateCursor()
        updateBar()
        selector?.refresh()
    }

    private func resize(_ h: Handle, to target: NSPoint) {
        guard var r = area else { return }
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        if h.movesLeft { minX = min(max(target.x, 0), maxX - minimumSide) }
        if h.movesRight { maxX = max(min(target.x + 1, bounds.width), minX + minimumSide) }
        if h.movesBottom { minY = min(max(target.y, 0), maxY - minimumSide) }
        if h.movesTop { maxY = max(min(target.y + 1, bounds.height), minY + minimumSide) }
        r = NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        area = r
    }

    func confirm() {
        guard let area else { return }
        selector?.finishZone(area.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY), image: crop(area), scale: scale)
    }

    /// The frozen screen inside an area of this view.
    private func crop(_ r: NSRect) -> CGImage? {
        guard let image else { return nil }
        let pixels = CGRect(x: r.minX * scale, y: (bounds.height - r.maxY) * scale,
                            width: r.width * scale, height: r.height * scale).integral
        return image.cropping(to: pixels)
    }

    /// Color of the frozen screen at a point (its center pixel), in sRGB.
    private func color(at p: NSPoint) -> NSColor? {
        guard let image else { return nil }
        let x = min(max(Int((p.x + 0.5) * scale), 0), image.width - 1)
        let y = min(max(Int((bounds.height - p.y - 0.5) * scale), 0), image.height - 1)
        guard let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
        return Self.sRGB(of: pixel)
    }

    /// One pixel, drawn into an sRGB pixel: ColorSync converts it from the screen's profile, so a
    /// color shown from its sRGB code comes back with that code. (NSBitmapImageRep's `colorAt`
    /// read the screen's bytes as Generic RGB, gamma 1.8: every color came back lighter.)
    static func sRGB(of pixel: CGImage) -> NSColor? {
        var bytes = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return NSColor(srgbRed: CGFloat(bytes[0]) / 255, green: CGFloat(bytes[1]) / 255, blue: CGFloat(bytes[2]) / 255, alpha: 1)
    }

    // MARK: Hover

    private func updateHover() {
        switch selector?.mode {
        case .window:
            let id = selector?.hoveredWindow?.windowID
            let rect = selector?.hoveredRect
            if id != hoveredWindowID || rect != hoveredRect {
                hoveredWindowID = id
                hoveredRect = rect
                if id != nil { hot = HotState() } // each window (or part) pops in on its own
                setHot(id != nil, animated: true)
            }
        case .zone:
            var inside = false
            if !asks, let area, case .none = drag, let p = exactPointer {
                inside = area.contains(p) && handle(at: p, of: area) == nil
            }
            setHot(inside, animated: true)
        default:
            break
        }
    }

    private func updateCursor() {
        guard let selector else { return }
        if pointerOnBar {
            NSCursor.arrow.set()
            return
        }
        switch selector.mode {
        case .pick:
            NSCursor.crosshair.set()
        case .screen:
            NSCursor.arrow.set()
        case .window:
            (selector.hoveredWindow != nil ? NSCursor.pointingHand : NSCursor.crosshair).set()
        case .zone:
            if case .inside(_, _, true) = drag {
                NSCursor.closedHand.set()
                return
            }
            if case .handle(let h, _) = drag {
                Self.resizeCursor(h).set()
                return
            }
            guard let area, let p = exactPointer else {
                NSCursor.crosshair.set()
                return
            }
            if let h = handle(at: p, of: area) {
                Self.resizeCursor(h).set()
            } else if area.contains(p) {
                (asks ? NSCursor.openHand : NSCursor.pointingHand).set()
            } else {
                NSCursor.crosshair.set()
            }
        }
    }

    private static func resizeCursor(_ h: Handle) -> NSCursor {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition = switch h {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .right: .right
            case .bottomRight: .bottomRight
            case .bottom: .bottom
            case .bottomLeft: .bottomLeft
            case .left: .left
            }
            return NSCursor.frameResize(position: position, directions: .all)
        }
        if h == .left || h == .right { return .resizeLeftRight }
        if h == .top || h == .bottom { return .resizeUpDown }
        return .crosshair
    }

    /// The hover's appearance, on a spring: a value that eases to 1 (or 0) with a slight overshoot.
    struct HotState {
        var value: CGFloat = 0
        var velocity: CGFloat = 0
        var target: CGFloat = 0
    }

    private func setHot(_ on: Bool, animated: Bool) {
        let target: CGFloat = on ? 1 : 0
        guard hot.target != target || !animated else { return }
        hot.target = target
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            hot.value = target
            hot.velocity = 0
            needsDisplay = true
            return
        }
        guard hoverTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.stepHover() }
        }
        RunLoop.main.add(timer, forMode: .common) // keeps going while a button is held
        hoverTimer = timer
    }

    private func stepHover() {
        // Kanif's `slow` spring (what changes colour), drawn here frame by frame.
        let stiffness = CGFloat(KanifUI.slowSpring.stiffness), damping = CGFloat(KanifUI.slowSpring.damping)
        let dt: CGFloat = 1.0 / 120
        let force = -stiffness * (hot.value - hot.target) - damping * hot.velocity
        hot.velocity += force * dt
        hot.value += hot.velocity * dt
        if abs(hot.value - hot.target) < 0.002, abs(hot.velocity) < 0.02 {
            hot.value = hot.target
            hot.velocity = 0
            hoverTimer?.invalidate()
            hoverTimer = nil
        }
        needsDisplay = true
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        paint(in: ctx)
    }

    /// Everything the overlay shows, over the frozen screen. Also used, off screen, by SelectionSnapshot.
    func paint(in ctx: CGContext) {
        if selector?.mode == .window {
            paintWindowMode(in: ctx)
            return
        }
        if selector?.mode == .screen {
            // The whole screen is taken: nothing to dim, its edge says so.
            ctx.setStrokeColor(NSColor.selectedTextBackgroundColor.cgColor)
            ctx.setLineWidth(6)
            ctx.stroke(bounds.insetBy(dx: 3, dy: 3))
            return
        }
        let picking = selector?.mode == .pick
        let rect = picking ? nil : (area ?? drawnArea)

        // Dim everything but the area (not when picking a color: colors stay true).
        if !picking {
            ctx.setFillColor(NSColor.black.withAlphaComponent(rect == nil ? 0.15 : 0.35).cgColor)
            ctx.addRect(bounds)
            if let rect { ctx.addRect(rect) }
            ctx.fillPath(using: .evenOdd)
        }

        if let rect {
            if area != nil { paintVeil(over: rect, in: ctx) }
            paintAreaFrame(rect, axes: true, in: ctx)
            if area != nil {
                paintHandles(of: rect, in: ctx)
                paintBadge(over: rect, in: ctx)
            }
            // Above the area, clear of its handles; inside it when there is no room above.
            let labelY = rect.maxY + 22 < bounds.maxY - 30 ? rect.maxY + 19 : rect.maxY - 19
            drawPill("\(Int(rect.width)) × \(Int(rect.height))", center: NSPoint(x: rect.midX, y: labelY))
        }

        guard let p = localPointer else { return }
        let moving: Bool = if case .inside(_, _, true) = drag { true } else { false }
        if !moving && !pointerOnBar {
            drawCrosshair(at: p, in: ctx)
            drawLoupe(at: p, in: ctx)
        }
        drawPill(hint, center: NSPoint(x: bounds.midX, y: bounds.maxY - 48))
    }

    /// Picking: what a click does, which depends on what is gathered.
    private var pickHint: String {
        switch selector?.gathering {
        case nil:
            return "Click to take the color · arrows: move by one point · ↩: same as a click"
        case .palette(let room):
            return (selector?.gathered.count ?? 0) < room
                ? "Click to add the color · ⌫: remove the last · ↩: add to the palette"
                : "The palette is full · ⌫: remove the last · ↩: add to the palette"
        }
    }

    /// What the pill at the top of the screen says: what a click does here, and the keys.
    var hint: String {
        let verb = selector?.action.verb ?? "capture"
        let what = selector?.mode == .pick
            ? pickHint
            : area != nil && asks
            ? "Drag the handles to adjust, or inside to move · ⌘C: copy · ⌘S: save"
            : area != nil
            ? "Click inside to \(verb) · drag the handles to adjust, or inside to move · ↩: \(verb)"
            : following
            ? "Click the second corner, or drag · arrows: move by one point"
            : "Drag across the area, or click its first corner · arrows: move by one point · ↩: same as a click"
        return what + (offersImage ? " · ⌘O: open an image" : "") + " · Esc: cancel"
    }

    /// Everything dimmed but the window under the pointer, outlined like an area, with its app and size.
    private func paintWindowMode(in ctx: CGContext) {
        let hovered = selector?.hoveredWindow
        let lit = selector?.hoveredRect
        let local = lit.map { $0.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY) }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.addRect(bounds)
        if let local { ctx.addRect(local) }
        ctx.fillPath(using: .evenOdd)
        if let local, let hovered {
            paintVeil(over: local, in: ctx)
            paintAreaFrame(local, axes: false, in: ctx)
            if selector?.chosenWindow == nil { paintBadge(over: local, in: ctx) }
            if local.intersects(bounds) {
                let visible = local.intersection(bounds)
                let size = lit?.size ?? hovered.frame.size
                drawPill("\(hovered.ownerName) · \(Int(size.width)) × \(Int(size.height))",
                         center: NSPoint(x: visible.midX, y: visible.midY - (selector?.chosenWindow == nil ? 44 : 0)))
            }
        }
        if localPointer != nil {
            let verb = selector?.action.verb ?? "capture"
            let hint = selector?.scrolling == true && selector?.chosenWindow == nil ? "Click where the window scrolls · Esc: cancel"
                : selector?.chosenWindow != nil
                ? "Click \(selector?.scrolling == true ? "elsewhere" : "another window") to change · ⌘C: copy · ⌘S: save · Esc: cancel"
                : "Click a window to \(verb) it · Esc: cancel"
            drawPill(hint, center: NSPoint(x: bounds.midX, y: bounds.maxY - 48))
        }
    }

    /// The area's outline and, inside, the lines joining the middles of opposite sides: white dashes
    /// over a faint dark line, so they read on light and dark screens alike.
    private func paintAreaFrame(_ r: NSRect, axes: Bool, in ctx: CGContext) {
        let outline = r.insetBy(dx: -0.5, dy: -0.5)
        let midX = floor(r.midX) + 0.5, midY = floor(r.midY) + 0.5
        func path() -> CGPath {
            let path = CGMutablePath()
            path.addRect(outline)
            if axes {
                path.move(to: CGPoint(x: midX, y: outline.minY))
                path.addLine(to: CGPoint(x: midX, y: outline.maxY))
                path.move(to: CGPoint(x: outline.minX, y: midY))
                path.addLine(to: CGPoint(x: outline.maxX, y: midY))
            }
            return path
        }
        ctx.saveGState()
        ctx.setLineWidth(1)
        ctx.addPath(path())
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.3).cgColor)
        ctx.strokePath()
        ctx.addPath(path())
        ctx.setLineDash(phase: 0, lengths: [4, 3])
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Round handles: dark centers in a white ring, with a soft shadow.
    private func paintHandles(of r: NSRect, in ctx: CGContext) {
        let d: CGFloat = 9
        for h in handles(of: r) {
            let c = h.position(in: r)
            let dot = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor.black.withAlphaComponent(0.4).cgColor)
            ctx.setFillColor(NSColor(white: 0.22, alpha: 0.9).cgColor)
            ctx.fillEllipse(in: dot)
            ctx.restoreGState()
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: dot.insetBy(dx: 0.75, dy: 0.75))
        }
    }

    /// While the pointer is over what a click would capture (the area, the window): a tint of
    /// macOS's text highlight colour (System Settings › Appearance; it follows light and dark mode)
    /// at half opacity, as Parallels Toolbox does. Lighter than a dark veil, so a window under the
    /// pointer reads as chosen, not switched off…
    private func paintVeil(over r: NSRect, in ctx: CGContext) {
        let presence = min(max(hot.value, 0), 1)
        guard presence > 0.001 else { return }
        ctx.setFillColor(NSColor.selectedTextBackgroundColor.withAlphaComponent(0.5 * presence).cgColor)
        ctx.fill(r)
    }

    /// …and in its middle, over the lines, what a click does.
    private func paintBadge(over r: NSRect, in ctx: CGContext) {
        let v = hot.value
        guard v > 0.001 else { return }
        let presence = min(max(v, 0), 1)
        let visible = r.intersection(bounds)
        guard visible.width >= 60, visible.height >= 60 else { return }
        let size: CGFloat = 46 * (0.84 + 0.16 * v)
        let disc = CGRect(x: visible.midX - size / 2, y: visible.midY - size / 2, width: size, height: size)
        ctx.saveGState()
        ctx.setAlpha(presence)
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 10, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.fillEllipse(in: disc)
        ctx.restoreGState()
        if let symbol = actionSymbol(pointSize: 19 * (0.84 + 0.16 * v)) {
            let s = symbol.size
            symbol.draw(in: NSRect(x: disc.midX - s.width / 2, y: disc.midY - s.height / 2, width: s.width, height: s.height),
                        from: .zero, operation: .sourceOver, fraction: presence)
        }
    }

    private func actionSymbol(pointSize: CGFloat) -> NSImage? {
        let name = selector?.action.symbol ?? "camera.fill"
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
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
            drawPill(ColorWindow.shared.hex(RGBColor(color)), center: NSPoint(x: loupe.midX, y: loupe.minY - 14), swatch: color)
        } else if let primary = NSScreen.screens.first {
            let gx = Int(screenFrame.minX + p.x)
            let gy = Int(primary.frame.maxY - (screenFrame.minY + p.y) - 1)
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

    // MARK: Developer aid

    /// The bar, drawn over the rest (it is a view of its own on screen).
    func paintBar(in ctx: CGContext) {
        if let bar { paint(bar.bar, in: bar.frame, ctx) }
        if let imageBar { paint(imageBar.bar, in: imageBar.frame, ctx) }
        if let pickPlate { paint(pickPlate.bar, in: pickPlate.frame, ctx) }
    }

    private func paint(_ view: some View, in frame: NSRect, _ ctx: CGContext) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage else { return }
        ctx.draw(image, in: frame)
    }

    /// Puts the overlay in a given state for a snapshot.
    func setSnapshotState(drawing: (NSPoint, NSPoint)? = nil, area: NSRect? = nil, hot: Bool = false) {
        if let drawing {
            anchor = drawing.0
            current = drawing.1
            following = true
        }
        self.area = area
        self.hot = HotState(value: hot ? 1 : 0, velocity: 0, target: hot ? 1 : 0)
    }
}

/// Developer aid: `Kanif --snapshot-selection <folder> [--background file.png]` draws the selector's
/// states off screen into PNGs (no window, no screen capture): before the first corner, while
/// drawing, the area to adjust, the pointer over it, over a handle, window mode, the bar, the
/// plate of Open Image… while selecting to read, and the loupe of Colors… and its plate.
@MainActor
enum SelectionSnapshot {
    static func render(to folder: String, background path: String?) {
        let size = NSSize(width: 1280, height: 800)
        let scale: CGFloat = 2
        let background = backgroundImage(path, pixels: CGSize(width: size.width * scale, height: size.height * scale))
        let screen = NSRect(origin: .zero, size: size)
        let area = NSRect(x: 360, y: 250, width: 520, height: 320)
        let window = ZoneSelector.ScreenWindow(frame: NSRect(x: 300, y: 180, width: 640, height: 440), windowID: 1,
                                               ownerPID: 0, ownerName: "Safari")
        let states: [(String, ZoneSelector.Mode, NSPoint, (SelectionOverlay) -> Void)] = [
            ("1-aim", .zone, NSPoint(x: 360, y: 569), { _ in }),
            ("2-drawing", .zone, NSPoint(x: 879, y: 250), { $0.setSnapshotState(drawing: (NSPoint(x: 360, y: 569), NSPoint(x: 879, y: 250))) }),
            ("3-area", .zone, NSPoint(x: 1010, y: 640), { $0.setSnapshotState(area: area) }),
            ("4-over-area", .zone, NSPoint(x: 700, y: 330), { $0.setSnapshotState(area: area, hot: true) }),
            ("5-handle", .zone, NSPoint(x: 880, y: 250), { $0.setSnapshotState(area: area) }),
            ("6-window", .window, NSPoint(x: 640, y: 420), { $0.setSnapshotState(hot: true) }),
            ("7-ask-area", .zone, NSPoint(x: 560, y: 224), { $0.setSnapshotState(area: area) }),
            ("8-ask-area-low", .zone, NSPoint(x: 1010, y: 640), { $0.setSnapshotState(area: area.offsetBy(dx: 0, dy: -230)) }),
            ("9-ask-window", .window, NSPoint(x: 640, y: 420), { $0.setSnapshotState(hot: true) }),
            ("10-ask-screen", .screen, NSPoint(x: 640, y: 420), { _ in }),
            ("11-read-aim", .zone, NSPoint(x: 360, y: 569), { _ in }),
            ("12-read-area", .zone, NSPoint(x: 700, y: 330), { $0.setSnapshotState(area: area, hot: true) }),
            ("13-ask-scroll", .window, NSPoint(x: 640, y: 420), { $0.setSnapshotState(hot: true) }),
            ("14-pick-color", .pick, NSPoint(x: 343, y: 420), { _ in }),
            ("15-pick-palette-start", .pick, NSPoint(x: 457, y: 700), { _ in }),
            ("16-pick-palette", .pick, NSPoint(x: 1074, y: 526), { _ in }),
            ("17-pick-palette-full", .pick, NSPoint(x: 1074, y: 526), { _ in }),
        ]
        // The Studio's Pick: what is gathered, and what is taken already.
        let page = ["#162D53", "#EE593F"].compactMap { RGBColor(parsing: $0)?.nsColor }
        let picks: [String: (ZoneSelector.Gathering, [NSColor])] = [
            "15-pick-palette-start": (.palette(room: 6), []),
            "16-pick-palette": (.palette(room: 6), Array(page.prefix(2))),
            "17-pick-palette-full": (.palette(room: 2), Array(page.prefix(2))),
        ]
        for (name, mode, pointer, setup) in states {
            let selector = ZoneSelector()
            let asking = name.contains("ask"), reading = name.contains("read")
            selector.prepareSnapshot(mode: mode, action: asking ? .ask : reading ? .readCode : .capture, pointer: pointer,
                                     windows: mode == .window ? [window] : [], offersImage: reading, scrolling: name.contains("scroll"),
                                     gathering: picks[name]?.0, gathered: picks[name]?.1 ?? [])
            if asking, mode == .window { selector.chooseWindow() }
            let overlay = SelectionOverlay(frame: screen, screenFrame: screen, image: background, scale: scale, selector: selector)
            setup(overlay)
            guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.scaleBy(x: scale, y: scale)
            if let background { ctx.draw(background, in: screen) }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            overlay.updateBar()
            overlay.paint(in: ctx)
            NSGraphicsContext.current = nil
            overlay.paintBar(in: ctx)
            guard let image = ctx.makeImage(),
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { continue }
            let file = URL(fileURLWithPath: folder).appendingPathComponent("selection-\(name).png")
            try? png.write(to: file)
            print("snapshot \(file.path)")
        }
    }

    /// The picture given (filling the screen), else a soft gradient.
    private static func backgroundImage(_ path: String?, pixels: CGSize) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let full = CGRect(origin: .zero, size: pixels)
        if let path, let picture = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            // Fill the screen, cropping what overflows.
            let k = max(pixels.width / CGFloat(picture.width), pixels.height / CGFloat(picture.height))
            let w = CGFloat(picture.width) * k, h = CGFloat(picture.height) * k
            ctx.interpolationQuality = .high
            ctx.draw(picture, in: CGRect(x: (pixels.width - w) / 2, y: (pixels.height - h) / 2, width: w, height: h))
        } else {
            let colors = [NSColor(srgbRed: 0.15, green: 0.3, blue: 0.6, alpha: 1).cgColor,
                          NSColor(srgbRed: 0.96, green: 0.7, blue: 0.45, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: full.maxX, y: full.maxY), options: [])
            }
        }
        return ctx.makeImage()
    }
}
