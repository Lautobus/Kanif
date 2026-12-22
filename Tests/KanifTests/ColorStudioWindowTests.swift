import AppKit
import SwiftUI
import Testing
@testable import Kanif

/// Kanif's color (macOS's old QuickDraw has an RGBColor too).
private typealias RGB = Kanif.RGBColor

/// The Studio's window, far from every screen and see-through: real clicks and drags sent to it,
/// and a picture of each state (in the test's own folder, kept when `KANIF_PICTURES` names one).
/// Never the clipboard, a file chooser, the loupe or the user's screen.
@MainActor @Suite(.serialized) struct ColorStudioWindowTests {
    private typealias L = StudioLayout

    private func model(_ codes: [String], chosen: Int? = nil, page: ColorWindow.Page = .palette) -> ColorWindow {
        let m = ColorWindow(live: false)
        var doc = ColorDocument(palette: codes.map { Swatch(RGB(parsing: $0)!) })
        if let chosen { doc.select(doc.palette[chosen].id) }
        m.doc = doc
        m.page = page
        return m
    }

    private func window(_ m: ColorWindow) -> NSWindow {
        _ = NSApplication.shared
        let w = m.prepareWindow()
        w.alphaValue = 0
        w.orderFrontRegardless()
        w.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        settle()
        return w
    }

    private func settle(_ seconds: Double = 0.35) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// A point of the window's content, counted from its top left (the layout's own measures).
    private func point(_ x: CGFloat, _ y: CGFloat, _ w: NSWindow) -> NSPoint {
        NSPoint(x: x, y: w.contentLayoutRect.maxY - y)
    }

