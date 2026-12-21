import AppKit
import CoreGraphics
import CoreVideo
import Foundation
import Testing

@testable import Kanif

/// Scrolling Capture's engine (Ruban 0.6.1, in Sources/Kanif/Ruban): Ruban's own checks, on its test pages,
/// compared byte for byte, as Ruban runs them (`precondition` became `#expect`, the printing went); then
/// Kanif's two changes around it: the size limit and the way back.
struct ScrollCaptureTests {
    /// The document scrolled along `path` in a window `h` tall, with fixed bars at the top and bottom if
    /// asked: the tall picture is the document itself.
    private func run(_ title: String, _ path: [Int], _ h: Int = 620, bars: Bool = false) {
        let r = Ribbon()
        var high = 0
        for y in path {
            var f = RubanSpecimen.viewport(y, h)
            let n = 4 * f.w
            if bars {
                f.data.replaceSubrange(0..<56 * n, with: RubanSpecimen.doc.slice(0, 56))
                f.data.replaceSubrange((h - 39) * n..<h * n, with: RubanSpecimen.doc.slice(3061, 3100))
            }
            r.take(f)
            high = max(high, y)
            #expect(high == r.maximum, "\(title) / \(y) / \(r.maximum)")
        }
        var expected = RubanSpecimen.doc.slice(0, high + h)
        if bars { expected.replaceSubrange((high + h - 39) * 3040..<(high + h) * 3040, with: RubanSpecimen.doc.slice(3061, 3100)) }
        #expect(r.composed()?.data == expected)
    }

    @Test func continuousScroll() { run("Défilement continu", (0...300).map { $0 * 2480 / 300 }) }
    @Test func slowGesture() { run("Geste lent", Array(0...40)) }
    @Test func fixedHeaderAndFooter() { run("En-tête et pied fixes", Array(stride(from: 0, through: 2480, by: 31)), bars: true) }
    @Test func stopAndBack() { run("Arrêt et retour arrière", [0, 10, 50, 50, 130, 80, 40, 90, 120, 130, 142, 145, 145]) }
    @Test func skippedPictures() { run("Images sautées", [0, 7, 130, 285, 315, 500, 700, 888, 1060]) }
    @Test func lowArea() { run("Zone basse", [0, 13, 22, 44, 55, 61, 97, 128, 139], 240) }

    /// A picture that doesn't follow is refused, the next that does is joined, a change of size is noticed.
    @Test func breakRefusedThenResumed() {
        let r = Ribbon()
        r.take(RubanSpecimen.viewport(0))
        #expect(r.take(RubanSpecimen.viewport(1640)) == .uncertain && r.maximum == 0)
        #expect(r.take(RubanSpecimen.viewport(22)) == .advance && r.maximum == 22)
        #expect(r.take(RubanSpecimen.viewport(22, 400)) == .resized)
    }

    /// A plain area: nothing added.
    @Test func plainAreaAddsNothing() {
        let uniform = Raster(w: 160, h: 240, data: Data(repeating: 255, count: 160 * 240 * 4))
        let blank = Ribbon()
        blank.take(uniform)
        #expect(blank.take(uniform) == .steady && blank.height == 240)
    }

