import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The Studio's palette: 0 to 8 colors, each one lockable. Made by hand (Pick, + , a block's
// eyedropper or shades, the editor), by Generate or Adjust, from an image, or from a palette kept
// in macOS's color lists (~/Library/Colors), which the Colors panel of Pages, Keynote or TextEdit
// shows too.

/// One color of the palette.
struct Swatch: Identifiable, Equatable {
    let id: String
    var color: RGBColor
    var locked: Bool

    init(_ color: RGBColor, locked: Bool = false) {
        id = UUID().uuidString
        self.color = color
        self.locked = locked
    }
}

/// How Copy writes the palette.
enum PaletteFormat: String, CaseIterable, Identifiable {
    case css, hex, rgb

    var id: String { rawValue }

    var title: String {
        switch self {
        case .css: "CSS Variables"
        case .hex: "HEX List"
        case .rgb: "RGB List"
        }
    }
}

/// What a text pair is judged for (WCAG 2.2): large text and body text at AA, body text at AAA.
enum ReadingUse: String, CaseIterable {
    case large = "Large text"
    case normal = "Body text"
    case enhanced = "Body text · AAA"

    var threshold: Double { self == .large ? 3 : self == .normal ? 4.5 : 7 }

    var detail: String {
        switch self {
        case .large: "AA · 3:1    18 pt, or 14 pt bold"
        case .normal: "AA · 4.5:1    Paragraphs, labels, buttons"
        case .enhanced: "Enhanced · 7:1"
        }
    }
}

extension RGBColor {
    /// The contrast ratio as read, two decimals, never rounded up: 4.495 reads 4.49:1, since it
    /// misses 4.5.
    func ratioText(on background: RGBColor) -> String {
        String(format: "%.2f:1", (contrast(with: background) * 100 + 1e-9).rounded(.down) / 100)
    }

    /// The nearest color on the way to black or white that reads as `needs` on that background, in
    /// its own hue; nil when even black and white don't.
    func nearest(on background: RGBColor, reaching needs: Double) -> RGBColor? {
        for step in 1...100 {
            for toward in [RGBColor.black, .white] {
                let tried = mixed(with: toward, Double(step) / 100)
                if tried.contrast(with: background) >= needs { return tried }
            }
        }
        return nil
    }
}

// MARK: - Generate

/// How Generate places its hues around the base one (Coolors' methods; the names of Color's
/// Harmony band): Auto turns a few accents away from it at random; the others keep to a harmony.
enum GenerateMethod: String, CaseIterable {
    case auto, monochromatic, analogous, complementary, split, triadic

    var title: String {
        switch self {
        case .auto: "Auto"
        case .monochromatic: "Monochromatic"
        case .analogous: "Analogous"
        case .complementary: "Complementary"
        case .split: "Split"
        case .triadic: "Triadic"
        }
    }

    /// The hue of new color `index` of `count`, around `base`; `turn` is Auto's random accent.
    func hue(_ base: Double, index: Int, of count: Int, turn: Double) -> Double {
        let t = count == 1 ? 0.5 : Double(index) / Double(count - 1)
        switch self {
        case .auto: return base + (t < 0.48 ? t * 65 : turn + (t - 0.5) * 55)
        case .monochromatic: return base
        case .analogous: return base - 30 + 60 * t
        case .complementary: return base + [0, 180][index % 2]
        case .split: return base + [0, 150, 210][index % 3]
        case .triadic: return base + [0, 120, 240][index % 3]
        }
    }
}

