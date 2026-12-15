import AppKit
import OSLog
import QuartzCore

/// The panel under the menu bar icon, drawn by Kanif rather than by an NSPopover, so that Kanif
/// moves it itself, always in the same way: its frame changes size on a spring, soft and slightly
/// elastic (`KanifUI.panelSpring`), the arrow staying on the icon, while its content is faded out.
/// From the tools to the wider settings and back; and as it opens, born at its arrow (`seed`),
/// the content fading in as the frame nears its size. Closed by the user (a click elsewhere or on
/// the icon, Esc), exactly the opening played backwards; closed by a tool it launches, quicker
/// (`KanifUI.panelClosing`), so that the capture can start: the content fades out as the frame
/// goes back into the arrow. An NSPopover
/// takes a new size at once, and moved by hand its arrow stays where it was.
///
/// It does what the popover did: it hangs from the menu bar, its arrow on the icon (along the
/// screen's edge when the icon is too close to it), closes on a click anywhere else, when another
/// app or window comes forward, on the icon or with Esc; it has the keyboard. Its background,
/// corners and arrow are drawn in AppKit (`MenuPanelFrame`) with the window's frame, the only
/// background, its edge left to macOS's shadow (a line of its own drew a second outline), so that nothing lags behind the frame; the SwiftUI content sits under the arrow,
/// clipped to the corners, without a background of its own. Its appearance is the app's, so Kanif's
/// theme (macOS's unless chosen), followed live; never the menu bar's own, which turns dark over a
/// dark wallpaper whatever macOS's mode.
@MainActor
final class MenuPanel: NSPanel {
    static let arrowHeight: CGFloat = 9
    /// How far the tip goes into the menu bar's bottom line: it meets the bar, no sliver between.
    static let intoMenuBar: CGFloat = 1
    static let arrowWidth: CGFloat = 22
    static let radius: CGFloat = 10
    /// From the screen's edge, when the icon is close to it.
    static let screenMargin: CGFloat = 8
    /// Where the panel is born as it opens and where it goes back as it closes: its arrow on a
    /// sliver of body.
    static let seed = CGSize(width: arrowWidth + 2 * radius, height: 2 * radius)

    /// The menu bar icon, in screen coordinates.
    var anchor: NSRect = .zero
    /// Its screen without the menu bar and the Dock: the panel hangs from its top.
    var screenArea: NSRect = .zero
    /// The content's size, under the arrow, as it is now (mid-move included).
    private(set) var contentSize: CGSize = .zero
    /// Keeps the panel open while something of Kanif has to take the focus (a folder chooser).
    var staysOpen = false
    /// A click anywhere else on the screen closes it (off in the tests, which the user's own clicks
    /// would close).
    var closesOnClicksElsewhere = true
    /// Called once the panel is closed and gone.
    var didClose: () -> Void = {}

    private let frameView = MenuPanelFrame()
    private let content: NSView
    private let motion = PanelMotion()
    private var clicksElsewhere: Any?
    /// The close under way: the opening played backwards (the user's), or the quick one (a tool's,
    /// or any with Reduce Motion), gone within `KanifUI.panelClosing`.
    private enum Closing { case backwards, quick }
    private var closing: Closing?