    /// Pictures as ScreenCaptureKit hands them (an offset origin, rows longer than the picture), cut by the
    /// camera, then joined.
    @Test func streamBuffersCutThenJoined() {
        var optional: CVPixelBuffer?
        #expect(CVPixelBufferCreate(nil, 803, 700, kCVPixelFormatType_32BGRA, nil, &optional) == kCVReturnSuccess)
        let buffer = optional!
        let viaCamera = Ribbon()
        for y in stride(from: 0, through: 2480, by: 62) {
            let frame = RubanSpecimen.viewport(y)
            CVPixelBufferLockBaseAddress(buffer, [])
            let base = CVPixelBufferGetBaseAddress(buffer)!
            let pitch = CVPixelBufferGetBytesPerRow(buffer)
            frame.data.withUnsafeBytes { src in
                for j in 0..<620 { memcpy(base + (j + 31) * pitch + 17 * 4, src.baseAddress! + j * 3040, 3040) }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            let crop = CGRect(x: 17, y: 31, width: 760, height: 620)
            viaCamera.take(Camera.copy(buffer, crop: crop)!)
        }
        #expect(viaCamera.composed()?.data == RubanSpecimen.doc.data)
    }

    /// An editor (dark, line numbers) and a list (light, rows alike).
    @Test(arguments: [true, false]) func textPages(dark: Bool) {
        let p = Paper(920, 2400, dark ? 0x142031 : 0xFFFFFF)
        for i in 0..<74 {
            let text = dark ? "    let offset_\(i) = reader.next(index: \(i*137))" : "Document \(i+1)     •     Rapport du projet \(i*41+8)"
            p.label(String(format: "%03d", i + 1), 22, CGFloat(i * 32 + 24), 16, 0x759584, "Menlo")
            p.label(text, 95, CGFloat(i * 32 + 24), 18, dark ? 0xBFE1FB : 0x212B37, dark ? "Menlo" : "HelveticaNeue")
        }
        let doc = p.raster
        let m = Ribbon()
        for offset in stride(from: 0, through: 1800, by: 12) {
            m.take(Raster(w: doc.w, h: 600, data: doc.slice(offset, offset + 600)))
        }
        #expect(m.composed()?.data == doc.data, "Échec du texte \(dark) à \(m.maximum)")
    }

    /// Three panels scrolled one after the other, a fixed box, the shorter panels continued pixel by pixel,
    /// one footer.
    @Test func threePanels() {
        let w = 980
        let h = 720
        let head = 144
        let foot = 654
        let cuts = [0, 270, 678, w]
        let amounts = [451, 1297, 803]
        let panels = amounts.enumerated().map { index, amount -> Raster in
            let width = cuts[index + 1] - cuts[index]
            let height = amount + foot - head
            let p = Paper(width, height, 0xFDF8E0)
            for i in 0...height / 50 {
                p.rect(0, CGFloat(i * 50), CGFloat(width), 50, i % 2 == 0 ? 0xD4EEEA : 0xFBF6DB)
                p.label(String(format: "Article %03d · %d", i + 1, 6659 * i % 1853), 14, CGFloat(i * 50 + 31), 16, 0x184044, "Menlo")
                p.rect(CGFloat(width - 52), CGFloat(i * 50 + 15), CGFloat(9 + (i * 19) % 31), 20, 0x78572A)
            }
            p.rect(0, CGFloat(height - 65), CGFloat(width), 65, 0x336677)
            p.rect(0, CGFloat(height - 1), CGFloat(width), 1, 0xA72A33)
            p.rect(0, CGFloat(height - 1), CGFloat(width / 2), 1, 0x482352)
            return p.raster
        }
        func shot(_ offsets: [Int], final: Bool = false) -> Raster {
            let extra = final ? amounts.max()! : 0
            let p = Paper(w, h + extra, 0x133436)
            p.label("En-tête fixe", 20, 64, 22, 0xFFFFFF)
            p.label("Pied de page", 18, CGFloat(foot + extra + 41), 18, 0xFFFFFF)
            for i in 0..<3 {
                let x = cuts[i]
                let doc = panels[i]
                let first = final ? 0 : offsets[i]
                let count = final ? doc.h : foot - head
                let strip = Raster(w: doc.w, h: count, data: doc.slice(first, first + count))
                p.draw(strip.image, CGFloat(x), CGFloat(head), CGFloat(doc.w), CGFloat(count))
                if final && amountLeft(i) > 0 {
                    let row = Raster(w: doc.w, h: 1, data: doc.slice(doc.h - 1, doc.h))
                    for y in (head + doc.h)..<(foot + extra) {
                        p.draw(row.image, CGFloat(x), CGFloat(y), CGFloat(doc.w), 1)
                    }
                }
                if i > 0 { p.rect(CGFloat(x - 1), 78, 2, CGFloat(foot + extra - 78), 0x384442) }
            }
            p.rect(432, CGFloat(foot + extra - 46), 186, 35, 0x832467)
            return p.raster
        }
        func amountLeft(_ i: Int) -> Int { amounts.max()! - amounts[i] }
        let win = WindowRibbon()
        var y = [0, 0, 0]
        win.take(shot(y))
        for i in [1, 0, 2] {
            win.focus = Double(cuts[i] + cuts[i + 1]) / Double(2 * w)
            while y[i] < amounts[i] {
                y[i] = min(amounts[i], y[i] + 43)
                let step = win.take(shot(y))
                if step != .advance { print("raccord", step, y, win.slices, win.offsets) }
            }
        }
        let actual = win.composed()!
        let ref = shot(y, final: true)
        if actual.data != ref.data {
            for y in 0..<min(actual.h, ref.h) where actual.slice(y, y + 1) != ref.slice(y, y + 1) {
                print("Premier écart à la ligne", y)
                break
            }
        }
        #expect(win.offsets == amounts && actual.data == ref.data)
    }

    /// A narrow tree and a list scrolled together, the side ending complete, the footer on the right only.
    @Test func narrowTreeAndList() {
        let w = 1320
        let h = 620
        let left = 148
        let end = 556
        let top = 72
        let a = 109
        let b = 1279
        let sidebar = Paper(left, h - top + a, 0xDEDEDE)
        let main = Paper(w - left, end - top + b, 0xFFFFFF)
        for i in 0..<18 {
            sidebar.label("Tag \(i*641%991)", 11, CGFloat(i * 35 + 28), 14, 0x262626, "Menlo")
        }
        for i in 0..<55 {
            main.label("Fichier \(i)  ·  \(i*9881%3211)", 12, CGFloat(i * 32 + 22), 15, 0x131313, "Menlo")
            main.rect(CGFloat(w - left - 90), CGFloat(i * 32), CGFloat(18 + i * 71 % 68), 17, 0x654730)
        }
        let length = h - top + a
        sidebar.rect(8, CGFloat(length - 20), 116, 13, 0x3513D1)
        sidebar.rect(0, CGFloat(length - 1), 81, 1, 0xCCCCCE)
        let side = sidebar.raster
        let list = main.raster
        func render(_ x: Int, _ y: Int, _ final: Bool = false) -> Raster {
            let extra = final ? b : 0
            let p = Paper(w, h + extra, 0x154035)
            let rows = final ? side.h : h - top
            let files = final ? list.h : end - top
            p.draw(Raster(w: left, h: rows, data: side.slice(x, x + rows)).image, 0, CGFloat(top), CGFloat(left), CGFloat(rows))
            p.draw(
                Raster(w: w - left, h: files, data: list.slice(y, y + files)).image, CGFloat(left), CGFloat(top), CGFloat(w - left),
                CGFloat(files))
            if final {
                p.rect(0, CGFloat(top + rows), CGFloat(left), CGFloat(b - a), 0xDEDEDE)
                p.rect(0, CGFloat(top + rows), 81, CGFloat(b - a), 0xCCCCCE)
            }
            p.rect(CGFloat(left - 1), 0, 1, CGFloat(h + extra), 0x7B7B7B)
            p.label("Pied de la liste de fichiers", 240, CGFloat(end + extra + 30), 16, 0xFFFFFF)
            return p.raster
        }
        let r = WindowRibbon()
        let plain = WindowRibbon()
        let split = CGFloat(left) / CGFloat(w)
        r.nativeAreas = [
            CGRect(x: 0, y: 0, width: split, height: 1), CGRect(x: split, y: 0, width: 1 - split, height: CGFloat(end) / CGFloat(h)),
        ]
        for i in 0...40 {
            let f = render(min(a, i * 9), min(b, i * 34))
            r.take(f)
            plain.take(f)
        }
        let expected = render(0, 0, true)
        for run in [r, plain] {
            let image = run.composed()!
            // Le filet de séparation de 1 px peut être rattaché à l'une ou l'autre vue.
            #expect(
                run.slices.count == 2 && (left - 1...left).contains(run.slices[1].lowerBound) && run.offsets == [a, b],
                "Découpage ou déplacement incorrect")
            if image.data != expected.data {
                let first = image.data.indices.first(where: { image.data[$0] != expected.data[$0] })!
                print("Écart x", first / 4 % w, "y", first / 4 / w, run.footers, run.bounds)
            }
            #expect(image.data == expected.data)
        }
    }