/// Colors that go together, made in OKLCH, on the model of Coolors (measured on its palettes,
/// 2026-12-22): their lightnesses spread over a range drawn for each palette, wide or narrow,
/// mostly towards the light end; their hues follow the method; none comes closer than `room` to a
/// color kept, while two new ones may be near twins; they are placed as a walk, each next to a
/// color it resembles more often than not, never sorted dark to light. The colors kept stay at
/// their place.
enum PaletteMaker {
    /// How far a new color keeps from the colors kept, in OKLab: 0.4 shared among them, at most
    /// 0.2. With one or two locks, no free color of Coolors' came closer than 0.20 to a locked one
    /// (with no lock, 4 pairs in 10 do); with three, as close as 0.10, a tenth under 0.13.
    static func room(keeping count: Int) -> Double { min(0.2, 0.4 / Double(max(count, 1))) }

    /// The palette's colors, the locked ones kept (an empty palette gets five). `adding`: one more
    /// at the end, all of them kept.
    static func make(_ existing: [Swatch], adding: Bool = false, method: GenerateMethod = .auto) -> [RGBColor] {
        let n = adding ? min(ColorWindow.paletteSizes.upperBound, existing.count + 1) : existing.isEmpty ? 5 : existing.count
        var slots: [RGBColor?] = (0..<n).map { i in i < existing.count && (adding || existing[i].locked) ? existing[i].color : nil }
        let kept = slots.compactMap { $0 }
        let free = slots.indices.filter { slots[$0] == nil }
        guard !free.isEmpty else { return kept }
        // Auto turns its hues at random whatever is kept, as Coolors does (a locked color's hue
        // came back no more often than chance); a harmony is built on the most colorful color kept.
        let anchor = method == .auto ? nil : kept.max { $0.oklch.c < $1.oklch.c }?.oklch
        let base = anchor.flatMap { $0.c > 0.025 ? $0.h : nil } ?? Double.random(in: 0..<360)
        let turn = [25.0, 45, 145, 165, 200, -50, -135].randomElement()!
        // How vivid, as a share of the most a color of that lightness and hue can be: around the
        // palette's own (0.45 to 0.85), each color up to 0.5 off, from gray to the most vivid
        // (Coolors, 300 colors: 16 % near gray, 40 % muted, 10 % very vivid, gray and vivid
        // together in a palette in three).
        let mood = Double.random(in: 0.45...0.85)
        var made: [RGBColor] = []
        for (k, light) in lightnesses(free.count).enumerated() {
            let hue = method.hue(base, index: k, of: free.count, turn: turn)
            let vivid = min(1, max(0, mood + .random(in: -0.5...0.5)))
            made.append(color(light, hue: hue, vivid: vivid, apartFrom: kept, besides: made))
        }
        walk(made, into: &slots)
        return slots.map { $0! }
    }

    /// `count` lightnesses, one in each part of a range drawn for the palette, in a random order,
    /// on Coolors' numbers: a palette in five narrow (width 0.12 to 0.35), the others wide (0.6 to
    /// 0.9), its light end from 0.88 to 0.98, the parts leaning towards it (Coolors' palettes span
    /// 51 points on average, a fifth under 30; 4 colors in 10 above 80, 1.5 under 40).
    static func lightnesses(_ count: Int) -> [Double] {
        let high = Double.random(in: 0.88...0.98)
        let width = Double.random(in: 0..<1) < 0.2 ? Double.random(in: 0.12...0.35) : .random(in: 0.6...0.9)
        let low = max(0.15, high - width)
        return (0..<count).map { part in
            low + (high - low) * pow((Double(part) + .random(in: 0.15...0.85)) / Double(count), 0.8)
        }.shuffled()
    }

    /// The color of `light` and `hue`, `vivid` the share of the most it can be, `room` away from
    /// every color kept: when it comes closer, another lightness anywhere, and failing that the
    /// farthest one tried. Never twice the same.
    static func color(_ light: Double, hue: Double, vivid: Double, apartFrom kept: [RGBColor], besides made: [RGBColor]) -> RGBColor {
        var best: (value: RGBColor, gap: Double)?
        var light = light
        func value(_ light: Double) -> RGBColor {
            RGBColor.mapped(light, vivid * RGBColor.mapped(light, 0.4, hue).oklch.c, hue)
        }
        for _ in 0..<40 {
            let value = value(light)
            if !made.contains(value), !kept.contains(value) {
                let gap = kept.map { distance($0, value) }.min() ?? 1
                if gap >= room(keeping: kept.count) { return value }
                if gap > best?.gap ?? -1 { best = (value, gap) }
            }
            light = .random(in: 0.15...0.97)
        }
        return best?.value ?? value(light)
    }

