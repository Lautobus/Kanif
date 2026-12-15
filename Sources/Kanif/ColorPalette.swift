import AppKit
import SwiftUI
import UniformTypeIdentifiers

// The Color Picker's palette: 2 to 8 colors, each one lockable. Made by hand (picks, Add to
// Palette, a block's shades), by Generate, from an image, or from a palette kept in macOS's color
// lists (~/Library/Colors), which the Colors panel of Pages, Keynote or TextEdit shows too.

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

/// What a text pair is judged for, in words, with what each needs (WCAG: large text AA, AA, AAA).
enum ReadingUse: CaseIterable, Identifiable {
    case titles, body, small

    var id: Self { self }

    var name: String {
        switch self {
        case .titles: "Large titles"
        case .body: "Body text"
        case .small: "Small print"
        }
    }

    var detail: String {
        switch self {
        case .titles: "24 pt and up, or 19 pt bold"
        case .body: "Paragraphs, labels, buttons"
        case .small: "Captions, legal text"
        }
    }

    var needs: Double {
        switch self {
        case .titles: 3
        case .body: 4.5
        case .small: 7
        }
    }

    var needsText: String { self == .body ? "4.5:1" : "\(Int(needs)):1" }
}

extension RGBColor {
    /// From a hue in degrees, saturation and lightness (0…1): HSL, as CSS writes it.
    init(hue: Double, saturation s: Double, lightness l: Double) {
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let a = s * min(l, 1 - l)
        func channel(_ n: Double) -> Double {
            let k = (n + h / 30).truncatingRemainder(dividingBy: 12)
            return l - a * max(-1, min(k - 3, 9 - k, 1))
        }
        self.init(r: channel(0), g: channel(8), b: channel(4))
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

enum PaletteMaker {
    /// Where the colors go around the base hue, one set per round: three accents each time.
    private static let moods: [[Double]] = [[35, 160, -20], [14, 45, 165], [-35, 170, 115], [135, -80, 35], [0, 30, 65], [195, 80, -25]]

    /// `count` colors that go together: the ones kept stay at their place, the others are made
    /// around them (or around `base` when nothing is kept). By place: three accents, a dark, a
    /// light, then three more accents, so a palette of five has a text and a background color.
    static func colors(count: Int, keeping kept: [Int: RGBColor], around base: RGBColor, round: Int) -> [RGBColor] {
        let seeds = kept.keys.sorted().compactMap { kept[$0] }
        let start = seeds.first ?? base
        let hues = seeds.filter { $0.hsl.s > 0.08 }.map(\.hsl.h)
        let hue = start.hsl.h + (seeds.isEmpty ? 137.5 * Double(round) : 0)
        let turn = moods[(max(round, 1) - 1) % moods.count]
        func far(_ angle: Double) -> Double {
            hues.map { abs((angle - $0 + 900).truncatingRemainder(dividingBy: 360) - 180) }.min() ?? 180
        }
        var angles = turn.map { hue + $0 + .random(in: -9...9) }
        if hues.count > 1 {
            for i in angles.indices {
                let pool = [angles[i], angles[i] + 55, angles[i] - 55, angles[i] + 125]
                angles[i] = pool.first { far($0) > 34 } ?? pool.max { far($0) < far($1) } ?? angles[i]
            }
        }
        let accents = angles.map { RGBColor(hue: $0, saturation: .random(in: 0.52...0.84), lightness: .random(in: 0.5...0.68)) }
        let dark = RGBColor(hue: hue + .random(in: -20...25), saturation: .random(in: 0.28...0.65), lightness: .random(in: 0.12...0.22))
        let light = RGBColor(hue: (hues.count > 1 ? hues[1] : hue + turn[1]) + .random(in: -15...15),
                             saturation: .random(in: 0.32...0.72), lightness: .random(in: 0.91...0.97))
        let more = angles.map { RGBColor(hue: $0 + 180, saturation: .random(in: 0.4...0.7), lightness: .random(in: 0.36...0.55)) }
        let places = accents + [dark, light] + more
        return (0..<count).map { kept[$0] ?? places[$0 % places.count] }
    }
}

// MARK: - Image

/// The image a palette was taken from: its picture, its pixels to sample, and where each color was found.
struct PaletteImage {
    let image: NSImage
    let width: Int
    let height: Int
    /// RGBA, the top row first.
    private let pixels: [UInt8]
    /// A swatch's id → where its color was found, 0…1 from the top left.
    var marks: [String: CGPoint] = [:]

    /// The image drawn at most 640 pixels wide; nil when macOS can't read it.
    init?(_ image: NSImage) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil), cg.width > 0, cg.height > 0 else { return nil }
        let scale = min(1, 640 / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * scale)), h = max(1, Int(Double(cg.height) * scale))
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let context = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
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
                guard pixels[i + 3] > 150 else { continue }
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
    static let paletteSizes = 2...8
    static let startingPalette = ["#5B9AF9", "#F7BF53", "#EE593F", "#162D53", "#FFF4DE"]

