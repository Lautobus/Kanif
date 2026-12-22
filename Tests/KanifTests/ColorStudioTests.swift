import AppKit
import Testing
@testable import Kanif

/// Kanif's color (macOS's old QuickDraw has an RGBColor too).
private typealias RGB = Kanif.RGBColor

/// The Color Studio's document and what acts on it: the palette, the color chosen in it (✓), the
/// loose color when none is, the background, the image's marks, the saved palette's name. One ⌘Z
/// takes all of it back. No window, nothing saved, nothing copied.
@MainActor @Suite(.serialized) struct ColorStudioTests {
    private func rgb(_ hex: String) -> RGB { RGB(parsing: hex)! }
    private func swatches(_ codes: [String]) -> [Swatch] { codes.map { Swatch(rgb($0)) } }

    /// A window's model, its document set by hand, nothing kept between tests.
    private func model(_ codes: [String] = [], chosen: Int? = nil) -> ColorWindow {
        let m = ColorWindow(live: false)
        var doc = ColorDocument(palette: swatches(codes))
        if let chosen { doc.select(doc.palette[chosen].id) }
        m.doc = doc
        return m
    }

    /// One turn of the run loop, as at the end of an event in the app: the undo manager closes its
    /// group there. (A timer keeps the loop from returning at once with nothing to wait for.)
    private func endOfEvent(_ m: ColorWindow) {
        let tick = Timer.scheduledTimer(withTimeInterval: 0.005, repeats: false) { _ in }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        tick.invalidate()
        #expect(m.undo.groupingLevel == 0)
    }

    // MARK: Review Focus

    /// 1. Empty: Generate makes five; Color and Contrast work on the loose color; removing does nothing.
    @Test func emptyPalette() {
        let m = model()
        m.removeChosen()
        #expect(m.palette.isEmpty)
        m.setColor(rgb("#AA4465"))
        #expect(m.palette.isEmpty)
        #expect(m.color == rgb("#AA4465"))
        m.generate()
        #expect(m.palette.count == 5)
    }

    /// 2. Full: nothing is added, nothing replaced, it says why.
    @Test func fullNeverReplaces() {
        let codes = ["#111111", "#222222", "#333333", "#444444", "#555555", "#666666", "#777777", "#888888"]
        let m = model(codes, chosen: 0)
        #expect(m.append(rgb("#FF0000")) == false)
        m.insert(between: 3)
        m.paste(text: "#00FF00")
        #expect(m.palette.map(\.color.hex) == codes)
        #expect(m.message == "Palette full · 8 colors")
    }

    /// 3. The chosen color removed: the ✓ goes to its neighbour (none once empty); ⌘Z brings both back.
    @Test func removingTheChosenColor() {
        let m = model(["#111111", "#222222", "#333333"], chosen: 1)
        let b = m.palette[1].id
        m.removeChosen()
        #expect(m.active?.color == rgb("#333333"))
        #expect(m.color == rgb("#333333"))
        endOfEvent(m)
        m.undo.undo()
        #expect(m.doc.selected == b)
        #expect(m.palette.count == 3)
        let one = model(["#111111"], chosen: 0)
        one.removeChosen()
        #expect(one.doc.selected == nil)
    }

    /// 4. Generate, then ⌘Z: colors, locks, ✓, marks and saved name come back together; the
    /// composition history keeps the palette that was replaced.
    @Test func undoAfterGenerate() throws {
        let scratch = try Scratch()
        let lists = ColorWindow.colorLists
        ColorWindow.colorLists = scratch.folder
        defer { ColorWindow.colorLists = lists }
        let m = model(["#111111", "#222222", "#333333"], chosen: 2)
        m.doc.palette[0].locked = true
        m.doc.marks[m.palette[1].id] = CGPoint(x: 0.5, y: 0.5)
        try m.savePalette(named: "A") // a saved palette on show, its file in the color lists
        let before = m.doc
        m.generate()
        #expect(m.palette[0].color == rgb("#111111"))
        #expect(m.doc != before)
        endOfEvent(m)
        m.undo.undo()
        #expect(m.doc == before)
        #expect(m.recent.first?.map(\.color) == before.palette.map(\.color))
    }

