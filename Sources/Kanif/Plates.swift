import AppKit
import SwiftUI

// What Kanif puts on the screen outside its windows: the capture bar, the recording capsule, the
// scrolling capture's capsule, preview and outline, the confirmations. One plate, one kind of window.

extension KanifUI {
    /// A plate on the screen (DESIGN.md: 13 pt corners).
    enum Plate {
        static let height: CGFloat = 42
        static let radius: CGFloat = 13
        /// Around it in its window, for the window's shadow.
        static let shadowRoom: CGFloat = 4
    }
}

extension View {
    /// A plate on the screen, outside any window: Kanif's background, its corners, a 0.5 pt line,
    /// Kanif's ink, in light and dark alike.
    func plate() -> some View {
        let shape = RoundedRectangle(cornerRadius: KanifUI.Plate.radius, style: .continuous)
        return background(shape.fill(KanifUI.bodyColor))
            .overlay(shape.strokeBorder(KanifUI.lineColor, lineWidth: 0.5))
            .kanifInk()
    }
}

/// The window of what Kanif puts on the screen: borderless, never taking the focus, on every Space
/// and beside a full-screen app, out of screenshots and recordings.
@MainActor
enum Floating {
    enum Kind {
        /// A word under the menu bar; clicks go through it (a confirmation).
        case notice
        /// Something to click, above everything, even what macOS lays over the screen while it
        /// records an area (its dimming is a full-screen window of `screencapture`, at the
        /// assistive-technology level minus one: read in its code, macOS 15), and dragged by its
        /// background (the recording capsule, the scrolling capture's).
        case control
        /// A line around an area; clicks and the wheel go through it (the scrolling capture's area).
        case outline
    }

    /// Its size is its content's, rounded up to whole points (macOS rounds a window's size, and
    /// half a point less would send a last word to a second line); `frame`, when it is given.
    static func window(_ content: NSView, _ kind: Kind, frame: NSRect? = nil) -> NSPanel {
        let fitting = content.fittingSize
        let rect = frame ?? NSRect(origin: .zero, size: NSSize(width: fitting.width.rounded(.up), height: fitting.height.rounded(.up)))
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = content
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.sharingType = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        switch kind {
        case .notice:
            panel.level = .statusBar
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
        case .control:
            panel.isFloatingPanel = true
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
        case .outline:
            panel.level = .statusBar
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
        }
        return panel
    }

    /// Under the menu bar, centred, on the screen under `point` (the pointer by default).
    static func underMenuBar(_ size: NSSize, near point: NSPoint = NSEvent.mouseLocation) -> NSPoint {
        let visible = screen(at: point).visibleFrame
        return NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 10)
    }

    /// The screen a point is on, else the main one.
    static func screen(at point: NSPoint) -> NSScreen {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}
