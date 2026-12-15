import AppKit
import SwiftUI

// The one menu of Kanif: every value that opens choices uses it, in the panel, in the settings and in
// the tools' windows (`opensMenu`, ValuePicker). Only right-clicks keep macOS's own menus.

/// One line of a menu.
struct MenuLine: Identifiable {
    enum Kind: Equatable { case choice(chosen: Bool), toggle(on: Bool), action, header, divider }
    var id = ""
    var title = ""
    var kind = Kind.divider
    /// A color, in front of its name.
    var swatch: NSColor?
    var run: () -> Void = {}

    /// One value among several: chosen, the menu closes.
    static func choice(_ title: String, chosen: Bool, swatch: NSColor? = nil, run: @escaping () -> Void) -> MenuLine {
        MenuLine(title: title, kind: .choice(chosen: chosen), swatch: swatch, run: run)
    }
    /// On or off: the menu stays.
    static func toggle(_ title: String, on: Bool, run: @escaping () -> Void) -> MenuLine { MenuLine(title: title, kind: .toggle(on: on), run: run) }
    /// Something to do, once the menu has closed.
    static func action(_ title: String, run: @escaping () -> Void) -> MenuLine { MenuLine(title: title, kind: .action, run: run) }
    /// The title of a group of choices, or a word on an empty list.
    static func header(_ title: String) -> MenuLine { MenuLine(title: title, kind: .header) }
    static var divider: MenuLine { MenuLine() }

    /// Every value of a setting, the one it has checked.
    static func choices<Value: Equatable>(_ options: [Value], _ selection: Binding<Value>, title: (Value) -> String) -> [MenuLine] {
        options.map { option in .choice(title(option), chosen: option == selection.wrappedValue) { selection.wrappedValue = option } }
    }

    var height: CGFloat {
        switch kind {
        case .divider: 2 * KanifUI.Space.s + 1
        case .header: 26
        default: KanifUI.Space.row
        }
    }
    var selectable: Bool { kind != .divider && kind != .header }
}

/// The menu on the screen, one at a time. Kanif's: the panel's background, corners, rows and blue, and
/// its spring (PanelMotion): the frame grows out of the value, its content fading in as it nears its
/// size; closing is the same backwards, a little quicker. It works as macOS's: it opens as the button
/// goes down; a click chooses, or press, drag and release; a click anywhere else only closes it, and
/// nothing under it reacts; arrows, Return, Esc, first letters; longer than the screen, it scrolls.
@MainActor
final class KanifMenu: ObservableObject {
    static let shared = KanifMenu()
    enum Edge { case leading, trailing }

    @Published private(set) var lines: [MenuLine] = []
    @Published private(set) var highlighted: String?

    private var content: () -> [MenuLine] = { [] }
    private var window: MenuWindow?
    /// The last one closed, for as long as it takes to go back into its value.
    private weak var leaving: MenuWindow?
    /// What was pressed to open it, on the screen.
    private var target: NSRect = .zero
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    /// Until the button that opened it goes up: a release on a line chooses it.
    private var holding = false
    private var closed: () -> Void = {}

    var isOpen: Bool { window != nil }
    /// Where the menu is, or is going while it opens.
    var frame: NSRect { window?.target ?? .zero }
    /// Whether a click at this point of the screen is for the menu: on it, or on the value that opened it.
    func covers(_ point: NSPoint) -> Bool { isOpen && (frame.contains(point) || target.contains(point)) }
    /// For the tests, far from any screen: what stands for its visible part.
    var testArea: NSRect?
    var panel: NSPanel? { window }

    static let padding = KanifUI.Space.s
    /// From a line's edge to its text; with the padding, from the menu's.
    static let textInset = KanifUI.Space.m

    // MARK: Opening and closing