    /// Puts the new colors in the free places, from left to right: each one drawn among those left,
    /// the ones resembling the new color just before it far the likelier. A walk from color to
    /// color, not a sort: as in Coolors, neighbours are about 0.63 as far apart as colors farther
    /// away, and a palette in four or five comes out sorted dark to light or back. Beside a color
    /// kept, any of them (Coolors forces no likeness there).
    static func walk(_ colors: [RGBColor], into slots: inout [RGBColor?]) {
        var left = colors
        var placed = Set<Int>()
        for i in slots.indices where slots[i] == nil {
            let pick: Int
            if i > 0, placed.contains(i - 1), let beside = slots[i - 1] {
                let weights = left.map { pow(1 / max(distance($0, beside), 0.04), 6) }
                var draw = Double.random(in: 0..<weights.reduce(0, +))
                pick = weights.firstIndex { weight in
                    draw -= weight
                    return draw < 0
                } ?? left.count - 1
            } else {
                pick = Int.random(in: left.indices)
            }
            slots[i] = left.remove(at: pick)
            placed.insert(i)
        }
    }

    /// How far two colors are in OKLab: lightness and color together.
    static func distance(_ x: RGBColor, _ y: RGBColor) -> Double {
        let a = x.oklch, b = y.oklch
        let ax = a.c * cos(a.h * .pi / 180), ay = a.c * sin(a.h * .pi / 180)
        let bx = b.c * cos(b.h * .pi / 180), by = b.c * sin(b.h * .pi / 180)
        return ((a.l - b.l) * (a.l - b.l) + (ax - bx) * (ax - bx) + (ay - by) * (ay - by)).squareRoot()
    }
}

extension RGBColor {
    /// From OKLCH (lightness 0…1, chroma, hue in degrees); a chroma past what sRGB holds is
    /// lowered until it fits, the lightness and the hue kept.
    static func mapped(_ light: Double, _ chroma: Double, _ hue: Double) -> RGBColor {
        let angle = hue * .pi / 180
        var c = chroma
        while true {
            let a = c * cos(angle), b = c * sin(angle)
            let l = pow(light + 0.3963377774 * a + 0.2158037573 * b, 3)
            let m = pow(light - 0.1055613458 * a - 0.0638541728 * b, 3)
            let s = pow(light - 0.0894841775 * a - 1.291485548 * b, 3)
            let red = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
            let green = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
            let blue = -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s
            func gamma(_ x: Double) -> Double { x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055 }
            if c < 0.001 || (min(red, green, blue) >= 0 && max(red, green, blue) <= 1) {
                return RGBColor(r: gamma(red), g: gamma(green), b: gamma(blue))
            }
            c *= 0.92
        }
    }
}

/// Color's Scale, and a block's shades: five steps to white, the color itself at 500, five to black.
enum ColorScale {
    static let names = ["50", "100", "200", "300", "400", "500", "600", "700", "800", "900", "950"]
    /// The color's own step.
    static let reference = 5

    static func colors(_ c: RGBColor) -> [RGBColor] {
        let lighter = (1...5).reversed().map { c.mixed(with: .white, Double($0) * 0.17) }
        let darker = (1...5).map { c.mixed(with: .black, Double($0) * 0.17) }
        return lighter + [c] + darker
    }
}

/// Adjust: the hue turned, the saturation and brightness moved, warmer or cooler, all together,
/// on the colors not locked.
struct Adjustment: Equatable {
    var hue = 0.0
    var saturation = 0.0
    var brightness = 0.0
    var warmth = 0.0