    // MARK: The plan's cases

    @Test func selectMovesCheck() {
        let m = model(["#111111", "#222222"], chosen: 0)
        m.select(m.palette[1].id)
        #expect(m.doc.selected == m.palette[1].id)
        #expect(m.color == rgb("#222222"))
    }

    @Test func setColorPaintsChosen() {
        let m = model(["#111111", "#222222", "#333333"], chosen: 1)
        m.setColor(rgb("#FF0000"))
        #expect(m.palette[1].color == rgb("#FF0000"))
        #expect(m.color == rgb("#FF0000"))
    }

    @Test func setColorLooseWhenEmpty() {
        let m = model()
        m.setColor(rgb("#123456"))
        #expect(m.palette.isEmpty)
        #expect(m.color == rgb("#123456"))
    }

    @Test func pasteListReplaces() {
        let m = model(["#AAAAAA"], chosen: 0)
        m.paste(text: "#111111 #222222 #333333")
        #expect(m.palette.map(\.color.hex) == ["#111111", "#222222", "#333333"])
        endOfEvent(m)
        m.undo.undo()
        #expect(m.palette.map(\.color.hex) == ["#AAAAAA"])
    }

    @Test func insertBetweenMixes() {
        let m = model(["#000000", "#FFFFFF"], chosen: 0)
        m.insert(between: 1)
        #expect(m.palette.count == 3)
        #expect(m.palette[1].color == RGB(r: 0.5, g: 0.5, b: 0.5))
        #expect(m.doc.selected == m.palette[1].id)
    }

    // MARK: Around them

    /// A color changed by hand no longer comes from where its mark says (Codex's review).
    @Test func paintRemovesItsMark() {
        let m = model(["#111111", "#222222"], chosen: 0)
        let id = m.palette[1].id
        m.doc.marks[id] = CGPoint(x: 0.2, y: 0.2)
        m.paint(id, rgb("#ABCDEF"))
        #expect(m.doc.marks[id] == nil)
    }

    /// Trying a step of a band paints the chosen color, Restore takes it back.
    @Test func tryAndRestore() {
        let m = model(["#111111", "#222222"], chosen: 1)
        m.tryColor(rgb("#999999"))
        #expect(m.palette[1].color == rgb("#999999"))
        #expect(m.isRestorable)
        m.restore()
        #expect(m.palette[1].color == rgb("#222222"))
    }

    /// Use as Text with a color that isn't in the palette never repaints a block: the color stands
    /// alone, nothing chosen.
    @Test func useAsTextLeavesThePalette() {
        let m = model(["#111111", "#222222"], chosen: 0)
        m.useAsText(rgb("#ABCDEF"))
        #expect(m.palette.map(\.color.hex) == ["#111111", "#222222"])
        #expect(m.doc.selected == nil)
        #expect(m.color == rgb("#ABCDEF"))
        // A color of the palette: it becomes the chosen one.
        m.useAsText(rgb("#222222"))
        #expect(m.doc.selected == m.palette[1].id)
    }

    /// + : a color that goes with the others, chosen, at the end.
    @Test func plusAddsOneThatGoesWith() {
        let m = model(["#19324B", "#EF7057"], chosen: 0)
        m.addSwatch()
        #expect(m.palette.count == 3)
        #expect(m.doc.selected == m.palette[2].id)
        #expect(m.palette[0].color == rgb("#19324B"))
    }

    /// Adjust moves every unlocked color, never a locked one.
    @Test func adjustSparesLocked() {
        let m = model(["#336699", "#996633"], chosen: 0)
        m.doc.palette[1].locked = true
        m.apply(Adjustment(hue: 40))
        #expect(m.palette[0].color != rgb("#336699"))
        #expect(m.palette[1].color == rgb("#996633"))
    }

    // MARK: Saved palettes and the review's fixes