    var canAddSwatch: Bool { palette.count < Self.paletteSizes.upperBound }

    func swatch(_ id: String) -> Swatch? { palette.first { $0.id == id } }

    /// A block clicked: its color is the one on show, in Color and as Contrast's text.
    func show(_ id: String) {
        guard let swatch = swatch(id), swatch.color != color || swatch.color != source else { return }
        look(at: swatch.color)
    }

    func toggleLock(_ id: String) {
        guard let index = palette.firstIndex(where: { $0.id == id }) else { return }
        record()
        palette[index].locked.toggle()
    }

    /// ⊖, Delete or Remove: never fewer than two.
    func removeSwatches(_ ids: Set<String>) {
        let gone = palette.filter { ids.contains($0.id) }.map(\.id)
        guard !gone.isEmpty else { return }
        guard palette.count - gone.count >= Self.paletteSizes.lowerBound else {
            NSSound.beep()
            return
        }
        record()
        palette.removeAll { gone.contains($0.id) }
        checked.subtract(gone)
        for id in gone { sample?.marks[id] = nil }
    }

    /// + : a color that goes with the others, at the end, checked.
    func addSwatch() {
        guard canAddSwatch else { return }
        generation += 1
        let kept = Dictionary(uniqueKeysWithValues: palette.enumerated().map { ($0.offset, $0.element.color) })
        let made = PaletteMaker.colors(count: palette.count + 1, keeping: kept, around: color, round: generation)
        append(made[palette.count])
    }

    /// Add to Palette, from Color: the color on show, at the end.
    func addToPalette(_ color: RGBColor) {
        guard canAddSwatch else { return }
        append(color)
    }

    private func append(_ color: RGBColor) {
        record()
        let swatch = Swatch(color)
        palette.append(swatch)
        checked = [swatch.id]
    }

    /// Blocks dragged elsewhere together, or moved by VoiceOver: `index` among the others.
    func placeSwatches(_ ids: [String], at index: Int) {
        let moved = ids.compactMap(swatch)
        let rest = palette.filter { !ids.contains($0.id) }
        let at = min(max(index, 0), rest.count)
        let order = Array(rest[..<at]) + moved + Array(rest[at...])
        guard order.map(\.id) != palette.map(\.id) else { return }
        record()
        palette = order
    }

    /// A shade clicked, a point of the image, a pick: the block takes that color, and shows it.
    func setSwatch(_ id: String, to color: RGBColor) {
        guard let index = palette.firstIndex(where: { $0.id == id }) else { return }
        record()
        palette[index].color = color
        look(at: color, recording: false)
    }

    /// Generate, or the space bar: new colors for the blocks that aren't locked.
    func generate() {
        guard palette.contains(where: { !$0.locked }) else {
            NSSound.beep()
            return
        }
        record()
        generation += 1
        let kept = Dictionary(uniqueKeysWithValues: palette.enumerated().filter(\.element.locked).map { ($0.offset, $0.element.color) })
        let made = PaletteMaker.colors(count: palette.count, keeping: kept, around: color, round: generation)
        for index in palette.indices where !palette[index].locked { palette[index].color = made[index] }
        sample = nil // its marks would point at colors that are gone
    }

    /// A pick on the Palette tab: into the block checked first, else a new block (else the last one).
    func putPicked(_ picked: RGBColor) {
        if let id = palette.first(where: { checked.contains($0.id) })?.id {
            setSwatch(id, to: picked)
        } else if canAddSwatch {
            append(picked)
            look(at: picked, recording: false)
        } else if let last = palette.last {
            checked = [last.id]
            setSwatch(last.id, to: picked)
        }
    }

    // MARK: Image