    func applied(to color: RGBColor) -> RGBColor {
        let v = color.hsb
        let c = RGBColor(hue: v.h + hue, saturation: max(0, min(1, v.s + saturation / 100)),
                         brightness: max(0, min(1, v.b + brightness / 100)))
        return RGBColor(r: c.r + warmth / 400, g: c.g, b: c.b - warmth / 400)
    }
}

// MARK: - Image

/// The image a palette was taken from: its picture, and its pixels to sample (where each color
/// was found is in the document, `ColorDocument.marks`).
struct PaletteImage {
    let image: NSImage
    let width: Int
    let height: Int
    /// RGBA, the top row first, on white (a see-through pixel reads as it shows).
    private let pixels: [UInt8]

    /// The image drawn at most 640 pixels wide; nil when macOS can't read it.
    init?(_ image: NSImage) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil), cg.width > 0, cg.height > 0 else { return nil }
        let scale = min(1, 640 / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * scale)), h = max(1, Int(Double(cg.height) * scale))
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let context = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.interpolationQuality = .medium
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        self.image = image
        width = w
        height = h
        pixels = data
    }

    /// The color under a point (0…1 from the top left).
    func color(at point: CGPoint) -> RGBColor {
        let x = min(max(Int(point.x * Double(width)), 0), width - 1)
        let y = min(max(Int(point.y * Double(height)), 0), height - 1)
        let i = (y * width + x) * 4
        return RGBColor(r: Double(pixels[i]) / 255, g: Double(pixels[i + 1]) / 255, b: Double(pixels[i + 2]) / 255)
    }

    /// Its main colors: the most frequent, each as far as can be from those already taken, the
    /// darkest first, with where each was found.
    func mainColors(_ count: Int) -> [(color: RGBColor, point: CGPoint)] {
        struct Bucket { var r: Int; var g: Int; var b: Int; var n: Int; var at: Int }
        var buckets: [Int: Bucket] = [:]
        let stride = max(1, width / 160) // about 160 samples across
        for y in Swift.stride(from: 0, to: height, by: stride) {
            for x in Swift.stride(from: 0, to: width, by: stride) {
                let i = (y * width + x) * 4
                let r = Int(pixels[i]), g = Int(pixels[i + 1]), b = Int(pixels[i + 2])
                let key = (r >> 4) * 256 + (g >> 4) * 16 + (b >> 4)
                buckets[key, default: Bucket(r: r, g: g, b: b, n: 0, at: y * width + x)].n += 1
            }
        }
        let pool = Array(buckets.values.sorted { $0.n > $1.n }.prefix(320))
        guard !pool.isEmpty else { return [] }
        var taken: [Bucket] = []
        for _ in 0..<min(count, pool.count) {
            var best = -1.0
            var pick = pool[0]
            for bucket in pool {
                let distance = taken.isEmpty ? 1 : taken.map {
                    Double(($0.r - bucket.r) * ($0.r - bucket.r) + ($0.g - bucket.g) * ($0.g - bucket.g) + ($0.b - bucket.b) * ($0.b - bucket.b))
                }.min()!
                let score = distance * Double(bucket.n).squareRoot()
                if score > best { best = score; pick = bucket }
            }
            taken.append(pick)
        }
        return taken.map { bucket in
            (RGBColor(r: Double(bucket.r) / 255, g: Double(bucket.g) / 255, b: Double(bucket.b) / 255),
             CGPoint(x: (Double(bucket.at % width) + 0.5) / Double(width), y: (Double(bucket.at / width) + 0.5) / Double(height)))
        }
        .sorted { $0.0.luminance < $1.0.luminance }
    }
}

// MARK: - The palette's actions

extension ColorWindow {
    /// Empty at first, up to eight.
    nonisolated static let paletteSizes = 0...8
    /// The demo's palette (`--demo-color`); a first launch starts empty.
    static let startingPalette = ["#5B9AF9", "#F7BF53", "#EE593F", "#162D53", "#FFF4DE"]