    /// Under `target` (on the screen), or above it when there is more room there. `edge`: the side of
    /// the value its text lines up with, `inset` from the target's edge. `held`: opened by a press, the button still down.
    /// `content` is read again after each switch.
    func open(under target: NSRect, inset: CGFloat = 0, edge: Edge, from parent: NSWindow, held: Bool,
              _ content: @escaping () -> [MenuLine], closed: @escaping () -> Void) {
        close()
        self.content = content
        self.closed = closed
        self.target = target
        let anchor = target.insetBy(dx: min(inset, target.width / 2), dy: 0)
        lines = Self.named(content())
        highlighted = nil
        holding = held
        let size = Self.size(of: lines)
        let screen = parent.screen ?? NSScreen.main
        let area = testArea ?? screen?.visibleFrame ?? .zero
        let gap = KanifUI.Space.xs, margin = KanifUI.Space.s
        let below = anchor.minY - gap - area.minY - margin, above = area.maxY - margin - anchor.maxY - gap
        let goesUp = size.height > below && above > below
        let height = min(size.height, goesUp ? above : below).rounded(.down)
        let inset = Self.padding + Self.textInset
        let x = edge == .leading ? anchor.minX - inset : anchor.maxX + inset - size.width
        let place = NSRect(x: min(max(x, area.minX + margin), area.maxX - margin - size.width).rounded(),
                            y: (goesUp ? anchor.maxY + gap : anchor.minY - gap - height).rounded(),
                            width: size.width, height: height)
        // Born along the value, as tall as two corners.
        let width = min(max(anchor.width, 2 * MenuPanel.radius), place.width)
        let seed = NSRect(x: min(max(anchor.midX - width / 2, place.minX), place.maxX - width),
                          y: goesUp ? place.minY : place.maxY - 2 * MenuPanel.radius, width: width, height: 2 * MenuPanel.radius)
        let menu = MenuWindow(view: KanifMenuView(menu: self), contentHeight: size.height, from: seed, to: place)
        menu.moved = { [weak self] in self?.hover($0) }
        menu.level = parent.level
        menu.appearance = parent.effectiveAppearance
        window = menu
        menu.show(over: parent)
        watch(parent)
    }

    /// `atOnce`: a tool is about to freeze the screen, the menu must not be in the picture, even if it
    /// was already closing the slow way (a capture launched by a choice in it).
    func close(atOnce: Bool = false) {
        if atOnce { leaving?.leave(atOnce: true) }
        guard let menu = window else { return }
        window = nil
        leaving = menu
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        let done = closed
        closed = {}
        done()
        menu.leave(atOnce: atOnce)
    }

    /// Each line its own id, whatever the titles.
    private static func named(_ lines: [MenuLine]) -> [MenuLine] {
        lines.enumerated().map { index, line in
            var line = line
            line.id = "\(index) \(line.title)"
            return line
        }
    }

    private static func size(of lines: [MenuLine]) -> CGSize {
        let font = NSFont.systemFont(ofSize: KanifUI.Size.body)
        var width: CGFloat = 130, height = padding * 2
        for line in lines {
            height += line.height
            let mark: CGFloat = switch line.kind { case .toggle: KanifUI.switchSize.width; case .choice: KanifMenuView.checkWidth; default: 0 }
            let text = (line.title as NSString).size(withAttributes: [.font: font]).width
            let swatch = line.swatch == nil ? 0 : KanifMenuView.swatchWidth + KanifUI.Space.s
            width = max(width, ceil(text) + swatch + (mark > 0 ? KanifUI.Space.l + mark : 0) + 2 * (textInset + padding))
        }
        return CGSize(width: min(width, 420), height: height)
    }

    // MARK: Pointer and keyboard