    /// A palette saved, changed, saved again (no question: it updates itself), opened elsewhere.
    @Test func savedPalettesRoundTrip() throws {
        let scratch = try Scratch()
        let lists = ColorWindow.colorLists
        ColorWindow.colorLists = scratch.folder
        defer { ColorWindow.colorLists = lists }
        let m = model(["#2D4A2B", "#4F8948", "#91B76A"], chosen: 0)
        #expect(m.isUnsaved)
        try m.savePalette(named: "Essai A")
        #expect(m.doc.savedName == "Essai A")
        #expect(!m.isUnsaved)
        m.paint(m.palette[0].id, rgb("#AA4465"))
        #expect(m.isUnsaved)
        m.save()
        #expect(!m.isUnsaved)
        #expect(m.savedPalettes == ["Essai A"])
        let other = model()
        other.refreshSavedPalettes()
        other.loadPalette(named: "Essai A")
        #expect(other.palette.map(\.color.hex) == ["#AA4465", "#4F8948", "#91B76A"])
        #expect(other.doc.savedName == "Essai A")
        #expect(!other.isUnsaved)
    }

    /// Generate after opening « A », then ⌘Z: « A » is on show again, as saved.
    @Test func undoBringsBackName() throws {
        let scratch = try Scratch()
        let lists = ColorWindow.colorLists
        ColorWindow.colorLists = scratch.folder
        defer { ColorWindow.colorLists = lists }
        let maker = model(["#111111", "#222222"], chosen: 0)
        try maker.savePalette(named: "A")
        let m = model()
        m.loadPalette(named: "A")
        endOfEvent(m)
        m.generate()
        #expect(m.isUnsaved)
        endOfEvent(m)
        m.undo.undo()
        #expect(m.doc.savedName == "A")
        #expect(!m.isUnsaved)
    }

    /// The CSS copied is CSS whatever the HEX style (bare codes made invalid CSS).
    @Test func cssAlwaysHasHash() {
        let m = model(["#2D4A2B"], chosen: 0)
        m.hexStyle = .bare
        #expect(m.paletteText(.css).contains("--color-1: #2D4A2B;"))
        m.hexStyle = .lower
        #expect(m.paletteText(.css).contains("--color-1: #2d4a2b;"))
    }

    /// A ratio is never rounded up to a threshold it misses: #A96080 on white measures 4.495, it
    /// reads 4.49:1, and Body text (4.5) fails.
    @Test func ratioNeverRoundsUp() {
        let text = rgb("#A96080"), white = RGB.white
        #expect(text.contrast(with: white) < 4.5)
        #expect(text.ratioText(on: white) == "4.49:1")
        #expect(RGB.white.ratioText(on: .black) == "21.00:1")
    }

    /// A negative channel is refused, not read without its sign (Codex's review).
    @Test func negativeChannelRefused() {
        #expect(RGB(parsing: "rgb(-5, 10, 20)") == nil)
        #expect(RGB(parsing: "rgb(5, 10, 20)") != nil)
    }

    /// New Palette with nothing to lose: empty at once, no saved palette on show.
    @Test func newPaletteEmpties() {
        let m = model(["#111111"], chosen: 0)
        m.doc.savedName = "A"
        m.doc.savedColors = ["#111111"]
        m.newPalette()
        #expect(m.palette.isEmpty)
        #expect(m.doc.savedName == nil)
    }

    // MARK: Round 2: his requests and the deferred minors

    /// Duplicate: a copy right after it, chosen, unlocked, to start a variant from.
    @Test func duplicateMakesAVariantToStartFrom() {
        let m = model(["#111111", "#AA4465", "#333333"], chosen: 0)
        m.doc.palette[1].locked = true
        let id = m.palette[1].id
        m.duplicate(id)
        #expect(m.palette.map(\.color.hex) == ["#111111", "#AA4465", "#AA4465", "#333333"])
        #expect(m.doc.selected == m.palette[2].id)
        #expect(m.palette[2].id != id)
        #expect(!m.palette[2].locked)
        let full = model(["#111111", "#222222", "#333333", "#444444", "#555555", "#666666", "#777777", "#888888"], chosen: 0)
        full.duplicate(full.palette[0].id)
        #expect(full.palette.count == 8)
        #expect(full.message == "Palette full · 8 colors")
    }