    var canAddSwatch: Bool { palette.count < Self.paletteSizes.upperBound }
    var canGenerate: Bool { palette.isEmpty || palette.contains { !$0.locked } }

    func swatch(_ id: String) -> Swatch? { palette.first { $0.id == id } }

    func toggleLock(_ id: String) {
        guard let index = palette.firstIndex(where: { $0.id == id }) else { return }
        record()
        doc.palette[index].locked.toggle()
    }

    /// A color at the end, chosen. Full: nothing is pushed out, it says so.
    @discardableResult
    func append(_ value: RGBColor) -> Bool {
        guard canAddSwatch else {
            notify("Palette full · 8 colors")
            return false
        }
        record()
        let swatch = Swatch(value)
        doc.palette.append(swatch)
        doc.select(swatch.id)
        return true
    }

    /// « + » between two colors: the mix of the two, chosen.
    func insert(between index: Int) {
        guard canAddSwatch else { return notify("Palette full · 8 colors") }
        guard index > 0, index < palette.count else { return }
        record()
        let middle = Swatch(palette[index - 1].color.mixed(with: palette[index].color, 0.5))
        doc.palette.insert(middle, at: index)
        doc.select(middle.id)
    }

    /// Duplicate: a copy right after it, chosen and unlocked, to start a variant from.
    func duplicate(_ id: String) {
        guard let index = palette.firstIndex(where: { $0.id == id }) else { return }
        guard canAddSwatch else { return notify("Palette full · 8 colors") }
        record()
        let copy = Swatch(palette[index].color)
        doc.palette.insert(copy, at: index + 1)
        doc.select(copy.id)
    }

    /// The trash, or Remove: its neighbour is chosen if it was; down to none.
    func remove(_ id: String) {
        guard let index = palette.firstIndex(where: { $0.id == id }) else { return }
        record()
        doc.palette.remove(at: index)
        doc.marks[id] = nil
        if doc.selected == id { doc.select(palette.isEmpty ? nil : palette[min(index, palette.count - 1)].id) }
        if shadesOf == id { shadesOf = nil }
    }

    /// Delete: the chosen color.
    func removeChosen() {
        if let id = doc.selected { remove(id) }
    }

    /// A block dragged by its grip, or moved by VoiceOver: `index` among the others.
    func move(_ ids: [String], to index: Int) {
        let moving = palette.filter { ids.contains($0.id) }
        var rest = palette.filter { !ids.contains($0.id) }
        rest.insert(contentsOf: moving, at: min(max(index, 0), rest.count))
        guard rest != palette else { return }
        record()
        doc.palette = rest
    }

    /// A block's eyedropper, a shade clicked: that block takes the color.
    func paint(_ id: String, _ value: RGBColor) {
        guard swatch(id)?.color != value else { return }
        record()
        doc.paint(value, id: id)
    }

    /// Generate, or the space bar: new colors for the blocks not locked (an empty palette gets
    /// five); the palette replaced is kept in the history of compositions.
    func generate() {
        guard canGenerate else { return notify("Unlock a color first") }
        record()
        archiveCurrent()
        let made = PaletteMaker.make(palette, method: generateMethod)
        if palette.isEmpty {
            doc.palette = made.map { Swatch($0) }
        } else {
            for index in palette.indices where !palette[index].locked { doc.paint(made[index], id: palette[index].id) }
        }
        doc.select(doc.selected ?? doc.palette.first?.id)
        doc.marks = [:]
        image = nil
    }

    /// + : one more color, in the tone the others lack, chosen, its Color page open.
    func addSwatch() {
        guard canAddSwatch else { return notify("Palette full · 8 colors") }
        guard let value = PaletteMaker.make(palette, adding: true, method: generateMethod).last, append(value) else { return }
        open(.color)
    }