    /// While the menu is open every click, key and scroll goes through here first: nothing under it
    /// reacts. It goes with the window it came from, and when another app comes forward.
    private func watch(_ parent: NSWindow) {
        let used: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        monitors = [
            NSEvent.addLocalMonitorForEvents(matching: used) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
            },
            // A click in another app (not in the tests, which the user's own clicks would close).
            testArea != nil ? nil : ClicksElsewhere.watch(but: { [weak self] in self?.covers($0) ?? false }) { [weak self] in self?.close() },
        ].compactMap { $0 }
        observers = [(NSApplication.didResignActiveNotification, nil as AnyObject?), (NSWindow.willCloseNotification, parent),
                     (NSWindow.willMiniaturizeNotification, parent)].map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            }
        }
    }

    /// Whether the menu has used the event.
    private func handle(_ event: NSEvent) -> Bool {
        guard let window else { return false }
        if event.type == .keyDown { return key(event) }
        let point = event.screenPoint
        switch event.type {
        case .scrollWheel:
            if frame.contains(point) {
                window.scroll(by: event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10)
                hover(point)
            }
        case .leftMouseDragged:
            hover(point)
        case .leftMouseDown:
            if frame.contains(point) { holding = true; hover(point) } else { close() }
        case .rightMouseDown, .otherMouseDown:
            if !frame.contains(point) { close() }
        case .leftMouseUp:
            guard holding else { return true }
            holding = false
            if let line = line(at: point) { choose(line) }
            // The click that opened it ends on the value: it stays. Dragged away and released: it goes.
            else if !frame.contains(point), !target.insetBy(dx: -4, dy: -4).contains(point) { close() }
        default: break
        }
        return true
    }

    private func key(_ event: NSEvent) -> Bool {
        let usable = lines.filter(\.selectable)
        guard !usable.isEmpty else { close(); return true }
        let index = usable.firstIndex { $0.id == highlighted }
        switch event.keyCode {
        case 125: light(usable[index.map { min($0 + 1, usable.count - 1) } ?? 0])
        case 126: light(usable[index.map { max($0 - 1, 0) } ?? usable.count - 1])
        case 115: light(usable[0])
        case 119: light(usable[usable.count - 1])
        case 36, 76, 49: if let index { choose(usable[index]) } else { close() }
        case 53, 48: close()
        default:
            // A shortcut (⌘W, ⌘Q…) closes it and does its work.
            if !event.modifierFlags.intersection([.command, .control]).isEmpty { close(); return false }
            // The next line that starts with this letter, round again at the end.
            guard let typed = event.charactersIgnoringModifiers?.lowercased(), !typed.isEmpty else { return true }
            let start = index.map { $0 + 1 } ?? 0
            if let match = (usable[start...] + usable[..<start]).first(where: { $0.title.lowercased().hasPrefix(typed) }) { light(match) }
        }
        return true
    }

    /// By the keyboard: kept in sight, and said by VoiceOver, whose cursor stays on the value.
    private func light(_ line: MenuLine) {
        highlighted = line.id
        if let top = top(of: line) { window?.reveal(top, line.height) }
        guard NSWorkspace.shared.isVoiceOverEnabled, let parent = window?.parent else { return }
        let state = switch line.kind { case .choice(true): ", selected"; case .toggle(let on): on ? ", on" : ", off"; default: "" }
        NSAccessibility.post(element: parent, notification: .announcementRequested,
                             userInfo: [.announcement: line.title + state, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func hover(_ point: NSPoint) {
        let id = line(at: point)?.id
        if highlighted != id { highlighted = id }
    }

    private func top(of line: MenuLine) -> CGFloat? {
        guard let index = lines.firstIndex(where: { $0.id == line.id }) else { return nil }
        return lines[..<index].reduce(Self.padding) { $0 + $1.height }
    }

    private func line(at point: NSPoint) -> MenuLine? {
        guard let window, frame.insetBy(dx: Self.padding / 2, dy: 0).contains(point) else { return nil }
        let y = frame.maxY - point.y + window.scrolled
        var top = Self.padding
        for line in lines {
            if y >= top, y < top + line.height { return line.selectable ? line : nil }
            top += line.height
        }
        return nil
    }

    func choose(_ line: MenuLine) {
        switch line.kind {
        case .toggle:
            line.run()
            lines = Self.named(content())
        case .action:
            close()
            DispatchQueue.main.async { line.run() } // it may open a panel that takes over
        default:
            line.run()
            close()
        }
    }
}

// MARK: - Its window

/// The menu's window: Kanif's background drawn with the frame, and the lines inside, where they will
/// be once it is open, clipped meanwhile. Never takes the keyboard from the window it came from.
private final class MenuWindow: NSPanel {
    let target: NSRect
    private(set) var scrolled: CGFloat = 0
    var moved: (NSPoint) -> Void = { _ in }

    private let seed: NSRect
    private let contentHeight: CGFloat
    private let background = MenuBackground()
    private let clip = NSView()
    private let host: NSHostingView<KanifMenuView>
    private let motion = PanelMotion()

    init(view: KanifMenuView, contentHeight: CGFloat, from seed: NSRect, to target: NSRect) {
        self.seed = seed
        self.target = target
        self.contentHeight = contentHeight
        host = NSHostingView(rootView: view)
        super.init(contentRect: target, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        host.sizingOptions = []
        host.safeAreaRegions = []
        clip.wantsLayer = true
        clip.layer?.masksToBounds = true
        clip.layer?.cornerRadius = MenuPanel.radius
        clip.layer?.cornerCurve = .continuous
        background.moved = { [weak self] in self?.moved($0) }
        contentView = background
        background.addSubview(clip)
        clip.addSubview(host)
    }

    override var canBecomeKey: Bool { false }

    private static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Grows out of the value, on the panel's spring; with Reduce Motion, a fade only.
    func show(over parent: NSWindow) {
        layOut(Self.still ? 1 : 0)
        clip.alphaValue = Self.still ? 1 : 0
        alphaValue = 0
        parent.addChildWindow(self, ordered: .above)
        fade(self, to: 1, over: Self.still ? 0.12 : 0.06)
        guard !Self.still else { return }
        let s = KanifUI.menuSpring
        motion.start(PanelMove(curve: .spring(duration: s.duration, bounce: s.bounce), apply: { [weak self] in self?.layOut($0) },
                               near: { [weak self] in if let self { fade(clip, to: 1, over: s.fade) } }, done: {}),
                     on: parent.screen ?? NSScreen.main)
    }

    /// The opening backwards: the lines fade out, the frame goes back into the value. The menu is
    /// already out of reach: the next click goes to what is under it.
    func leave(atOnce: Bool) {
        ignoresMouseEvents = true
        let gone = { [self] in
            motion.stop()
            parent?.removeChildWindow(self)
            orderOut(nil)
        }
        guard !atOnce else { return gone() }
        let s = KanifUI.menuSpring
        guard !Self.still else {
            fade(self, to: 0, over: 0.12)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { MainActor.assumeIsolated(gone) }
            return
        }
        motion.move?.near = nil // an opening cut short: its lines don't fade in now
        fade(clip, to: 0, over: s.fade)
        let duration = s.duration * s.closing
        let length = PanelMove.Curve.settleTime(duration: duration, bounce: s.bounce)
        let from = reached
        var move = PanelMove(curve: .springBackwards(duration: duration, bounce: s.bounce, length: length),
                             apply: { [weak self] p in self?.layOut(from * (1 - p)) }, done: gone)
        move.cues = [(max(0, length - 0.06), { [weak self] in if let self { fade(self, to: 0, over: 0.06) } })]
        motion.start(move, on: screen ?? NSScreen.main)
    }

    private func fade(_ what: NSAnimatablePropertyContainer & NSObject, to alpha: CGFloat, over duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            (what.animator() as? NSView)?.alphaValue = alpha
            (what.animator() as? NSWindow)?.alphaValue = alpha
        }
    }

    /// How far it has grown: 0 at the value, 1 open, a little more for a moment on the spring.
    private var reached: CGFloat = 0

    /// Edge by edge on whole points: the edge against the value never moves.
    private func layOut(_ p: CGFloat) {
        reached = p
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (a + (b - a) * p).rounded() }
        let minX = between(seed.minX, target.minX), maxX = between(seed.maxX, target.maxX)
        let minY = between(seed.minY, target.minY), maxY = between(seed.maxY, target.maxY)
        let frame = NSRect(x: minX, y: minY, width: max(maxX - minX, 2 * MenuPanel.radius), height: max(maxY - minY, 2 * MenuPanel.radius))
        setFrame(frame, display: true)
        clip.frame = NSRect(origin: .zero, size: frame.size)
        placeLines()
        invalidateShadow()
    }

    /// The lines stay where they will be on the screen; the frame uncovers them.
    private func placeLines() {
        let top = target.maxY - frame.minY + scrolled
        host.frame = NSRect(x: target.minX - frame.minX, y: top - contentHeight, width: target.width, height: contentHeight)
        let more = contentHeight - target.height
        background.cut = (above: scrolled > 1, below: more - scrolled > 1)
    }

    func scroll(by delta: CGFloat) {
        scrolled = min(max(scrolled - delta, 0), max(contentHeight - target.height, 0))
        placeLines()
    }

    /// Keeps a line in sight, clear of the fades.
    func reveal(_ top: CGFloat, _ height: CGFloat) {
        let room = KanifUI.Space.xl
        if top - room < scrolled { scroll(by: scrolled - (top - room)) }
        if top + height + room > scrolled + target.height { scroll(by: scrolled + target.height - (top + height + room)) }
    }
}

/// Kanif's background under the lines, as MenuPanelFrame for the panel, and where the pointer is.
private final class MenuBackground: NSView {
    var moved: (NSPoint) -> Void = { _ in }
    private let fades = MenuFades()
    /// Lines out of sight: the cut one fades, as in the panel's list.
    var cut = (above: false, below: false) {
        didSet {
            if fades.superview == nil, cut.above || cut.below { addSubview(fades) }
            fades.frame = bounds
            if cut != oldValue { fades.cut = cut }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        KanifUI.body.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: MenuPanel.radius, yRadius: MenuPanel.radius).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { report(event) }
    override func mouseEntered(with event: NSEvent) { report(event) }
    override func mouseExited(with event: NSEvent) { moved(NSPoint(x: -1e6, y: -1e6)) }
    private func report(_ event: NSEvent) {
        if let window { moved(window.convertPoint(toScreen: event.locationInWindow)) }
    }
}

private final class MenuFades: NSView {
    var cut = (above: false, below: false) { didSet { needsDisplay = true } }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSBezierPath(roundedRect: bounds, xRadius: MenuPanel.radius, yRadius: MenuPanel.radius).addClip()
        let height = KanifUI.Space.xl
        let gradient = NSGradient(starting: KanifUI.body, ending: KanifUI.body.withAlphaComponent(0))
        if cut.below { gradient?.draw(in: NSRect(x: 0, y: 0, width: bounds.width, height: height), angle: 90) }
        if cut.above { gradient?.draw(in: NSRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height), angle: -90) }
    }
}