    /// One scroll indicator left in the picture: put back as in the last picture, its neighbours untouched.
    @Test func oneScrollIndicator() {
        let screen = Paper(420, 440, 0xFFFFFF)
        screen.rect(404, 382, 12, 48, 0x7F7F7F)
        let long = Paper(420, 1200, 0xFFFFFF)
        for y in [210, 440, 660, 896, 1142] { long.rect(404, CGFloat(y), 12, 48, 0x7F7F7F) }
        long.rect(390, 0, 4, 1200, 0x000000)
        var pixels = long.raster.data
        pixels.withUnsafeMutableBytes { out in
            screen.raster.data.withUnsafeBytes { last in
                ScrollIndicator.reconcile(out, with: last, width: 420, height: 440, total: 1200, part: 0..<420, footer: 440)
            }
        }
        let expected = Paper(420, 1200, 0xFFFFFF)
        expected.rect(390, 0, 4, 1200, 0x000000)
        expected.rect(404, 1142, 12, 48, 0x7F7F7F)
        #expect(pixels == expected.raster.data)
    }
}

/// Kanif's changes around Ruban's engine.
struct ScrollCaptureKanifTests {
    /// The size limit: a page of text 62,000 rows tall, 760 px wide, scrolled 180 px per picture, is joined
    /// up to 60,000 rows (Ruban stopped at 240 MB), byte for byte, then the capture stops.
    @Test func longPageUpToTheLimit() {
        let width = 760
        let height = 620
        let rows = 62_000
        let page = Paper(width, rows, 0xFAFAFA)
        for i in 0..<(rows / 52) {
            let y = CGFloat(i * 52 + 40)
            page.label(String(format: "L%05d · ligne de contrôle %d", i, i * 7 % 1000), 40, y, 28, 0x222222)
            if i % 9 == 0 { page.rect(420, y - 30, 280, 40, (i * 37) % 0xFFFFFF) }
        }
        let doc = page.raster
        let ribbon = WindowRibbon()
        var offset = 0
        while offset + height <= rows, !ribbon.limit {
            ribbon.take(Raster(w: width, h: height, data: doc.slice(offset, offset + height)))
            offset += 180
        }
        let image = ribbon.composed()!
        #expect(ribbon.limit)
        #expect(image.h > 59_000 && image.h <= 60_000)
        #expect(image.data == doc.slice(0, image.h))
    }