    /// Adjust can't open with no color: the button and View › Adjust say the same.
    @Test func adjustNeedsAColor() {
        let m = model()
        #expect(!m.canOpen(.adjust))
        let item = NSMenuItem(title: "Adjust", action: #selector(ColorWindow.showPage(_:)), keyEquivalent: "3")
        item.tag = ColorWindow.Page.allCases.firstIndex(of: .adjust)!
        m.showPage(item)
        #expect(m.page == .palette)
        let one = model(["#111111"], chosen: 0)
        #expect(one.canOpen(.adjust))
    }

    /// ⌘Z never opens again an image that was closed (it isn't part of the change).
    @Test func undoKeepsAClosedImageClosed() {
        let m = model()
        let picture = NSImage(size: NSSize(width: 40, height: 20), flipped: false) { r in
            NSColor.systemTeal.setFill()
            r.fill()
            return true
        }
        m.take(picture)
        #expect(m.image != nil)
        m.closeImage()
        endOfEvent(m)
        m.toggleLock(m.palette[0].id)
        endOfEvent(m)
        m.undo.undo()
        #expect(!m.showingImage)
    }

    /// Rename onto a name taken: that palette is replaced (it was asked), the rename goes through.
    @Test func renameOntoATakenName() throws {
        let scratch = try Scratch()
        let lists = ColorWindow.colorLists
        ColorWindow.colorLists = scratch.folder
        defer { ColorWindow.colorLists = lists }
        let other = model(["#222222"], chosen: 0)
        try other.savePalette(named: "B")
        let m = model(["#111111"], chosen: 0)
        try m.savePalette(named: "A")
        try m.renameSavedPalette(to: "B")
        #expect(m.doc.savedName == "B")
        #expect(!FileManager.default.fileExists(atPath: m.savedFile("A").path))
        let check = model()
        check.loadPalette(named: "B")
        #expect(check.palette.map(\.color.hex) == ["#111111"])
    }

    /// The history of compositions keeps its locks between launches.
    @Test func compositionsKeepTheirLocks() {
        let keys = ["colorPicker.recent", "colorPicker.recentLocks"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        let m = ColorWindow(live: true)
        m.recent = [[Swatch(rgb("#111111"), locked: true), Swatch(rgb("#222222"))]]
        let later = ColorWindow(live: true)
        #expect(later.recent.first?.map(\.locked) == [true, false])
    }

    /// Body text's line says what it is for, not « Normal text » again.
    @Test func bodyTextSaysWhatFor() {
        #expect(!ReadingUse.normal.detail.contains("Normal text"))
    }

    /// A code typed anywhere: a new color, the same one (nothing), or not a color (refused).
    @Test func typedCodes() {
        let c = rgb("#AA4465")
        #expect(HexField.outcome(of: "#3a7bd5", for: c) == .color(rgb("#3A7BD5")))
        #expect(HexField.outcome(of: "#AA4465", for: c) == .same)
        #expect(HexField.outcome(of: "zz", for: c) == .refused)
        #expect(HexField.outcome(of: "rgb(-1, 2, 3)", for: c) == .refused)
    }

    // MARK: Generate's methods (Coolors')

    /// How far two hues are, round the wheel.
    private func gap(_ a: Double, _ b: Double) -> Double {
        let d = abs((a - b).truncatingRemainder(dividingBy: 360))
        return min(d, 360 - d)
    }

    /// Each method keeps its colors on its own hues, around the locked color's: one hue
    /// (Monochromatic), its neighbours (Analogous), the opposite (Complementary), the two beside
    /// the opposite (Split Complementary), the three thirds (Triadic). Grays have no hue to check.
    @Test(arguments: [
        (GenerateMethod.monochromatic, [0.0]),
        (.complementary, [0, 180]),
        (.split, [0, 150, 210]),
        (.triadic, [0, 120, 240]),
    ])
    func methodsKeepTheirHues(_ method: GenerateMethod, _ offsets: [Double]) {
        let anchor = Swatch(rgb("#3A7BD5"), locked: true)
        let base = anchor.color.oklch.h
        for _ in 0..<20 {
            let made = PaletteMaker.make([anchor] + (0..<4).map { _ in Swatch(rgb("#808080")) }, method: method)
            #expect(made[0] == anchor.color)
            for color in made.dropFirst() where color.oklch.c > 0.04 {
                let nearest = offsets.map { gap(color.oklch.h, base + $0) }.min()!
                #expect(nearest < 20, "\(method): \(color.hex) at \(color.oklch.h), base \(base)")
            }
        }
    }

    /// Analogous: every color within the neighbours of the locked one's hue.
    @Test func analogousStaysNear() {
        let anchor = Swatch(rgb("#AA4465"), locked: true)
        let base = anchor.color.oklch.h
        for _ in 0..<20 {
            let made = PaletteMaker.make([anchor, Swatch(.white), Swatch(.white), Swatch(.white), Swatch(.white)], method: .analogous)
            for color in made where color.oklch.c > 0.04 { #expect(gap(color.oklch.h, base) < 50) }
        }
    }

    /// Generate uses the method chosen; Auto at first.
    @Test func generateUsesTheMethodChosen() {
        let m = model(["#3A7BD5", "#808080", "#808080"], chosen: 0)
        #expect(m.generateMethod == .auto)
        m.doc.palette[0].locked = true
        m.generateMethod = .complementary
        m.generate()
        let base = m.palette[0].color.oklch.h
        for color in m.palette.dropFirst().map(\.color) where color.oklch.c > 0.04 {
            #expect(min(gap(color.oklch.h, base), gap(color.oklch.h, base + 180)) < 20)
        }
    }

    // MARK: Generate, on Coolors' model (measured on 26 + 10 of its palettes, 2026-12-22)

    /// OKLab distance between two colors.
    private func distance(_ x: RGB, _ y: RGB) -> Double {
        let a = x.oklch, b = y.oklch
        let ax = a.c * cos(a.h * .pi / 180), ay = a.c * sin(a.h * .pi / 180)
        let bx = b.c * cos(b.h * .pi / 180), by = b.c * sin(b.h * .pi / 180)
        return ((a.l - b.l) * (a.l - b.l) + (ax - bx) * (ax - bx) + (ay - by) * (ay - by)).squareRoot()
    }

    private func generated(_ runs: Int, from start: [Swatch] = []) -> [[RGB]] {
        (0..<runs).map { _ in PaletteMaker.make(start) }
    }

    /// Coolors doesn't sort dark to light: 6 of its 26 palettes went one way or the other.
    @Test func notSortedByPlace() {
        let palettes = generated(300)
        let sorted = palettes.filter { p in
            let l = p.map(\.oklch.l)
            return zip(l, l.dropFirst()).allSatisfy { $0 <= $1 } || zip(l, l.dropFirst()).allSatisfy { $0 >= $1 }
        }
        #expect(Double(sorted.count) / 300 < 0.35, "\(sorted.count) of 300 sorted")
    }

    /// Neighbours resemble each other more than colors far apart (Coolors: 0.21 against 0.33 in
    /// OKLab, 0.63): the palette reads as a walk from one color to the next.
    @Test func neighboursResembleEachOther() {
        var near: [Double] = [], far: [Double] = []
        for p in generated(300) {
            for i in p.indices {
                for j in p.indices where j > i {
                    if j == i + 1 { near.append(distance(p[i], p[j])) } else { far.append(distance(p[i], p[j])) }
                }
            }
        }
        #expect(near.reduce(0, +) / Double(near.count) < 0.72 * far.reduce(0, +) / Double(far.count))
    }

    /// A palette spans a good part of the range (Coolors: 51 points on average), not always all of it.
    @Test func coversTheRange() {
        let spans = generated(300).map { p in p.map(\.oklch.l).max()! - p.map(\.oklch.l).min()! }
        let mean = spans.reduce(0, +) / Double(spans.count)
        #expect(mean > 0.4 && mean < 0.8, "\(mean)")
    }

    /// A very light color locked: the others fill what it lacks (Coolors: 1 very light in 40), and
    /// it stays where it is.
    @Test func complementsTheLockedColors() {
        let light = Swatch(rgb("#F1E9DA"), locked: true)
        var others: [RGB] = []
        for _ in 0..<100 {
            let p = PaletteMaker.make([light] + (0..<4).map { _ in Swatch(rgb("#808080")) })
            #expect(p[0] == light.color)
            others += p.dropFirst()
        }
        let veryLight = others.filter { $0.oklch.l > 0.8 }.count
        #expect(Double(veryLight) / Double(others.count) < 0.1, "\(veryLight) of \(others.count)")
    }

    /// + : one more color at the end, everything else kept, as far from the others as Generate
    /// keeps from the locked colors.
    @Test func plusKeepsItsDistance() {
        let start = ["#111111", "#333333", "#555555"].map { Swatch(rgb($0)) }
        for _ in 0..<50 {
            let p = PaletteMaker.make(start, adding: true)
            #expect(Array(p.prefix(3)) == start.map(\.color))
            #expect(start.map { distance($0.color, p[3]) }.min()! >= PaletteMaker.room(keeping: 3))
        }
    }

    /// No free color comes closer than `room` to a locked one, with one lock or two (Coolors:
    /// never under 0.196 in 120 colors).
    @Test(arguments: [[nil, nil, nil, nil, "#1B1B2F"], [nil, nil, "#E63946", nil, nil], ["#F1E9DA", nil, nil, nil, "#1B1B2F"]])
    func freeColorsKeepAway(_ codes: [String?]) {
        let locked = codes.compactMap { $0 }.map(rgb)
        for p in free(100, with(codes)) {
            for color in p { #expect(locked.map { distance($0, color) }.min()! >= PaletteMaker.room(keeping: locked.count)) }
        }
    }

    /// From gray to as vivid as can be, color by color, often in the same palette (Coolors, 300
    /// colors: 16 % near gray, 40 % muted, 10 % very vivid; a third of its palettes have both a
    /// gray and a vivid color).
    @Test func vividnessLikeCoolors() {
        let palettes = generated(500)
        let chroma = palettes.flatMap { $0 }.map(\.oklch.c)
        let share = { (test: (Double) -> Bool) in Double(chroma.filter(test).count) / Double(chroma.count) }
        #expect((0.08...0.25).contains(share { $0 < 0.03 }), "near gray \(share { $0 < 0.03 })")
        #expect((0.3...0.5).contains(share { $0 < 0.06 }), "muted \(share { $0 < 0.06 })")
        #expect((0.05...0.18).contains(share { $0 > 0.18 }), "vivid \(share { $0 > 0.18 })")
        let both = palettes.filter { p in p.contains { $0.oklch.c < 0.03 } && p.contains { $0.oklch.c > 0.12 } }.count
        #expect((0.2...0.5).contains(Double(both) / 500), "gray and vivid \(both) of 500")
    }

    /// Three colors locked: the room is shared, the others keep the palette's usual lightnesses
    /// instead of all going where room is left (Coolors: a quarter dark, a third very light, none
    /// closer than 0.10; with 0.20 kept for each lock, seven in ten went dark).
    @Test func threeLocksShareTheRoom() {
        let codes: [String?] = ["#457B9D", nil, "#E9C46A", nil, "#2A9D8F"]
        let locked = codes.compactMap { $0 }.map(rgb)
        let others = free(200, with(codes)).flatMap { $0 }
        for color in others { #expect(locked.map { distance($0, color) }.min()! >= PaletteMaker.room(keeping: 3)) }
        #expect(Double(others.filter { $0.oklch.l < 0.4 }.count) / Double(others.count) < 0.4)
        #expect(Double(others.filter { $0.oklch.l > 0.8 }.count) / Double(others.count) > 0.12)
    }

    /// Some palettes narrow, most wide, mostly towards the light end (Coolors: spans from 12 to 79
    /// points, a fifth under 30; 4 colors in 10 above 80, 1.5 under 40).
    @Test func spansVaryLikeCoolors() {
        let palettes = generated(500)
        let spans = palettes.map { p in p.map(\.oklch.l).max()! - p.map(\.oklch.l).min()! }
        let narrow = Double(spans.filter { $0 < 0.3 }.count) / 500
        #expect(narrow > 0.08 && narrow < 0.35, "\(narrow)")
        let all = palettes.flatMap { $0 }.map(\.oklch.l)
        let light = Double(all.filter { $0 > 0.8 }.count) / Double(all.count)
        let dark = Double(all.filter { $0 < 0.4 }.count) / Double(all.count)
        #expect(light > 0.25 && light < 0.5, "light \(light)")
        #expect(dark > 0.07 && dark < 0.25, "dark \(dark)")
    }

    // MARK: Generate with locks, on Coolors' model (4 more cases measured, 2026-12-22)

    private func free(_ runs: Int, _ start: [Swatch]) -> [[RGB]] {
        (0..<runs).map { _ in
            let p = PaletteMaker.make(start)
            for (i, s) in start.enumerated() where s.locked { #expect(p[i] == s.color) }
            return p.enumerated().filter { !start[$0.offset].locked }.map(\.element)
        }
    }

    private func with(_ codes: [String?]) -> [Swatch] {
        codes.map { $0.map { Swatch(rgb($0), locked: true) } ?? Swatch(rgb("#808080")) }
    }

    /// A dark color locked: the others aren't dark (Coolors: none under 40 in 40).
    @Test func lockedDarkGetsLighterOthers() {
        let others = free(100, with([nil, nil, nil, nil, "#1B1B2F"])).flatMap { $0 }
        #expect(Double(others.filter { $0.oklch.l < 0.4 }.count) / Double(others.count) < 0.1)
    }

    /// A light and a dark color locked: the others fill the middle (Coolors: 30 of 30 between 40 and 80).
    @Test func lockedEndsGetTheMiddle() {
        let others = free(100, with(["#F1E9DA", nil, nil, nil, "#1B1B2F"])).flatMap { $0 }
        #expect(Double(others.filter { (0.38...0.82).contains($0.oklch.l) }.count) / Double(others.count) > 0.8)
    }

    /// A middle color locked: the others go towards both ends (Coolors: 7 of 40 near it).
    @Test func lockedMiddleGetsBothEnds() {
        let locked = rgb("#E63946")
        let others = free(100, with([nil, nil, "#E63946", nil, nil])).flatMap { $0 }
        let near = others.filter { abs($0.oklch.l - locked.oklch.l) < 0.1 }.count
        #expect(Double(near) / Double(others.count) < 0.25)
    }

    /// Auto doesn't follow a locked color's hue (Coolors: 12 % of the others within 30° of it).
    @Test func autoDoesNotFollowTheLockedHue() {
        let locked = rgb("#E63946")
        let colored = free(100, with([nil, nil, "#E63946", nil, nil])).flatMap { $0 }.filter { $0.oklch.c > 0.03 }
        let near = colored.filter { gap($0.oklch.h, locked.oklch.h) < 30 }.count
        #expect(Double(near) / Double(colored.count) < 0.3, "\(near) of \(colored.count)")
    }

    /// The color beside a locked one doesn't resemble it more than the others do (Coolors: 0.57
    /// against 0.53).
    @Test func noLikenessForcedBesideALock() {
        let locked = rgb("#1B1B2F")
        var beside: [Double] = [], away: [Double] = []
        for _ in 0..<200 {
            let p = PaletteMaker.make(with([nil, nil, nil, nil, "#1B1B2F"]))
            beside.append(distance(p[3], locked))
            away += p.prefix(3).map { distance($0, locked) }
        }
        let b = beside.reduce(0, +) / Double(beside.count), a = away.reduce(0, +) / Double(away.count)
        #expect(b > 0.85 * a, "beside \(b), away \(a)")
    }
}