// MARK: - Its lines

private struct KanifMenuView: View {
    @ObservedObject var menu: KanifMenu
    static let checkWidth: CGFloat = 14, swatchWidth: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            ForEach(menu.lines) { line in
                Group {
                    switch line.kind {
                    case .divider:
                        KanifUI.lineColor.frame(height: 1)
                    case .header:
                        Text(line.title).font(.system(size: KanifUI.Size.caption, weight: .medium)).foregroundStyle(KanifUI.secondaryColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    default:
                        row(line)
                    }
                }
                .padding(.horizontal, line.selectable ? 0 : KanifMenu.textInset)
                .frame(height: line.height)
            }
        }
        .padding(KanifMenu.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .kanifInk()
    }

    private func row(_ line: MenuLine) -> some View {
        let lit = menu.highlighted == line.id
        return HStack(spacing: 0) {
            if let swatch = line.swatch {
                Circle().fill(Color(nsColor: swatch)).frame(width: Self.swatchWidth, height: Self.swatchWidth)
                    .overlay(Circle().strokeBorder(KanifUI.lineColor, lineWidth: 1))
                    .padding(.trailing, KanifUI.Space.s)
            }
            Text(line.title).font(.system(size: KanifUI.Size.body)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            switch line.kind {
            case .choice(let chosen):
                Image(systemName: "checkmark").font(.system(size: KanifUI.Glyph.small, weight: .medium))
                    .foregroundStyle(lit ? Color.white : KanifUI.accentColor).opacity(chosen ? 1 : 0)
                    .frame(width: Self.checkWidth)
            case .toggle(let on):
                Toggle(line.title, isOn: .constant(on))
                    .kanifSwitch(tint: lit ? Color.white.opacity(0.35) : KanifUI.blueColor)
                    .allowsHitTesting(false)
            default: EmptyView()
            }
        }
        .foregroundStyle(lit ? Color.white : KanifUI.inkColor)
        .padding(.horizontal, KanifMenu.textInset)
        .frame(height: line.height)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(lit ? KanifUI.selectionColor : .clear))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { menu.choose(line) }
    }
}