    /// The way back: what the film measured, converted with how far the content moved for what was sent.
    @Test func wayBackMeasured() {
        // An app that scrolls one point per point sent: back by what was sent.
        #expect(ScrollCapture.pointsBack(travelled: 2_000, scale: 2, sent: 1_000) == 1_000)
        // The Finder, about four fifths: 800 points moved for 1,000 sent, back by 1,000.
        #expect(ScrollCapture.pointsBack(travelled: 1_600, scale: 2, sent: 1_000) == 1_000)
        // Nothing sent (you scrolled yourself): one for one.
        #expect(ScrollCapture.pointsBack(travelled: 1_200, scale: 2, sent: 0) == 600)
        // Nothing moved: nothing to go back.
        #expect(ScrollCapture.pointsBack(travelled: 0, scale: 2, sent: 500) == 0)
    }

    /// The preview: its pieces, one below the other, then the end still moving, are the tall picture shrunk, as
    /// it grows; the picture itself is the same with or without it.
    @Test func previewIsTheTallPictureShrunk() {
        let ribbon = WindowRibbon(), alone = WindowRibbon()
        let feed = PreviewFeed(width: PreviewFeed.width)
        var pieces = [CGImage](), live: CGImage?
        for (n, y) in (0...300).map({ $0 * 2480 / 300 }).enumerated() {
            let f = RubanSpecimen.viewport(y)
            ribbon.take(f)
            alone.take(f)
            guard n % 6 == 0, let update = feed.update(ribbon) else { continue }
            if update.restart { pieces = [] }
            if let added = update.added { pieces.append(added) }
            live = update.live
            // At every moment, as tall as the tall picture so far, shrunk.
            let shown = pieces.reduce(0) { $0 + $1.height } + (live?.height ?? 0)
            let expected = Double(ribbon.height) * Double(PreviewFeed.width) / Double(ribbon.width)
            #expect(abs(Double(shown) - expected) <= 1, "\(n): \(shown) for \(expected)")
        }
        let whole = ribbon.composed()!
        #expect(whole.data == alone.composed()!.data)
        let shrunk = PreviewFeed.shrink(whole, from: 0, width: PreviewFeed.width,
                                        height: Int((Double(whole.h) * Double(PreviewFeed.width) / Double(whole.w)).rounded()))!
        let a = Self.pixels(pieces + [live!]), b = Self.pixels([shrunk])
        let count = min(a.count, b.count)
        let difference = (0..<count).reduce(0) { $0 + abs(Int(a[$1]) - Int(b[$1])) }
        #expect(Double(difference) / Double(count) < 4, "\(Double(difference) / Double(count)) a byte")
    }