    /// Adjust › Apply: the colors not locked moved together; the palette before stays in the
    /// history of compositions.
    func apply(_ adjustment: Adjustment) {
        guard adjustment != Adjustment(), palette.contains(where: { !$0.locked }) else { return }
        record()
        archiveCurrent()
        for swatch in palette where !swatch.locked { doc.paint(adjustment.applied(to: swatch.color), id: swatch.id) }
    }

    /// The palette about to be replaced, first in the history of compositions (12).
    func archiveCurrent() {
        guard !palette.isEmpty else { return }
        let colors = palette.map(\.color)
        recent = Array(([palette] + recent.filter { $0.map(\.color) != colors }).prefix(12))
    }

    /// Another palette in this one's place (an image's, a saved one, a pasted list, a composition
    /// from the history): one ⌘Z brings this one back, and it goes to the history.
    func replace(_ swatches: [Swatch], marks: [String: CGPoint] = [:], image: PaletteImage? = nil, savedName: String? = nil) {
        record()
        archiveCurrent()
        var next = doc
        next.palette = Array(swatches.prefix(Self.paletteSizes.upperBound))
        next.marks = marks
        next.savedName = savedName
        next.savedColors = savedName == nil ? nil : next.palette.map(\.color.hex)
        next.select(next.palette.first?.id)
        doc = next
        self.image = image
        showingImage = true
        open(.palette)
    }

    /// A composition of the history comes back.
    func restoreRecent(_ index: Int) {
        guard recent.indices.contains(index) else { return }
        replace(recent[index].map { Swatch($0.color, locked: $0.locked) })
    }

    /// ⌘V: one code (at the end on the palette's page, the chosen color elsewhere), or a list of two
    /// to eight codes (they replace the palette).
    func paste(text: String) {
        if let color = RGBColor(parsing: text) {
            if page == .palette {
                guard append(color) else { return }
            } else {
                setColor(color)
            }
            remember(color)
        } else if let list = Self.parsePalette(text) {
            replacing("The \(list.count) colors pasted") { [self] in
                replace(list.map { Swatch($0) })
                notify("Pasted \(list.count) colors · ⌘Z to undo")
            }
        } else {
            NSSound.beep()
            notify("Paste HEX, RGB or an image")
        }
    }