// MARK: - What opens it

extension View {
    /// What opens Kanif's menu under it: `MenuValue`, and the target of a value in a row of the panel.
    /// `help`: its tooltip. `around`: how much larger than this view its target is; `inset`: from the
    /// target's edge to the value's text, which the menu's lines up with. `hover` and `opened`, for the
    /// value to light up; `openings` counts up to open it from the keyboard.
    func opensMenu(_ label: String, value: String = "", edge: KanifMenu.Edge = .trailing, help: String = "",
                   around: CGSize = .zero, inset: CGFloat = 0, openings: Int = 0,
                   hover: @escaping (Bool) -> Void = { _ in }, opened: @escaping (Bool) -> Void = { _ in },
                   lines: @escaping () -> [MenuLine]) -> some View {
        accessibilityHidden(true).overlay {
            MenuAnchor(label: label, value: value, edge: edge, help: help, inset: inset, openings: openings, hover: hover, opened: opened, lines: lines)
                .padding(.horizontal, -around.width).padding(.vertical, -around.height)
        }
    }
}

/// Laid over a value: it takes the press that opens the menu before anything under it. With keyboard
/// navigation on (System Settings › Keyboard), Tab reaches it, the space bar or ↓ opens it.
struct MenuAnchor: NSViewRepresentable {
    let label: String
    let value: String
    let edge: KanifMenu.Edge
    let help: String
    let inset: CGFloat
    let openings: Int
    let hover: (Bool) -> Void
    let opened: (Bool) -> Void
    let lines: () -> [MenuLine]

