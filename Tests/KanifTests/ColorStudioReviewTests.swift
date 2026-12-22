import AppKit
import SwiftUI
import Testing
@testable import Kanif

/// Kanif's color (macOS's old QuickDraw has an RGBColor too).
private typealias RGB = Kanif.RGBColor

/// What the independent review of the Studio found, each one reproduced: a digit on an empty
/// palette, Pick hiding an open Studio, the Studio's eyedroppers without the permission, the
/// unavailable Adjust button, ⌘Z back to a saved palette that is gone, a long list saved short.
@MainActor @Suite(.serialized) struct ColorStudioReviewTests {
    private func rgb(_ hex: String) -> RGB { RGB(parsing: hex)! }

    private func key(_ characters: String, _ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    private func offScreen(_ m: ColorWindow) -> NSWindow {
        _ = NSApplication.shared
        let w = m.prepareWindow()
        w.alphaValue = 0
        w.orderFrontRegardless()
        w.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        return w
    }

    /// A digit locks or unlocks that color; with no color at all, it does nothing (it crashed).
    @Test func digitOnEmptyPalette() {
        let m = ColorWindow(live: false)
        m.doc = ColorDocument()
        #expect(m.handle(key("1", 18)) == false)
        m.doc = ColorDocument(palette: [Swatch(rgb("#111111"))])
        #expect(m.handle(key("1", 18)))
        #expect(m.palette[0].locked)
        #expect(m.handle(key("2", 19)) == false)
    }

    /// Pick from the panel, the Studio open: once the color is taken, the Studio is back.
    @Test func pickBringsBackTheStudio() async {
        let saved = ColorWindow.row.current
        defer { ColorWindow.row.current = saved }
        ColorWindow.row.current = .pick
        let m = ColorWindow(live: false)
        let w = offScreen(m)
        m.testPicker = { [rgb("#AA4465")] }
        await m.pickFromPanel(returningTo: nil)
        #expect(m.lastCopiedText == "#AA4465")
        #expect(w.isVisible)
        w.orderOut(nil)
    }

    /// While picking, the Studio stays on the screen (frozen with it): its palette can be picked too.
    @Test func studioStaysWhilePicking() async {
        let m = ColorWindow(live: false)
        m.doc = ColorDocument(palette: [Swatch(rgb("#111111"))])
        m.doc.select(m.palette[0].id)
        let w = offScreen(m)
        var shownWhilePicking: Bool?
        m.testPicker = {
            shownWhilePicking = w.isVisible
            return [self.rgb("#AA4465")]
        }
        await m.pickInto(.chosen)
        #expect(shownWhilePicking == true)
        #expect(m.palette[0].color == rgb("#AA4465"))
        w.orderOut(nil)
    }

    /// The lock keys follow the key's place, as on a keyboard where 1 needs ⇧ (AZERTY: « & »).
    @Test func lockKeysByPlace() {
        let m = ColorWindow(live: false)
        m.doc = ColorDocument(palette: [Swatch(rgb("#111111")), Swatch(rgb("#222222"))])
        #expect(m.handle(key("&", 18)))
        #expect(m.palette[0].locked)
        #expect(m.handle(key("é", 19)))
        #expect(m.palette[1].locked)
    }

    /// The Studio's eyedroppers ask for the Screen Recording permission, as Pick does; refused,
    /// nothing is taken.
    @Test func eyedropperAsksThePermission() async {
        let m = ColorWindow(live: false)
        m.doc = ColorDocument(palette: [Swatch(rgb("#111111"))])
        m.doc.select(m.palette[0].id)
        var asked = 0
        m.hasPermission = {
            asked += 1
            return false
        }
        m.testPicker = { [self.rgb("#AA4465")] }
        await m.pickInto(.chosen)
        await m.pickForPalette()
        #expect(asked == 2)
        #expect(m.palette.map(\.color.hex) == ["#111111"])
    }

    /// Adjust unavailable (no color): no fill, a line around a gray name, as every unavailable
    /// button of Kanif (DESIGN.md); it was dimmed on its gray tile.
    @Test func unavailableAdjustHasNoFill() {
        let m = ColorWindow(live: false)
        m.doc = ColorDocument()
        let w = offScreen(m)
        typealias L = StudioLayout
        let adjustCenter = L.contentWidth - L.margin - L.modeButton / 2 - L.modeButton - L.modeGap
        let inside = NSPoint(x: adjustCenter - L.modeButton / 2 + 5, y: w.contentLayoutRect.maxY - (L.toolRowTop(large: true) + L.toolRow / 2))
        let frame = w.contentView!.superview!
        let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)!
        frame.cacheDisplay(in: frame.bounds, to: rep)
        let scale = CGFloat(rep.pixelsHigh) / frame.bounds.height
        let pixel = rep.colorAt(x: Int(inside.x * scale), y: Int((frame.bounds.height - inside.y) * scale))!.usingColorSpace(.sRGB)!
        #expect(pixel.redComponent > 0.985 && pixel.greenComponent > 0.985 && pixel.blueComponent > 0.985, "\(pixel)")
        w.orderOut(nil)
    }

    /// ⌘Z after the saved palette's file went (Delete…, Rename…, the Finder): the palette comes back
    /// unsaved, never as a saved palette that isn't there.
    @Test func undoToAMissingSavedPalette() throws {
        let scratch = try Scratch()
        let lists = ColorWindow.colorLists
        ColorWindow.colorLists = scratch.folder
        defer { ColorWindow.colorLists = lists }
        let m = ColorWindow(live: false)
        m.doc = ColorDocument(palette: [Swatch(rgb("#111111")), Swatch(rgb("#222222"))])
        try m.savePalette(named: "A")
        m.generate()
        try FileManager.default.removeItem(at: scratch.folder.appending(path: "A.clr"))
        let tick = Timer.scheduledTimer(withTimeInterval: 0.005, repeats: false) { _ in }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        tick.invalidate()
        m.undo.undo()
        #expect(m.palette.map(\.color.hex) == ["#111111", "#222222"])
        #expect(m.doc.savedName == nil)
        #expect(m.isUnsaved)
    }

    /// A saved list of more than eight colors opens as an unsaved copy: Save asks a name instead
    /// of writing its first eight over it.
    @Test func longListOpensUnsaved() throws {
        let scratch = try Scratch()
        let lists = ColorWindow.colorLists
        ColorWindow.colorLists = scratch.folder
        defer { ColorWindow.colorLists = lists }
        let list = NSColorList(name: "Nine")
        for i in 0..<9 { list.setColor(rgb(String(format: "#%02X2020", i * 25)).nsColor, forKey: "\(i)") }
        try list.write(to: scratch.folder.appending(path: "Nine.clr"))
        let m = ColorWindow(live: false)
        m.refreshSavedPalettes()
        m.loadPalette(named: "Nine")
        #expect(m.palette.count == 8)
        #expect(m.doc.savedName == nil)
        #expect(m.isUnsaved)
    }
}