    /// Two to eight codes, separated by spaces, commas or semicolons.
    static func parsePalette(_ text: String) -> [RGBColor]? {
        let parts = text.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == ";" })
        guard (2...paletteSizes.upperBound).contains(parts.count) else { return nil }
        let colors = parts.compactMap { RGBColor(parsing: String($0)) }
        return colors.count == parts.count ? colors : nil
    }

    // MARK: Image

    /// Open Image…: a picture's main colors make the palette.
    func openImage() {
        guard let window else { return }
        Task {
            switch await ImageFile.choose(for: window, prompt: "Take Its Colors") {
            case .image(let image): take(NSImage(cgImage: image, size: .zero))
            case .unreadable: notify("macOS can't read this image")
            case nil: break
            }
        }
    }

    /// An image dropped on the window, a file or a picture (`ImageFile`, as Open Image…).
    func receive(_ providers: [NSItemProvider]) -> Bool {
        ImageFile.receive(providers) { [weak self] picked in
            switch picked {
            case .image(let image): self?.take(NSImage(cgImage: image, size: .zero))
            case .unreadable: self?.notify("macOS can't read this image")
            }
        }
    }

    /// Its five main colors, the image above them with a mark where each was found.
    func take(_ picture: NSImage) {
        guard let sample = PaletteImage(picture) else {
            NSSound.beep()
            return notify("macOS can't read this image")
        }
        let found = sample.mainColors(5)
        guard !found.isEmpty else { return notify("No visible colors found") }
        let swatches = found.map { Swatch($0.color) }
        replacing("The image's colors") { [self] in
            replace(swatches, marks: Dictionary(uniqueKeysWithValues: zip(swatches.map(\.id), found.map(\.point))), image: sample)
        }
    }

    /// A mark dragged on the image: its block takes the color under it as it goes (one ⌘Z for the drag).
    func moveMark(_ id: String, to point: CGPoint, starting: Bool) {
        guard let image else { return }
        if starting { record() }
        let clamped = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
        doc.paint(image.color(at: clamped), id: id)
        doc.marks[id] = clamped
        doc.select(id)
    }

    /// A click in the image, beside the marks: that color, as a new block, with its mark.
    func addFromImage(_ point: CGPoint) {
        guard let image else { return }
        guard append(image.color(at: point)), let id = doc.selected else { return }
        doc.marks[id] = point
    }

    /// The image closes; its colors stay.
    func closeImage() { showingImage = false }

    // MARK: Copy

    func paletteText(_ format: PaletteFormat) -> String {
        let colors = palette.map(\.color)
        switch format {
        case .css:
            // CSS needs the #, whatever the HEX style (lower case is kept).
            let lines = colors.enumerated().map {
                "  --color-\($0.offset + 1): \(hexStyle == .lower ? $0.element.hex.lowercased() : $0.element.hex);"
            }
            return ([":root {"] + lines + ["}"]).joined(separator: "\n")
        case .hex:
            return colors.map { text(.hex, $0) }.joined(separator: "\n")
        case .rgb:
            return colors.map { text(.rgb, $0) }.joined(separator: "\n")
        }
    }

    func copyPalette() {
        guard !palette.isEmpty else { return }
        copyToClipboard(paletteText(paletteFormat))
        flashCopied("palette")
    }

    // MARK: Saved palettes (macOS's color lists)

    /// ~/Library/Colors, where macOS keeps the color lists of its Colors panel. Tests point it elsewhere.
    nonisolated(unsafe) static var colorLists = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Colors")

    func refreshSavedPalettes() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.colorLists, includingPropertiesForKeys: nil)) ?? []
        savedPalettes = files.filter { $0.pathExtension == "clr" }.map { $0.deletingPathExtension().lastPathComponent }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Colors on show that no saved palette keeps as they are.
    var isUnsaved: Bool {
        !palette.isEmpty && palette.map(\.color.hex) != (doc.savedColors ?? [])
    }

    /// Before something takes the palette's place (New Palette, a saved palette, an image, a list
    /// pasted): a word first if its colors aren't saved. Generate and the history of compositions
    /// don't ask: they keep the palette they replace.
    func replacing(_ what: String, then go: @escaping () -> Void) {
        guard isUnsaved, live, let window else { return go() }
        let alert = NSAlert()
        alert.messageText = "Replace the palette?"
        alert.informativeText = "Its \(palette.count) colors aren't saved. \(what) takes their place."
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { answer in
            guard answer == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated { go() }
        }
    }

    /// New Palette: empty, no saved palette on show.
    func newPalette() {
        replacing("An empty palette") { [self] in
            replace([])
        }
    }

    /// A saved palette's file in the color lists.
    func savedFile(_ name: String) -> URL { Self.colorLists.appending(path: name + ".clr") }

    /// Writes the palette as a color list, each color named by its code; it becomes the one on show.
    func savePalette(named name: String) throws {
        let list = NSColorList(name: name)
        var used = Set<String>()
        for swatch in palette {
            var key = swatch.color.hex
            var n = 2
            while used.contains(key) { key = "\(swatch.color.hex) (\(n))"; n += 1 }
            used.insert(key)
            list.setColor(swatch.color.nsColor, forKey: key)
        }
        try FileManager.default.createDirectory(at: Self.colorLists, withIntermediateDirectories: true)
        try list.write(to: savedFile(name))
        doc.savedName = name
        doc.savedColors = palette.map(\.color.hex)
        refreshSavedPalettes()
    }

    /// A saved palette takes the place of this one. Past eight colors, the first eight.
    func loadPalette(named name: String) {
        guard name != doc.savedName || isUnsaved else { return }
        guard let list = NSColorList(name: name, fromFile: savedFile(name).path) else { return NSSound.beep() }
        let colors = list.allKeys.compactMap { list.color(withKey: $0) }.map(RGBColor.init)
        let whole = colors.count <= Self.paletteSizes.upperBound
        replacing("“\(name)”") { [self] in
            // Past eight colors, its first eight, as a copy: Save never writes them over the whole list.
            replace(colors.map { Swatch($0) }, savedName: whole ? name : nil)
            if !whole { notify("Its first 8 colors, as a copy") }
        }
    }

    /// Save: the saved palette on show is updated; a palette never saved asks its name.
    func save() {
        guard let name = doc.savedName else { return askToSavePalette() }
        do { try savePalette(named: name) } catch { notify("The palette couldn't be saved") }
    }

    /// Save As…: a name, then a new saved palette.
    func askToSavePalette() {
        let suggested = doc.savedName.map { "\($0) copy" } ?? "Palette \(savedPalettes.count + 1)"
        askName("Save Palette", detail: "It goes into macOS's color lists: the Colors panel of Pages, Keynote or TextEdit shows it too.",
                button: "Save", name: suggested) { [self] name in
            do { try savePalette(named: name) } catch { notify("The palette couldn't be saved") }
        }
    }

    /// Rename…: the saved palette on show, under another name.
    func renamePalette() {
        guard let old = doc.savedName else { return }
        askName("Rename “\(old)”", detail: "", button: "Rename", name: old) { [self] name in
            guard name != old else { return }
            do { try renameSavedPalette(to: name) } catch { notify("The palette couldn't be renamed") }
        }
    }

    /// The saved palette on show, under `name`; a palette already under that name is replaced (the
    /// sheet asked first).
    func renameSavedPalette(to name: String) throws {
        guard let old = doc.savedName else { return }
        let target = savedFile(name)
        if FileManager.default.fileExists(atPath: target.path) {
            _ = try FileManager.default.replaceItemAt(target, withItemAt: savedFile(old))
        } else {
            try FileManager.default.moveItem(at: savedFile(old), to: target)
        }
        record()
        doc.savedName = name
        refreshSavedPalettes()
    }

    /// Delete…: the saved palette on show goes to the Trash; its colors stay, unsaved.
    func deletePalette() {
        guard let name = doc.savedName, let window else { return }
        let alert = NSAlert()
        alert.messageText = "Delete “\(name)”?"
        alert.informativeText = "It goes to the Trash. Its colors stay in the window."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [self] answer in
            guard answer == .alertFirstButtonReturn else { return }
            MainActor.assumeIsolated {
                try? FileManager.default.trashItem(at: savedFile(name), resultingItemURL: nil)
                record()
                doc.savedName = nil
                doc.savedColors = nil
                refreshSavedPalettes()
            }
        }
    }

    /// A name asked in a sheet; a name already taken asks before replacing that palette.
    private func askName(_ title: String, detail: String, button: String, name: String, then done: @escaping (String) -> Void) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Palette name"
        field.stringValue = name
        alert.accessoryView = field
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [self] answer in
            let typed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard answer == .alertFirstButtonReturn, !typed.isEmpty, !typed.contains("/") else { return }
            MainActor.assumeIsolated {
                guard savedPalettes.contains(typed), typed != doc.savedName else { return done(typed) }
                let again = NSAlert()
                again.messageText = "Replace “\(typed)”?"
                again.informativeText = "A saved palette already has this name."
                again.addButton(withTitle: "Replace")
                again.addButton(withTitle: "Cancel")
                again.beginSheetModal(for: window) { answer in
                    guard answer == .alertFirstButtonReturn else { return }
                    MainActor.assumeIsolated { done(typed) }
                }
            }
        }
    }

    func showColorLists() {
        try? FileManager.default.createDirectory(at: Self.colorLists, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.colorLists)
    }
}