    init(content: NSView) {
        self.content = content
        super.init(contentRect: NSRect(x: 0, y: 0, width: KanifUI.Width.panel, height: 300), styleMask: [.borderless],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isMovable = false
        contentView = frameView
        content.wantsLayer = true
        content.layer?.cornerRadius = Self.radius
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        frameView.addSubview(content)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // MARK: Where it goes

    /// Where the panel goes for a content size: its frame, and its arrow's height.
    ///
    /// The arrow's tip just into the menu bar's bottom line (`intoMenuBar`), whatever the bar's
    /// height (on a Mac with a notch it is 38 pt for 22 pt icons), and the body an arrow lower.
    /// Never a tip deep in the bar, where its colour hides it, nor just short of the line: the
    /// eye then carries the arrow on across it and sees a second, ghost tip in the bar. With the
    /// menu bar hidden, the tip is at the icon.
    ///
    /// Centred on the icon, kept on screen, on whole points. Mid-move, its width goes two points
    /// at a time and each edge one point, both alike: no edge falls between two points, which
    /// macOS would round one way then the other, and which shimmers from one frame to the next.
    static func placement(for size: CGSize, under anchor: NSRect, in area: NSRect) -> (frame: NSRect, arrow: CGFloat) {
        let width = (size.width / 2).rounded() * 2
        let tip = (min(anchor.minY, area.maxY) + intoMenuBar).rounded()
        let arrow = arrowHeight, bodyTop = tip - arrow
        let height = size.height.rounded(.up) + arrow
        var x = (anchor.midX - width / 2).rounded()
        x = min(max(x, (area.minX + screenMargin).rounded()), (area.maxX - screenMargin - width).rounded())
        return (NSRect(x: x, y: bodyTop + arrow - height, width: width, height: height), arrow)
    }

    /// Where the arrow's tip is, from the panel's left edge: on the icon, clear of the corners.
    static func arrowX(for frame: NSRect, under anchor: NSRect) -> CGFloat {
        let inset = radius + arrowWidth / 2
        return min(max(anchor.midX - frame.minX, inset), frame.width - inset)
    }

    // MARK: Moving

    /// Takes `size` at once, stopping a move under way.
    func resize(to size: CGSize) {
        motion.settle()
        motion.stop()
        layOut(size)
    }

    /// Takes `size` on the panel's spring; `done` runs once it has settled.
    func spring(to size: CGSize, done: @escaping () -> Void) {
        let s = KanifUI.panelSpring
        move(to: size, along: .spring(duration: s.duration, bounce: s.bounce), near: nil, done: done)
    }

    /// For the tests: the panel's frame is moving.
    var isMoving: Bool { motion.move != nil }

    private func move(to size: CGSize, along curve: PanelMove.Curve, near: (() -> Void)?, done: @escaping () -> Void) {
        motion.settle()
        let from = contentSize
        // Paced by the icon's screen, frame by frame.
        motion.start(PanelMove(curve: curve, apply: { [weak self] p in
            self?.layOut(p == 1 ? size : CGSize(width: from.width + (size.width - from.width) * p,
                                                height: from.height + (size.height - from.height) * p))
        }, near: near, done: done), on: screen ?? NSScreen.main)
    }

    private func layOut(_ size: CGSize) {
        let (frame, arrow) = Self.placement(for: size, under: anchor, in: screenArea)
        contentSize = CGSize(width: frame.width, height: frame.height - arrow)
        setFrame(frame, display: true)
        content.frame = NSRect(x: 0, y: 0, width: frame.width, height: frame.height - arrow)
        frameView.arrowHeight = arrow
        frameView.arrowX = Self.arrowX(for: frame, under: anchor)
        invalidateShadow()
    }

    // MARK: Opening and closing

    /// Born at its arrow, the frame grows to `size` on the panel's spring, and the content fades
    /// in as it nears it, as between the tools and the settings. With Reduce Motion, a fade only.
    func open(size: CGSize) {
        closing = nil
        motion.stop()
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        content.alphaValue = still ? 1 : 0
        layOut(still ? size : Self.seed)
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = still ? 0.12 : 0.06
            animator().alphaValue = 1
        }
        if !still {
            let s = KanifUI.panelSpring
            move(to: size, along: .spring(duration: s.duration, bounce: s.bounce), near: { [weak self] in
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = PageSwapTiming.fadeIn
                    self?.content.animator().alphaValue = 1
                }
            }, done: {})
        }
        // A click in another app or on the desktop: the panel goes, as a popover would.
        guard closesOnClicksElsewhere else { return }
        clicksElsewhere = ClicksElsewhere.watch(but: { [weak self] in self?.covers($0) ?? false }) { [weak self] in self?.dismiss() }
    }

    /// Whether a click at this point of the screen is for the panel: on it (its shape, not the empty
    /// strip beside its arrow), on the menu of one of its values, or on its icon, which closes it itself.
    func covers(_ point: NSPoint) -> Bool {
        let inside = NSPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        return MenuPanelFrame.shape(in: frameView.bounds, arrowX: frameView.arrowX, arrowHeight: frameView.arrowHeight).contains(inside)
            || KanifMenu.shared.covers(point) || anchor.contains(point)
    }