    /// Images one below the other, as their bytes.
    private static func pixels(_ images: [CGImage]) -> [UInt8] {
        let w = images[0].width, h = images.reduce(0) { $0 + $1.height }
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let c = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        var top = h
        for image in images {
            top -= image.height
            c.draw(image, in: CGRect(x: 0, y: top, width: image.width, height: image.height))
        }
        return bytes
    }

    /// Where the preview goes: beside the part filmed when there's room; else inside, clear of every point
    /// where the wheel may act and of the capsule.
    @Test func previewPlace() {
        let width = ScrollCapture.previewWidth + ScrollCapture.previewChrome
        let tallest = ScrollCapture.previewTallest + ScrollCapture.previewChrome
        let visible = CGRect(x: 0, y: 0, width: 1728, height: 1080)
        func clear(_ slot: (frame: CGRect, fromTop: Bool)?, _ avoid: [CGPoint], _ capsule: CGRect) -> Bool {
            guard let slot else { return false }
            return visible.contains(slot.frame) && !slot.frame.intersects(capsule)
                && avoid.allSatisfy { !slot.frame.insetBy(dx: -24, dy: -24).contains($0) }
        }
        // Chrome as wide as the screen, clicked in the middle, the capsule above the page: inside, top right,
        // as tall as it may be.
        let page = CGRect(x: 2, y: 0, width: 1725, height: 990)
        let capsule = CGRect(x: 564, y: 1000, width: 600, height: 50)
        var avoid = [CGPoint(x: 864, y: 500), CGPoint(x: page.minX + page.width * 0.62, y: page.maxY - page.height * 0.34)]
        var slot = ScrollCapture.previewSlot(width: width, area: page, visible: visible, avoid: avoid, capsule: capsule, tallest: tallest)
        #expect(clear(slot, avoid, capsule) && slot?.fromTop == true && slot?.frame.maxX == page.maxX - 8 && slot?.frame.height == tallest)
        // Clicked near the top right: on the left.
        avoid[0] = CGPoint(x: 1600, y: 900)
        slot = ScrollCapture.previewSlot(width: width, area: page, visible: visible, avoid: avoid, capsule: capsule, tallest: tallest)
        #expect(clear(slot, avoid, capsule) && slot?.frame.minX == page.minX + 8)
        // A panel on the right, where the wheel will go once the page is done: on the left.
        avoid = [CGPoint(x: 864, y: 500)] + [0.52, 0.57].map { CGPoint(x: page.minX + page.width * 0.93, y: page.maxY - page.height * $0) }
        slot = ScrollCapture.previewSlot(width: width, area: page, visible: visible, avoid: avoid, capsule: capsule, tallest: tallest)
        #expect(clear(slot, avoid, capsule) && slot?.frame.minX == page.minX + 8)
        // A window with room beside it: beside, on the right, from its top.
        let narrow = CGRect(x: 500, y: 200, width: 700, height: 700)
        slot = ScrollCapture.previewSlot(width: width, area: narrow, visible: visible, avoid: [CGPoint(x: 850, y: 550)],
                                         capsule: CGRect(x: 550, y: 140, width: 600, height: 50), tallest: tallest)
        #expect(slot?.frame.minX == narrow.maxX + 8 && slot?.frame.maxY == narrow.maxY && slot?.fromTop == true)
        // A low strip as wide as the screen: a small one in its corner; lower still, none.
        var strip = CGRect(x: 2, y: 400, width: 1725, height: 150)
        slot = ScrollCapture.previewSlot(width: width, area: strip, visible: visible, avoid: [CGPoint(x: 864, y: 475)],
                                         capsule: CGRect(x: 564, y: 340, width: 600, height: 50), tallest: tallest)
        #expect(clear(slot, [CGPoint(x: 864, y: 475)], CGRect(x: 564, y: 340, width: 600, height: 50)) && slot?.frame.height == 134)
        strip.size.height = 100
        slot = ScrollCapture.previewSlot(width: width, area: strip, visible: visible, avoid: [CGPoint(x: 864, y: 450)],
                                         capsule: CGRect(x: 564, y: 340, width: 600, height: 50), tallest: tallest)
        #expect(slot == nil)
    }
}

