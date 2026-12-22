import AppKit
import Testing
@testable import Kanif

/// Kanif's color (macOS's old QuickDraw has an RGBColor too).
private typealias RGB = Kanif.RGBColor

/// Colors…: Pick and the Studio's Pick, their gestures on the screen and the plate at the
/// bottom. Off screen only: no screen capture, no loupe on the user's screen, no sound.
@MainActor struct PickColorTests {
    private func rgb(_ hex: String) -> RGB { RGB(parsing: hex)! }
    private func ns(_ hex: String) -> NSColor { rgb(hex).nsColor }

    /// A color shown on a Display P3 screen from its sRGB code (as a browser shows a palette) comes
    /// back with that code, give or take the screen's own rounding: the loupe used to read the
    /// screen's bytes as Generic RGB, and every color came back lighter (#646D6B gave #79807E).
    @Test func pickedPixelKeepsItsCode() {
        let screen = CGColorSpace(name: CGColorSpace.displayP3)!, srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        for code in ["#F5F8F9", "#888E8C", "#646D6B", "#91B76A", "#4F8948", "#AA4465"] {
            let c = rgb(code)
            let shown = CGColor(colorSpace: srgb, components: [c.r, c.g, c.b, 1])!.converted(to: screen, intent: .defaultIntent, options: nil)!
            let bytes = shown.components!.prefix(3).map { UInt8((min(max($0, 0), 1) * 255).rounded()) }
            // The frozen screen's layout: BGRX, little-endian, the screen's profile attached.
            let pixel = CGImage(width: 1, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4, space: screen,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                provider: CGDataProvider(data: Data([bytes[2], bytes[1], bytes[0], 255]) as CFData)!,
                                decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
            let back = RGB(SelectionOverlay.sRGB(of: pixel)!)
            let gap = zip(back.bytes, c.bytes).map { abs(Int($0) - Int($1)) }.max()!
            #expect(gap <= 1, "\(code) came back as \(back.hex)")
        }
    }

    /// Its row: « Colors… », Pick or Studio, nothing in between.
    @Test func rowOffersPickAndStudio() {
        let m = ToolboxModel()
        let tool = ToolCatalog.all.first { $0.id == "color-picker" }!
        #expect(tool.name == "Colors…")
        #expect(tool.shortName == "Colors")
        #expect(tool.value!.lines(m, tool).map(\.title) == ["Pick", "Studio"])
    }

    /// Pick copies the color and that's all: kept in the history, nothing opens, the palette untouched.
    @Test func pickOnlyCopies() {
        let m = ColorWindow(live: false)
        m.doc = ColorDocument(palette: [Swatch(rgb("#111111"))])
        m.picked(rgb("#AA4465"))
        #expect(m.lastCopiedText == "#AA4465")
        #expect(m.history.first == rgb("#AA4465"))
        #expect(m.palette.map(\.color) == [rgb("#111111")])
        #expect(m.window == nil)
    }

    /// The Studio's Pick, palette full: refused before the loupe opens.
    @Test func fullPaletteRefusesBeforeTheLoupe() async {
        let m = ColorWindow(live: false)
        m.doc = ColorDocument(palette: (0..<8).map { Swatch(rgb(String(format: "#%02X0000", $0 * 30))) })
        await m.pickForPalette()
        #expect(m.message == "Palette full · 8 colors")
        #expect(m.palette.count == 8)
    }

    /// Each click takes a color, ⌫ drops the last.
    @Test func gatheringOnTheScreen() {
        let selector = ZoneSelector()
        selector.prepareSnapshot(mode: .pick, action: .capture, pointer: .zero, gathering: .palette(room: 3))
        selector.picked(ns("#162D53"))
        selector.picked(ns("#EE593F"))
        #expect(selector.gathered.map { RGB($0) } == [rgb("#162D53"), rgb("#EE593F")])
        selector.dropLast()
        #expect(selector.gathered.map { RGB($0) } == [rgb("#162D53")])
    }

    /// The plate's width follows the colors taken.
    @Test func plateSize() {
        let two = PickPlate.size(count: 2).width
        #expect(PickPlate.size(count: 3).width - two == 96)
        #expect(PickPlate.size(count: 8).width < 1000) // fits a laptop's screen
    }

    /// Real clicks on the plate, in a window far from every screen: Add to Palette adds once there
    /// is a color, and does nothing before; the cross cancels.
    @Test(arguments: [(2, true), (0, false)])
    func plateAddClicked(_ count: Int, _ adds: Bool) throws {
        _ = NSApplication.shared
        var added = 0, cancelled = 0
        let colors = Array([ns("#162D53"), ns("#EE593F")].prefix(count))
        let plate = PickPlate(colors: colors, hex: { RGB($0).hex },
                              add: { added += 1 }, cancel: { cancelled += 1 })
        let size = PickPlate.size(count: count)
        let host = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: size.width + 40, height: size.height + 40),
                            styleMask: .borderless, backing: .buffered, defer: false)
        let bar = BarHost(plate, size: size)
        bar.setFrameOrigin(NSPoint(x: 20, y: 20))
        host.contentView = NSView(frame: NSRect(origin: .zero, size: host.frame.size))
        host.contentView!.addSubview(bar)
        host.orderFrontRegardless() // far from every screen: nothing shows
        host.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        func click(_ x: CGFloat) {
            let local = NSPoint(x: bar.frame.minX + x, y: bar.frame.midY)
            func event(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: local, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            host.sendEvent(event(.leftMouseDown))
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            host.sendEvent(event(.leftMouseUp))
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        }
        // Add to Palette: after the 2-point edge and the colors (or the empty line), its middle.
        let before: CGFloat = count == 0 ? 196 : CGFloat(count) * 96
        click(2 + before + 85)
        #expect(added == (adds ? 1 : 0))
        // The cross, at the far end.
        click(size.width - 2 - 20)
        #expect(cancelled == 1)
        host.orderOut(nil)
        host.contentView = nil
    }
}