    /// Closed by the user: the opening played backwards. The frame takes the spring in reverse
    /// (a breath outward, then back into the arrow faster and faster), the content fading out at
    /// the very moment it faded in, the panel itself at the end as it appeared. `quickly`: closed by
    /// a tool it launches; the content and the panel fade out as the frame goes back into the arrow,
    /// ease-in, gone before a capture is taken.
    ///
    /// A close under way goes on, but for one case: the user's, slow, when a tool asks. The tool is
    /// about to freeze the screen, so the quick close takes over from where the panel is (its size,
    /// its fades), and the panel is gone in time. Without it the user's close would carry on for
    /// half a second, its frame still full and white while its content fades: in the capture.
    func dismiss(quickly: Bool = false) {
        guard isVisible else { return }
        KanifMenu.shared.close(atOnce: quickly)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let quick = quickly || still
        if let closing, closing == .quick || !quick { return }
        closing = quick ? .quick : .backwards
        if let clicksElsewhere { NSEvent.removeMonitor(clicksElsewhere) }
        clicksElsewhere = nil
        // An opening cut short: its content doesn't fade in now that the panel goes.
        motion.move?.near = nil
        let finish = { [weak self] in
            guard let self, self.closing != nil else { return }
            self.orderOut(nil)
            self.closing = nil
            self.motion.stop()
            self.content.alphaValue = 1
            self.didClose()
        }
        guard !quick else {
            let duration = KanifUI.panelClosing
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                animator().alphaValue = 0
                content.animator().alphaValue = 0
            }
            if still {
                DispatchQueue.main.asyncAfter(deadline: .now() + duration) { MainActor.assumeIsolated { finish() } }
            } else {
                move(to: Self.seed, along: .easeIn(duration: duration), near: nil, done: finish)
            }
            return
        }
        let s = KanifUI.panelSpring
        let length = PanelMove.Curve.settleTime(duration: s.duration, bounce: s.bounce)
        let fadedIn = PanelMove.Curve.timeToReach(0.9, duration: s.duration, bounce: s.bounce)
        // The opening's fade-in, at the same moments, backwards.
        let contentOut = max(0, length - fadedIn - PageSwapTiming.fadeIn)
        move(to: Self.seed, along: .springBackwards(duration: s.duration, bounce: s.bounce, length: length), near: nil, done: finish)
        motion.move?.cues = [
            (contentOut, { [weak self] in
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = PageSwapTiming.fadeIn
                    self?.content.animator().alphaValue = 0
                }
            }),
            (max(0, length - 0.06), { [weak self] in
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.06
                    self?.animator().alphaValue = 0
                }
            }),
        ]
    }

    var isOpen: Bool { isVisible && closing == nil }

    /// On its way out, it takes no more clicks: a menu would open on a panel that goes, and outlive it.
    override func sendEvent(_ event: NSEvent) {
        if closing != nil, [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) { return }
        super.sendEvent(event)
    }

    /// Another window of Kanif, or another app, came forward.
    override func resignKey() {
        super.resignKey()
        guard !staysOpen else { return }
        if isOpen { ClicksElsewhere.log.notice("The panel closes: it has lost the keyboard") }
        dismiss()
    }

    override func cancelOperation(_ sender: Any?) { dismiss() }
}

/// The clicks that land elsewhere than on Kanif: in another app, on the desktop. The panel and the menus
/// close on them, with this one watch.
///
/// macOS hands over the clicks it sends to other apps, and is sometimes wrong: the first click after
/// another app was in front may come as one for that app although it lands on the panel, which then
/// closed under the pointer. So what counts is where the click lands.
@MainActor
enum ClicksElsewhere {
    static let log = Logger(subsystem: "com.lautobus.kanif", category: "panel")