/// Scrolling Capture's row value and bar: the same as the other captures', without Record.
@MainActor struct ScrollCaptureResultTests {
    /// Its row offers Ask, Copy and Save, the other captures' words; Record stays theirs.
    @Test func rowOffersAskCopySave() {
        #expect(CaptureTarget.scroll.choices == [.ask, .copy, .save])
        #expect(CaptureTarget.window.choices == AfterSelecting.allCases)
        let m = ToolboxModel()
        let tool = ToolCatalog.all.first { $0.id == "scroll-capture" }!
        let lines = tool.value!.lines(m, tool)
        #expect(lines.map(\.title) == ["Ask every time", "Copy", "Save"])
        #expect(tool.value!.label == "Scrolling Capture, after selecting")
    }

    /// Asking: the bar has Copy and Save, no Record; a real click on one gives it, with the place where the window
    /// was clicked and the part of it that lit up there, not the bar's.
    @Test(arguments: [(0, CaptureResult.copy), (1, CaptureResult.save)])
    func barClicked(_ button: Int, _ expected: CaptureResult) throws {
        _ = NSApplication.shared
        let screen = NSRect(x: -20_000, y: -20_000, width: 1280, height: 800) // far from every screen
        let window = ZoneSelector.ScreenWindow(frame: NSRect(x: screen.minX + 300, y: screen.minY + 180, width: 640, height: 440),
                                               windowID: 1, ownerPID: 1, ownerName: "Safari")
        let part = NSRect(x: window.frame.minX + 40, y: window.frame.minY + 20, width: 560, height: 360)
        let click = NSPoint(x: part.midX + 100, y: part.midY - 50)
        let selector = ZoneSelector()
        selector.prepareSnapshot(mode: .window, action: .ask, pointer: click, windows: [window], scrolling: true)
        selector.hoverZone = { _, _ in part }
        selector.chooseWindow() // the click on the window, as the overlay makes it
        let overlay = SelectionOverlay(frame: NSRect(origin: .zero, size: screen.size), screenFrame: screen, image: nil, scale: 2,
                                       selector: selector)
        let host = NSWindow(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
        host.contentView = overlay
        overlay.updateBar()
        host.orderFrontRegardless() // far from every screen: nothing shows
        host.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let bar = try #require(overlay.subviews.first { $0 is CaptureBarHost })
        #expect(bar.frame.width == CaptureBar.size(record: false).width)
        // The button's middle: Copy (97 points) then Save… (101), after the bar's 2-point edge.
        let middle: CGFloat = button == 0 ? 48.5 : 97.75 + 50.5
        let x = bar.frame.minX + 2 + middle
        let local = NSPoint(x: x, y: bar.frame.midY)
        selector.pointerOverride = NSPoint(x: screen.minX + local.x, y: screen.minY + local.y) // the pointer on the bar
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: local, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        host.sendEvent(event(.leftMouseDown))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.sendEvent(event(.leftMouseUp))
        for _ in 0..<20 where selector.result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        #expect(selector.result == expected)
        #expect(selector.windowClick == click)
        #expect(selector.windowZone == part)
        host.orderOut(nil)
        host.contentView = nil
    }
}