    private func event(_ type: NSEvent.EventType, _ p: NSPoint, _ w: NSWindow, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: p, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func click(_ p: NSPoint, _ w: NSWindow, _ flags: NSEvent.ModifierFlags = []) {
        w.sendEvent(event(.leftMouseDown, p, w, flags))
        settle(0.05)
        w.sendEvent(event(.leftMouseUp, p, w, flags))
        settle(0.25)
    }

    private func drag(_ from: NSPoint, by dx: CGFloat, _ w: NSWindow) {
        w.sendEvent(event(.leftMouseDown, from, w))
        settle(0.05)
        for i in 1...10 {
            w.sendEvent(event(.leftMouseDragged, NSPoint(x: from.x + dx * CGFloat(i) / 10, y: from.y), w))
            settle(0.03)
        }
        w.sendEvent(event(.leftMouseUp, NSPoint(x: from.x + dx, y: from.y), w))
        settle(0.5)
    }

    /// The middle of block `i` of `count`, across.
    private func blockX(_ i: Int, of count: Int) -> CGFloat {
        L.margin + (CGFloat(i) + 0.5) * L.stripWidth / CGFloat(count)
    }

    /// Pictures only when a folder is named (`KANIF_PICTURES`): a test leaves nothing behind.
    private static let pictures = ProcessInfo.processInfo.environment["KANIF_PICTURES"].map { URL(fileURLWithPath: $0) }

    private func picture(_ w: NSWindow, _ name: String) {
        guard let folder = Self.pictures, let frame = w.contentView?.superview,
              let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return }
        frame.cacheDisplay(in: frame.bounds, to: rep)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appending(path: name + ".png"))
    }

    /// The color of the window at a point of its content (from its top left).
    private func color(_ w: NSWindow, _ x: CGFloat, _ y: CGFloat) -> NSColor {
        let frame = w.contentView!.superview!
        let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)!
        frame.cacheDisplay(in: frame.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / frame.bounds.height
        let p = point(x, y, w)
        return rep.colorAt(x: Int(p.x * scale), y: Int((frame.bounds.height - p.y) * scale))!.usingColorSpace(.sRGB)!
    }

    private func isWindowBackground(_ c: NSColor) -> Bool { c.redComponent > 0.97 && c.greenComponent > 0.97 && c.blueComponent > 0.97 }

    private func key(_ characters: String, _ code: UInt16, _ w: NSWindow) {
        w.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                                     context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
                                     keyCode: code)!)
        settle(0.2)
    }

    /// The pixels of a region of the window, to compare two states.
    private func pixels(_ w: NSWindow, _ rect: NSRect) -> Data? {
        guard let view = w.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        view.cacheDisplay(in: rect, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: Clicks and drags

    /// Empty, Generate clicked: five colors.
    @Test func emptyGenerateClick() {
        let m = model([])
        let w = window(m)
        picture(w, "01-empty")
        click(point(L.margin + 24, L.headerTop + L.header / 2, w), w)
        #expect(m.palette.count == 5)
        w.orderOut(nil)
    }

    /// A click on a block chooses it, alone; ⌘ adds nothing.
    @Test func clickChoosesOne() {
        let m = model(["#19324B", "#227D80", "#EF7057"], chosen: 0)
        let w = window(m)
        let y = L.stripTop + L.stripLarge * 0.75
        click(point(blockX(1, of: 3), y, w), w)
        #expect(m.doc.selected == m.palette[1].id)
        click(point(blockX(2, of: 3), y, w), w, .command)
        #expect(m.doc.selected == m.palette[2].id)
        picture(w, "02-three-chosen")
        w.orderOut(nil)
    }

    /// Two blocks: dragged by its body, a block stays; by its grip, 40 pt is enough to swap them.
    @Test func gripMovesBodyDoesNot() {
        let m = model(["#4F8948", "#AA4465"], chosen: 0)
        let w = window(m)
        drag(point(blockX(0, of: 2), L.stripTop + L.stripLarge * 0.75, w), by: 60, w)
        #expect(m.palette.map(\.color.hex) == ["#4F8948", "#AA4465"])
        drag(point(blockX(0, of: 2), L.stripTop + L.gripZone / 2, w), by: 40, w)
        #expect(m.palette.map(\.color.hex) == ["#AA4465", "#4F8948"])
        w.orderOut(nil)
    }

    /// Color, Adjust and Contrast: the strip is 100 pt high on all three and the tool row never
    /// moves; each button, clicked where it is on another page, opens its own.
    @Test func toolRowStill() {
        let m = model(["#19324B", "#227D80", "#EF7057", "#FFB879", "#FFEDCC"], chosen: 2, page: .color)
        let w = window(m)
        let y = L.toolRowTop(large: false) + L.toolRow / 2
        let contrast = L.contentWidth - L.margin - L.modeButton / 2
        let adjust = contrast - L.modeButton - L.modeGap
        let color = adjust - L.modeButton - L.modeGap
        picture(w, "03-color")
        // The strip ends at 100 pt: its color just above, the window's white just under.
        func stripIs100() -> Bool {
            !isWindowBackground(self.color(w, blockX(1, of: 5), L.stripTop + L.stripSmall - 4))
                && isWindowBackground(self.color(w, blockX(1, of: 5), L.stripTop + L.stripSmall + 4))
        }
        #expect(stripIs100())
        click(point(adjust, y, w), w)
        #expect(m.page == .adjust)
        #expect(stripIs100())
        picture(w, "04-adjust")
        click(point(contrast, y, w), w)
        #expect(m.page == .contrast)
        #expect(stripIs100())
        picture(w, "05-contrast")
        click(point(color, y, w), w)
        #expect(m.page == .color)
        w.orderOut(nil)
    }

    /// In the 100 pt strip, a block under the pointer shows nothing more (B's minimum).
    @Test func smallStripHasNoTools() {
        let m = model(["#19324B", "#227D80", "#EF7057"], chosen: 0, page: .color)
        let w = window(m)
        let inner = point(blockX(1, of: 3) - 30, L.stripTop + 30, w)
        let region = NSRect(x: inner.x, y: inner.y - 40, width: 60, height: 40)
        let still = pixels(w, region)
        PaletteBlock.testHover = m.palette[1].id
        m.objectWillChange.send()
        settle()
        #expect(pixels(w, region) == still)
        PaletteBlock.testHover = nil
        w.orderOut(nil)
    }

    /// The shades stay open until a shade is clicked: it paints the block and closes them.
    @Test func shadesStayOpen() {
        let m = model(["#19324B", "#4F8948", "#EF7057"], chosen: 1)
        let w = window(m)
        let id = m.palette[1].id
        PaletteBlock.testHover = id
        m.objectWillChange.send()
        settle()
        picture(w, "06-hover")
        // The shades' icon, second of the four in the middle of the block.
        click(point(blockX(1, of: 3), L.stripTop + L.stripLarge / 2 + L.toolOffset(1), w), w)
        #expect(m.shadesOf == id)
        PaletteBlock.testHover = nil
        m.objectWillChange.send()
        settle()
        #expect(m.shadesOf == id)
        picture(w, "07-shades")
        // Step 300, the fourth of eleven.
        let step = L.stripLarge / CGFloat(ColorScale.names.count)
        click(point(blockX(1, of: 3), L.stripTop + step * 3.5, w), w)
        #expect(m.palette[1].color == ColorScale.colors(RGB(parsing: "#4F8948")!)[3])
        #expect(m.shadesOf == nil)
        w.orderOut(nil)
    }

    /// Esc closes the shades, then goes back to the palette; the space bar generates; Delete removes
    /// the chosen color. The window's own keys.
    @Test func windowKeys() {
        let m = model(["#19324B"], chosen: 0, page: .color)
        let w = window(m)
        w.makeFirstResponder(nil)
        m.shadesOf = m.palette[0].id
        key("\u{1B}", 53, w)
        #expect(m.shadesOf == nil)
        key("\u{1B}", 53, w)
        #expect(m.page == .palette)
        key("\u{7F}", 51, w)
        #expect(m.palette.isEmpty)
        key(" ", 49, w)
        #expect(m.palette.count == 5)
        w.orderOut(nil)
    }

    // MARK: The bands

    /// A step's label never turns into its code under the pointer: its name stays, « Copied » for a
    /// moment after a click.
    @Test func bandLabelIgnoresHover() {
        #expect(Chip.label(name: "300", copied: false) == "300")
        #expect(Chip.label(name: nil, copied: false) == nil)
        #expect(Chip.label(name: "300", copied: true) == "Copied")
    }

    /// A click on Scale's 300 tries it on the chosen color; Restore shows.
    @Test func tryShowsCheck() {
        let m = model(["#3A7BD5"], chosen: 0, page: .color)
        let w = window(m)
        let scale = ColorScale.colors(RGB(parsing: "#3A7BD5")!)
        click(point(L.margin + 3.5 * L.stripWidth / 11, L.colorBandTop + 20, w), w)
        #expect(m.color == scale[3])
        #expect(m.isRestorable)
        w.orderOut(nil)
    }

    /// A color of History is tried as the bands' are (it set it for good, with no Restore).
    @Test func historyTriesToo() {
        let m = model(["#3A7BD5"], chosen: 0, page: .color)
        m.variants = .history
        m.remember(RGB(parsing: "#AA4465")!)
        let w = window(m)
        click(point(L.margin + 23, L.colorBandTop + 23, w), w)
        #expect(m.color == RGB(parsing: "#AA4465")!)
        #expect(m.isRestorable)
        w.orderOut(nil)
    }

    /// Large blocks: the lock is the first of the tools in their middle; the grip band stays alone.
    @Test func lockAmongTheTools() {
        let m = model(["#19324B", "#4F8948", "#EF7057"], chosen: 1)
        let w = window(m)
        PaletteBlock.testHover = m.palette[0].id
        m.objectWillChange.send()
        settle()
        click(point(blockX(0, of: 3), L.stripTop + L.stripLarge / 2 + L.toolOffset(0), w), w)
        #expect(m.palette[0].locked)
        // Duplicate, the third.
        click(point(blockX(0, of: 3), L.stripTop + L.stripLarge / 2 + L.toolOffset(2), w), w)
        #expect(m.palette.count == 4)
        #expect(m.palette[1].color == m.palette[0].color)
        PaletteBlock.testHover = nil
        w.orderOut(nil)
    }

    // MARK: Pictures

    @Test func pictures() {
        let codes = ["#F5F8F9", "#888E8C", "#646D6B", "#91B76A", "#4F8948", "#AA4465", "#3A7BD5", "#FFD129"]
        let m = model(codes, chosen: 4)
        m.doc.palette[6].locked = true
        let w = window(m)
        defer { NSApp.appearance = nil }
        picture(w, "10-eight")
        PaletteBlock.testHover = m.palette[4].id
        m.objectWillChange.send()
        settle()
        picture(w, "11-eight-hover")
        PaletteBlock.testHover = nil
        m.open(.color)
        settle()
        picture(w, "12-eight-color")
        NSApp.appearance = NSAppearance(named: .darkAqua)
        m.open(.palette)
        settle()
        picture(w, "13-eight-dark")
        m.open(.contrast)
        settle()
        picture(w, "14-contrast-dark")
        m.open(.adjust)
        settle()
        picture(w, "15-adjust-dark")
        NSApp.appearance = nil
        m.open(.palette)
        settle()
        m.shadesOf = m.palette[4].id
        Shades.testHoverStep = 3
        settle()
        picture(w, "16-shades-hover")
        Shades.testHoverStep = nil
        m.shadesOf = nil
        let photo = NSImage(size: NSSize(width: 400, height: 220), flipped: false) { r in
            for (i, code) in ["#2D4A2B", "#4F8948", "#91B76A", "#E8EFD9", "#AA4465"].enumerated() {
                RGB(parsing: code)!.nsColor.setFill()
                NSRect(x: CGFloat(i) * 80, y: 0, width: 80, height: r.height).fill()
            }
            return true
        }
        m.take(photo)
        settle()
        picture(w, "17-image")
        w.orderOut(nil)
    }
}