    /// Runs `clicked` at each click, but for those on a point that `ours` covers. Stopped with
    /// NSEvent.removeMonitor.
    static func watch(but ours: @escaping (NSPoint) -> Bool, _ clicked: @escaping () -> Void) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            MainActor.assumeIsolated { take(event.screenPoint, ours, clicked) }
        }
    }

    static func take(_ point: NSPoint, _ ours: (NSPoint) -> Bool, _ clicked: () -> Void) {
        if ours(point) { log.notice("macOS took a click on Kanif for a click elsewhere: ignored") } else { clicked() }
    }
}

extension NSEvent {
    /// Where the pointer was, on the screen, whatever window the event is for.
    var screenPoint: NSPoint { window.map { $0.convertPoint(toScreen: locationInWindow) } ?? locationInWindow }
}

/// Moves a frame along one of Kanif's curves, frame by frame at the screen's pace: the panel, and the
/// menus of its values (KanifMenu). One engine, so that they all move alike.
@MainActor
final class PanelMotion: NSObject {
    /// The move under way.
    var move: PanelMove?
    private var displayLink: CADisplayLink?
    private var began: CFTimeInterval = 0

    func start(_ move: PanelMove, on screen: NSScreen?) {
        self.move = move
        began = CACurrentMediaTime()
        if displayLink == nil {
            displayLink = screen?.displayLink(target: self, selector: #selector(step(_:)))
            displayLink?.add(to: .main, forMode: .common)
        }
        // No screen to pace it: straight to the end.
        if displayLink == nil {
            self.move = nil
            move.apply(1)
            move.near?()
            move.done()
        }
    }

    func stop() { move = nil }

    /// A move cut short before its content had faded in: it shows now.
    func settle() {
        if let near = move?.near {
            move?.near = nil
            near()
        }
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let move else {
            link.invalidate()
            displayLink = nil
            return
        }
        let elapsed = CACurrentMediaTime() - began
        let (p, finished) = move.curve.progress(at: elapsed)
        move.apply(finished ? 1 : p)
        if p >= 0.9 { settle() }
        // What a move does at its own moments (the reversed opening's fades).
        while let cue = self.move?.cues.first, elapsed >= cue.time {
            self.move?.cues.removeFirst()
            cue.run()
        }
        if finished {
            self.move = nil
            link.invalidate()
            displayLink = nil
            move.done()
        }
    }
}

/// A move from where a frame is (0) to where it goes (1).
struct PanelMove {
    enum Curve {
        /// SwiftUI's `.spring(duration:bounce:)`: soft, a little past the end, then settled.
        case spring(duration: Double, bounce: Double)
        /// Slow first, then away.
        case easeIn(duration: Double)
        /// The spring played backwards over its `length`: the opening, reversed.
        case springBackwards(duration: Double, bounce: Double, length: Double)

        /// How far along, 0 to 1 (a little past 1 for a moment on a spring), and whether it is over.
        func progress(at t: Double) -> (Double, Bool) {
            switch self {
            case .spring(let duration, let bounce):
                let value = Self.spring(t, duration: duration, bounce: bounce)
                let settled = t > duration && abs(1 - value) < 0.002
                return (settled ? 1 : value, settled)
            case .easeIn(let duration):
                let x = min(max(t / duration, 0), 1)
                return (x * x * x, t >= duration)
            case .springBackwards(let duration, let bounce, let length):
                guard t < length else { return (1, true) }
                return (1 - Self.spring(length - t, duration: duration, bounce: bounce), false)
            }
        }

        /// SwiftUI's spring, from 0 at t = 0 toward 1.
        static func spring(_ t: Double, duration: Double, bounce: Double) -> Double {
            let omega = 2 * Double.pi / duration
            let zeta = 1 - bounce
            let damped = omega * (1 - zeta * zeta).squareRoot()
            return 1 - exp(-zeta * omega * t) * (cos(damped * t) + zeta * omega / damped * sin(damped * t))
        }

        /// When the spring has settled, as `progress` says it.
        static func settleTime(duration: Double, bounce: Double) -> Double {
            var t = duration
            while t < 4 * duration, abs(1 - spring(t, duration: duration, bounce: bounce)) >= 0.002 { t += 1.0 / 240 }
            return t
        }