    /// Image…: a picture's main colors make the palette.
    func openImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.prompt = "Take Its Colors"
        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] answer in
            guard answer == .OK, let url = panel.url, let image = NSImage(contentsOf: url) else { return }
            MainActor.assumeIsolated { _ = self?.take(image) }
        }
    }

    /// An image dropped on the window, a file or a picture.
    func receive(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.canLoadObject(ofClass: NSURL.self) {
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                guard let url = object as? URL, let image = NSImage(contentsOf: url) else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { _ = self.take(image) } }
            }
            return true
        }
        if provider.canLoadObject(ofClass: NSImage.self) {
            _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                guard let image = object as? NSImage else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { _ = self.take(image) } }
            }
            return true
        }
        return false
    }

    /// Its five main colors, unlocked, the image above them with a mark where each was found.
    @discardableResult
    func take(_ image: NSImage) -> Bool {
        guard var taken = PaletteImage(image) else {
            NSSound.beep()
            ToastHUD.shared.show("macOS can't read this image", symbol: "exclamationmark.circle")
            return false
        }
        let found = taken.mainColors(5)
        guard found.count >= Self.paletteSizes.lowerBound else { return false }
        record()
        let swatches = found.map { Swatch($0.color) }
        taken.marks = Dictionary(uniqueKeysWithValues: zip(swatches.map(\.id), found.map(\.point)))
        palette = swatches
        sample = taken
        checked = [swatches[0].id]
        tab = .palette
        look(at: swatches[0].color, recording: false)
        return true
    }

    /// A click in the image: the color under it for the block checked first.
    func pickInImage(_ point: CGPoint) {
        guard var taken = sample, let id = palette.first(where: { checked.contains($0.id) })?.id ?? palette.first?.id else { return }
        let picked = taken.color(at: point)
        checked.insert(id)
        setSwatch(id, to: picked)
        taken.marks[id] = point
        sample = taken
    }

    func closeImage() { sample = nil }

    // MARK: Copy

    func paletteText(_ format: PaletteFormat) -> String {
        let colors = palette.map(\.color)
        switch format {
        case .css:
            let lines = colors.enumerated().map { "  --color-\($0.offset + 1): \(text(.hex, $0.element));" }
            return ([":root {"] + lines + ["}"]).joined(separator: "\n")
        case .hex:
            return colors.map { text(.hex, $0) }.joined(separator: "\n")
        case .rgb:
            return colors.map { text(.rgb, $0) }.joined(separator: "\n")
        }
    }

    func copyPalette() {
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

    /// Writes the palette as a color list, each color named by its code.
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
        try list.write(to: Self.colorLists.appending(path: name + ".clr"))
        refreshSavedPalettes()
    }

    /// A saved palette takes the place of this one (⌘Z brings this one back). Past eight colors, the first eight.
    func loadPalette(named name: String) {
        let file = Self.colorLists.appending(path: name + ".clr").path
        guard let list = NSColorList(name: name, fromFile: file) else {
            NSSound.beep()
            return
        }
        var colors = list.allKeys.compactMap { list.color(withKey: $0) }.map(RGBColor.init).prefix(Self.paletteSizes.upperBound).map { $0 }
        if colors.count < Self.paletteSizes.lowerBound {
            colors += PaletteMaker.colors(count: 2, keeping: Dictionary(uniqueKeysWithValues: colors.enumerated().map { ($0.offset, $0.element) }),
                                          around: color, round: generation + 1).dropFirst(colors.count)
        }
        record()
        palette = colors.map { Swatch($0) }
        sample = nil
        checked = palette.first.map { [$0.id] } ?? []
        if let first = palette.first { look(at: first.color, recording: false) }
    }

    /// Save…: a name, then the palette goes into macOS's color lists.
    func askToSavePalette() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Save Palette"
        alert.informativeText = "It goes into macOS's color lists: the Colors panel of Pages, Keynote or TextEdit shows it too."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Palette name"
        field.stringValue = "Palette \(savedPalettes.count + 1)"
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] answer in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard answer == .alertFirstButtonReturn, !name.isEmpty, !name.contains("/") else { return }
            MainActor.assumeIsolated {
                do { try self?.savePalette(named: name) } catch {
                    ToastHUD.shared.show("The palette couldn't be saved", symbol: "exclamationmark.circle")
                }
            }
        }
    }

    func showColorLists() {
        try? FileManager.default.createDirectory(at: Self.colorLists, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.colorLists)
    }
}