    func makeNSView(context: Context) -> AnchorView { AnchorView() }

    func updateNSView(_ view: AnchorView, context: Context) {
        let asked = view.spec.map { $0.openings != openings } ?? false
        view.spec = self
        view.isOn = context.environment.isEnabled // a page that isn't on screen is disabled
        view.toolTip = help.isEmpty ? nil : help
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.popUpButton)
        view.setAccessibilityLabel(label)
        view.setAccessibilityValue(value)
        if asked { DispatchQueue.main.async { view.open(held: false) } }
    }

    final class AnchorView: NSView {
        var spec: MenuAnchor?
        var isOn = true

        override func hitTest(_ point: NSPoint) -> NSView? { isOn ? super.hitTest(point) : nil }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { open(held: true) }
        override func accessibilityPerformPress() -> Bool { open(held: false); return isOn }

        func open(held: Bool) {
            guard isOn, let window, let spec else { return }
            KanifMenu.shared.open(under: window.convertToScreen(convert(bounds, to: nil)), inset: spec.inset, edge: spec.edge, from: window,
                                  held: held, spec.lines) { spec.opened(false) }
            spec.opened(true)
        }

        override var acceptsFirstResponder: Bool { isOn && NSApp.isFullKeyboardAccessEnabled }
        override var canBecomeKeyView: Bool { acceptsFirstResponder }
        override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill() }
        override var focusRingMaskBounds: NSRect { bounds }
        override func keyDown(with event: NSEvent) {
            if event.keyCode == 49 || event.keyCode == 125 { open(held: false) } else { super.keyDown(with: event) }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.filter { $0.owner === self && $0.options.contains(.activeAlways) }.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { if isOn { spec?.hover(true) } }
        override func mouseExited(with event: NSEvent) { spec?.hover(false) }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { spec?.hover(false) }
        }
    }
}