        /// When the spring first covers `fraction` of the way.
        static func timeToReach(_ fraction: Double, duration: Double, bounce: Double) -> Double {
            var t = 0.0
            while t < duration, spring(t, duration: duration, bounce: bounce) < fraction { t += 1.0 / 240 }
            return t
        }
    }

    let curve: Curve
    /// The frame at this point of the way; 1 exactly at the end.
    let apply: (CGFloat) -> Void
    /// Once, when the move has covered 90 % of the way: the content fades in.
    var near: (() -> Void)?
    let done: () -> Void
    /// At their time from the start, once each, in order.
    var cues: [(time: Double, run: () -> Void)] = []
}

extension MenuPanel {
    /// For the tests: the spring's progress at a time.
    static func springProgress(at t: Double) -> (Double, Bool) {
        let s = KanifUI.panelSpring
        return PanelMove.Curve.spring(duration: s.duration, bounce: s.bounce).progress(at: t)
    }
}

/// The panel's background: one shape, the rounded body and the arrow on top, Kanif's background
/// colour and a hairline around it.
final class MenuPanelFrame: NSView {
    var arrowX: CGFloat = KanifUI.Width.panel / 2 { didSet { if arrowX != oldValue { needsDisplay = true } } }
    var arrowHeight = MenuPanel.arrowHeight { didSet { if arrowHeight != oldValue { needsDisplay = true } } }

    override var isFlipped: Bool { false }

    /// Kanif's theme changed while the panel shows: its colours again.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    /// The shape filled with Kanif's background, and nothing else: macOS's shadow draws its edge.
    override func draw(_ dirtyRect: NSRect) {
        KanifUI.body.setFill()
        Self.shape(in: bounds, arrowX: arrowX, arrowHeight: arrowHeight).fill()
    }

    static func shape(in bounds: NSRect, arrowX: CGFloat, arrowHeight ah: CGFloat) -> NSBezierPath {
        let r = MenuPanel.radius, aw = MenuPanel.arrowWidth
        let body = NSRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height - ah)
        let path = NSBezierPath()
        let top = body.maxY
        path.move(to: NSPoint(x: body.minX + r, y: body.minY))
        path.line(to: NSPoint(x: body.maxX - r, y: body.minY))
        path.curve(to: NSPoint(x: body.maxX, y: body.minY + r), controlPoint1: NSPoint(x: body.maxX - r * 0.45, y: body.minY),
                   controlPoint2: NSPoint(x: body.maxX, y: body.minY + r * 0.45))
        path.line(to: NSPoint(x: body.maxX, y: top - r))
        path.curve(to: NSPoint(x: body.maxX - r, y: top), controlPoint1: NSPoint(x: body.maxX, y: top - r * 0.45),
                   controlPoint2: NSPoint(x: body.maxX - r * 0.45, y: top))
        // The arrow, its tip rounded rather than sharp.
        path.line(to: NSPoint(x: arrowX + aw / 2, y: top))
        path.curve(to: NSPoint(x: arrowX, y: top + ah), controlPoint1: NSPoint(x: arrowX + aw * 0.24, y: top),
                   controlPoint2: NSPoint(x: arrowX + aw * 0.17, y: top + ah))
        path.curve(to: NSPoint(x: arrowX - aw / 2, y: top), controlPoint1: NSPoint(x: arrowX - aw * 0.17, y: top + ah),
                   controlPoint2: NSPoint(x: arrowX - aw * 0.24, y: top))
        path.line(to: NSPoint(x: body.minX + r, y: top))
        path.curve(to: NSPoint(x: body.minX, y: top - r), controlPoint1: NSPoint(x: body.minX + r * 0.45, y: top),
                   controlPoint2: NSPoint(x: body.minX, y: top - r * 0.45))
        path.line(to: NSPoint(x: body.minX, y: body.minY + r))
        path.curve(to: NSPoint(x: body.minX + r, y: body.minY), controlPoint1: NSPoint(x: body.minX, y: body.minY + r * 0.45),
                   controlPoint2: NSPoint(x: body.minX + r * 0.45, y: body.minY))
        path.close()
        return path
    }
}
