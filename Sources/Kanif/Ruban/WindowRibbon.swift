// From Ruban 0.6.1 (Lautobus's scrolling capture app). Kanif's change: the size limit (`Ribbon.budget`). See
// ScrollCapture.swift.
import Foundation

extension Raster {
    func columns(_ part: Range<Int>) -> Raster {
        if part.count == w { return self }
        var copy = Data(count: part.count * h * 4)
        copy.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                for y in 0..<h {
                    memcpy(dst.baseAddress! + y * part.count * 4, src.baseAddress! + (y * w + part.lowerBound) * 4, part.count * 4)
                }
            }
        }
        return Raster(w: part.count, h: h, data: copy)
    }
}

@inline(__always) private func contrast(_ a: UInt32, _ b: UInt32) -> Int {
    if a == b { return 0 }
    let blue = abs(Int(a & 255) - Int(b & 255))
    let green = abs(Int((a >> 8) & 255) - Int((b >> 8) & 255))
    let red = abs(Int((a >> 16) & 255) - Int((b >> 16) & 255))
    return max(blue, green, red)
}

/// Panels side by side: separators seen over most of the useful height, found in the picture itself, with no
/// position known in advance for any site.
struct ColumnLayout {
    /// The Accessibility frames are shares of the whole window; the cut stays on the pixels when the separator
    /// is a few points wide.
    static func ranges(_ f: Raster, native: [CGRect] = []) -> [Range<Int>] {
        let w = f.w
        let h = f.h
        let minimum = max(100, w * 13 / 100)
        let edgeMinimum = max(90, w / 20)
        guard w > 2 * edgeMinimum else { return [0..<w] }
        var edges = [Int](repeating: 0, count: w)
        var samples = 0
        f.data.withUnsafeBytes { bytes in
            let p = bytes.bindMemory(to: UInt32.self)
            for y in stride(from: h * 33 / 100, to: h * 82 / 100, by: max(1, h / 100)) {
                samples += 1
                for x in edgeMinimum..<(w - edgeMinimum) {
                    let i = y * w + x
                    if contrast(p[i - 1], p[i]) >= 12 { edges[x] += 1 }
                }
            }
        }
        var candidates = [Int]()
        var x = edgeMinimum
        while x < w - edgeMinimum {
            if edges[x] * 100 >= samples * 84 {
                var last = x
                for t in x..<min(w, x + max(8, w / 100)) where edges[t] * 100 >= samples * 84 { last = t }
                candidates.append((x + last) / 2)
                x = last
            }
            x += 1
        }
        var splits = [0]
        if native.count >= 2 {
            for (prev, next) in zip(native, native.dropFirst()) {
                let expected = Int(((prev.maxX + next.minX) * CGFloat(w) * 0.5).rounded())
                let best = candidates.min { abs($0 - expected) < abs($1 - expected) }
                let edge = best.flatMap { abs($0 - expected) <= 14 ? $0 : nil } ?? expected
                guard edge - splits.last! >= 80, edge <= w - 80 else { return ranges(f) }
                splits.append(edge)
            }
        } else {
            for edge in candidates {
                let nearBorder = edge < minimum || edge > w - minimum
                // A side rail can be very narrow; an editor's gutter of line numbers isn't one more column that
                // scrolls.
                if nearBorder && edges[edge] * 100 < samples * 95 { continue }
                if edge - splits.last! >= (splits.count == 1 ? edgeMinimum : minimum) { splits.append(edge) }
            }
        }
        guard splits.count <= 6 else { return [0..<w] }
        splits.append(w)
        return zip(splits, splits.dropFirst()).map { $0..<$1 }
    }
}

/// Where the content moves in the pictures: a pixel must both change at its place and match the place shifted
/// by the move. Minimaps, toolbars and scroll bars move their own way.
final class MotionMap {
    var left = Int.max, right = 0, bottom = 0, top = Int.max
    private var fixedCut: Int?
    private var rows = [Int]()
    private var coverage = [Int]()
    var valid: Bool { right > left && bottom > top }
    func inspect(_ old: Raster, _ new: Raster, _ d: Int) {
        let w = old.w
        let h = old.h
        if rows.isEmpty {
            rows = [Int](repeating: 0, count: h)
            coverage = [Int](repeating: 0, count: w)
        }
        let step = max(2, w / 160)
        old.data.withUnsafeBytes { bytes in
            let a = bytes.bindMemory(to: UInt32.self)
            new.data.withUnsafeBytes { bytes in
                let b = bytes.bindMemory(to: UInt32.self)
                for y in d..<h {
                    if y < h * 86 / 100 && y % 3 != 0 { continue }
                    let start = y * w
                    var votes = 0
                    var lo = w
                    var hi = 0
                    for x in stride(from: 0, to: w, by: step) {
                        let i = start + x
                        let j = i - d * w
                        if a[i] == b[i] || contrast(a[i], b[i]) < 10 || contrast(a[i], b[j]) > 7 { continue }
                        // A digit changing over a fixed background doesn't confirm a move.
                        if y > h * 82 / 100 && contrast(a[j], b[j]) < 9 { continue }
                        votes += 1
                        if y < h * 94 / 100 && y - d > h / 8 && x < w - 8 {
                            if y + 2 < h && contrast(a[i], a[i + 2 * w]) > 15 && contrast(a[i + 2 * w], b[j + 2 * w]) < 9 {
                                coverage[x] += 1
                                if coverage[x] < 4 { continue }
                                lo = min(lo, x)
                                hi = max(hi, x + 1)
                            }
                        }
                    }
                    if votes >= max(4, w / (step * 20)) {
                        rows[y] += 1
                        if votes > w / (step * 4) || rows[y] > 1 {
                            bottom = max(bottom, y + 1)
                            top = min(top, y - d)
                        }
                    }
                    if lo < hi {
                        left = min(left, lo)
                        right = max(right, hi)
                    }
                }
            }
        }
        if fixedCut == nil && d >= 4 {
            fixedCut = safeCut(old, new, d)
        }
    }

    /// The seam, in a band that really overlaps: a fixed box differs once shifted, even when it's the same on
    /// screen.
    private func safeCut(_ old: Raster, _ new: Raster, _ d: Int) -> Int {
        let w = old.w
        let h = old.h
        let band = max(10, h / 13)
        var penalty = [Int](repeating: 0, count: h)
        old.data.withUnsafeBytes { bytes in
            let a = bytes.bindMemory(to: UInt32.self)
            new.data.withUnsafeBytes { bytes in
                let b = bytes.bindMemory(to: UInt32.self)
                for y in d..<h {
                    for x in stride(from: 3, to: w - 3, by: max(3, w / 160)) {
                        if contrast(a[y * w + x], b[(y - d) * w + x]) > 15 {
                            penalty[y - d / 2] += 1
                        }
                    }
                }
            }
        }
        var best = h / 2
        var score = Int.max
        for y in stride(from: h * 36 / 100, through: h * 70 / 100, by: 4) where y > d / 2 + band && y + band + d / 2 < h {
            let cost = penalty[(y - band)..<(y + band)].reduce(0, +) * 4 + abs(y - h / 2)
            if cost < score {
                score = cost
                best = y
            }
        }
        return best
    }
    func cut(_ h: Int) -> Int { fixedCut ?? h / 2 }

    private var core: Range<Int> {
        let minimum = max(4, (coverage.max() ?? 0) / 150)
        guard let lo = coverage.firstIndex(where: { $0 >= minimum }), let hi = coverage.lastIndex(where: { $0 >= minimum }), hi > lo else {
            return left..<right
        }
        return lo..<(hi + 1)
    }
    func idle(_ old: Raster, _ new: Raster) -> Bool {
        guard valid else { return false }
        let w = old.w
        let h = old.h
        let central = core
        let from = max(0, central.lowerBound - 6)
        let to = min(w, central.upperBound + 6)
        var changed = 0
        return old.data.withUnsafeBytes { bytes in
            let a = bytes.bindMemory(to: UInt32.self)
            return new.data.withUnsafeBytes { bytes in
                let b = bytes.bindMemory(to: UInt32.self)
                for y in stride(from: h * 30 / 100, to: h * 83 / 100, by: 3) {
                    for x in stride(from: from, to: to, by: 4) {
                        let i = y * w + x
                        if contrast(a[i], b[i]) > 16 {
                            changed += 1
                            if changed > max(10, (to - from) * h / 18000) { return false }
                        }
                    }
                }
                return true
            }
        }
    }
    func moving(_ w: Int) -> Range<Int> {
        guard valid else { return 0..<w }
        let pad = max(16, w / 42)
        let l = left < w / 20 ? 0 : max(0, left - pad)
        let last = core.upperBound
        var r = right > w * 96 / 100 ? w : min(w, right + pad)
        if right - last > w / 5, right > w * 4 / 5, let weak = coverage.indices.first(where: { $0 > last + w / 10 && coverage[$0] >= 4 }) {
            r = max(last + pad, weak - pad / 2)
        }
        return l..<r
    }
    func footer(_ h: Int) -> Int? {
        guard bottom >= h / 2 else { return nil }
        return bottom > h - 6 ? h : bottom
    }
}

final class WindowRibbon {
    var nativeAreas = [CGRect]()
    private(set) var slices = [Range<Int>]()
    private(set) var tracks = [Ribbon]()
    private var original: Raster?
    private var latest: Raster?
    var focus = 0.5
    private(set) var lastDelta = 0
    private(set) var failures = 0
    private(set) var limit = false
    var width: Int { original?.w ?? 0 }
    var maximum: Int { tracks.map(\.maximum).max() ?? 0 }
    var height: Int { (original?.h ?? 0) + maximum }
    var backtrack: Int { tracks.indices.contains(active) ? tracks[active].backtrack : 0 }
    var active: Int { slices.firstIndex { $0.contains(Int(focus * Double(width))) } ?? 0 }
    var centers: [Double] { slices.map { Double($0.lowerBound + $0.upperBound) / Double(2 * width) } }
    var offsets: [Int] { tracks.map(\.maximum) }
    var footers: [Int] { tracks.map { $0.motion?.footer(original?.h ?? 1) ?? -1 } }
    var bounds: [String] { tracks.map { String(describing: $0.motion!.moving($0.width)) } }

    private func changed(_ previous: Raster, _ now: Raster, _ band: Range<Int>) -> Bool {
        let w = now.w
        let h = now.h
        return previous.data.withUnsafeBytes { bytes in
            let a = bytes.bindMemory(to: UInt32.self)
            return now.data.withUnsafeBytes { bytes in
                let b = bytes.bindMemory(to: UInt32.self)
                var n = 0
                for y in stride(from: h / 4, to: h * 84 / 100, by: 8) {
                    for x in stride(from: band.lowerBound, to: band.upperBound, by: 8) {
                        let j = y * w + x
                        if contrast(a[j], b[j]) > 12 {
                            n += 1
                            if n > 6 { return true }
                        }
                    }
                }
                return false
            }
        }
    }

    @discardableResult
    func take(_ f: Raster) -> Ribbon.Result {
        if let original {
            guard f.w == original.w, f.h == original.h else { return .resized }
        } else {
            original = f
            slices = ColumnLayout.ranges(f, native: nativeAreas)
            tracks = slices.map { _ in Ribbon(window: true) }
        }
        let last = latest
        latest = f
        var state = Ribbon.Result.steady
        lastDelta = 0
        let current = active
        for (i, part) in slices.enumerated() {
            let t = tracks[i]
            if i != current, let last, !changed(last, f, part) { continue }
            let result = t.take(f.columns(part))
            if i == current {
                state = result
                failures = t.failures
                if result == .advance || result == .returning { lastDelta = t.lastDelta }
            }
            if t.limit { limit = true }
        }
        if height > Ribbon.budget / max(4, width * 4) { limit = true }
        return state
    }

    /// A horizontal line the same at the start and at the end, over almost the whole width: a shared footer (a
    /// counter inside it may change).
    private func sharedFooter(_ first: Raster, _ last: Raster, _ estimate: Int, _ part: Range<Int>) -> Int? {
        let w = first.w
        let h = first.h
        let pitch = max(1, part.count / 160)
        guard h > 10, estimate >= h / 2 else { return nil }
        return first.data.withUnsafeBytes { bytes in
            let a = bytes.bindMemory(to: UInt32.self)
            return last.data.withUnsafeBytes { bytes in
                let b = bytes.bindMemory(to: UInt32.self)
                var nearest: Int?
                for y in max(h * 2 / 3, estimate - h / 10)..<min(h, estimate + h / 12) {
                    var n = 0
                    for x in stride(from: part.lowerBound, to: part.upperBound, by: pitch) {
                        let j = y * w + x
                        if contrast(a[j], b[j]) < 8 && contrast(a[j], a[j - w]) > 14 && contrast(b[j], b[j - w]) > 14 { n += 1 }
                    }
                    if n * pitch * 10 > part.count * 7, nearest == nil || abs(y - estimate) < abs(nearest! - estimate) { nearest = y }
                }
                return nearest
            }
        }
    }

    /// The tall picture: one shared footer, from the last picture; in each column, the last colour above the
    /// footer carried down, without blending.
    func composed() -> Raster? {
        guard let first = original, let end = latest else { return nil }
        if maximum == 0 { return first }
        let h = first.h
        let w = first.w
        let total = height
        let common = footers.filter { $0 > 0 }.sorted()
        let fallback = common.isEmpty ? h : common[(common.count - 1) / 2]
        let shared = sharedFooter(first, end, fallback, 0..<w)
        var out = Data(count: w * total * 4)
        out.withUnsafeMutableBytes { dest in
            first.data.withUnsafeBytes { src in
                end.data.withUnsafeBytes { last in
                    for (i, part) in slices.enumerated() {
                        let t = tracks[i]
                        guard let image = t.composed() else { continue }
                        let guided = nativeAreas.count == slices.count && nativeAreas.count > 1
                        let local = sharedFooter(first, end, shared ?? fallback, part)
                        // A file browser's footer doesn't always cross the tree; a panel may take the whole height.
                        let nativeEnd = guided ? min(h, max(h / 2, Int((nativeAreas[i].maxY * CGFloat(h)).rounded()))) : nil
                        let atEdge = part.lowerBound == 0 || part.upperBound == w
                        let rail = atEdge && part.count < w / 4 && slices.count > 1
                        let ownFooter = nativeEnd ?? (rail ? h : (t.motion?.footer(h) ?? fallback))
                        let footer = local ?? (rail || guided ? ownFooter : shared ?? ownFooter)
                        let x0 = part.lowerBound
                        let span = (guided || rail) ? 0..<part.count : t.motion!.moving(part.count)
                        let split = total - (h - footer)
                        image.data.withUnsafeBytes { timeline in
                            func paste(_ x: Range<Int>, _ scroll: Bool) {
                                guard !x.isEmpty else { return }
                                let length = x.count * 4
                                let count = footer + (scroll ? t.maximum : 0)
                                let stride = scroll ? part.count : w
                                let input = scroll ? timeline.baseAddress! + 4 * x.lowerBound : src.baseAddress! + 4 * (x0 + x.lowerBound)
                                let output = dest.baseAddress! + 4 * (x0 + x.lowerBound)
                                if !scroll && t.maximum > 0 {
                                    // Controls pinned at the bottom of side panels are kept.
                                    let anchor = min(footer, h * 76 / 100)
                                    var quiet = anchor
                                    var lowest = Int.max
                                    let a = src.bindMemory(to: UInt32.self)
                                    for y in max(1, anchor - h / 10)..<min(footer, anchor + h / 12) {
                                        var score = abs(y - anchor)
                                        for q in Swift.stride(from: x.lowerBound, to: x.upperBound, by: 3) {
                                            let j = y * w + x0 + q
                                            score += contrast(a[j], a[j - w]) + contrast(a[j], a[j + 1])
                                        }
                                        if score < lowest {
                                            lowest = score
                                            quiet = y
                                        }
                                    }
                                    for y in 0..<split {
                                        let row = y < quiet ? y : max(quiet, y - (total - h))
                                        memcpy(output + y * w * 4, input + row * stride * 4, length)
                                    }
                                } else {
                                    for y in 0..<split {
                                        memcpy(output + y * w * 4, input + min(y, count - 1) * stride * 4, length)
                                    }
                                }
                            }
                            paste(0..<span.lowerBound, false)
                            paste(span, true)
                            paste(span.upperBound..<part.count, false)
                        }
                        for y in footer..<h {
                            memcpy(dest.baseAddress! + ((total - h + y) * w + x0) * 4, last.baseAddress! + (y * w + x0) * 4, part.count * 4)
                        }
                        if t.maximum > 0 {
                            ScrollIndicator.reconcile(
                                dest, with: last, width: w, height: h, total: h + t.maximum, part: part, footer: footer)
                        }
                        if footer == h && t.maximum < maximum && atEdge {
                            extendCorner(dest, from: last, part: part, w: w, h: h, delta: t.maximum, total: total)
                        }
                    }
                }
            }
        }
        return Raster(w: w, h: total, data: out)
    }

    /// The window's rounded bottom corners kept: each column's last opaque colour carried down to them.
    private func extendCorner(
        _ dest: UnsafeMutableRawBufferPointer, from last: UnsafeRawBufferPointer,
        part: Range<Int>, w: Int, h: Int, delta: Int, total: Int
    ) {
        let dst = dest.bindMemory(to: UInt32.self)
        let src = last.bindMemory(to: UInt32.self)
        for x in part where x < 64 || x >= w - 64 {
            var y = h - 1
            while y > h - 64 && src[y * w + x] >> 24 < 255 { y -= 1 }
            guard y < h - 1 && src[y * w + x] >> 24 == 255 else { continue }
            for line in (y + delta + 1)..<(y + total - h + 1) { dst[line * w + x] = src[y * w + x] }
            for line in (y + 1)..<h { dst[(line + total - h) * w + x] = src[line * w + x] }
        }
    }
}

/// Overlay scroll bars move slower than the document: the repair stays in a narrow lane between two plain
/// margins of the same colour.
enum ScrollIndicator {
    static func repeated(in data: UnsafeBufferPointer<UInt32>, width w: Int, range part: Range<Int>, rows: Range<Int>) -> Range<Int>? {
        guard part.count >= 90, rows.count > 100 else { return nil }
        let edge = part.upperBound
        var left: Int?
        let step = max(1, rows.count / 700)
        for x in (edge - min(42, part.count / 5))..<edge {
            let ref = data[rows.lowerBound * w + x]
            var stable = true
            for y in stride(from: rows.lowerBound, to: rows.upperBound, by: step) {
                if contrast(data[y * w + x], ref) > 2 {
                    stable = false
                    break
                }
            }
            if !stable { continue }
            defer { left = x }
            guard let l = left, x - l >= 5, x - l <= 29, edge - x <= 17, contrast(ref, data[rows.lowerBound * w + l]) <= 2 else { continue }
            let center = (l + x) / 2
            let q = (x - l) / 4
            var length = 0
            var segments = 0
            var color: UInt32?
            for y in rows {
                let j = y * w + center
                let v = data[j]
                if contrast(v, ref) >= 30 && contrast(v, data[j - q]) <= 6 && contrast(v, data[j + q]) <= 6 {
                    length += 1
                    if length == max(12, x - l) {
                        if color == nil { color = v }
                        if contrast(color!, v) < 12 { segments += 1 }
                    }
                } else {
                    length = 0
                }
            }
            if segments >= 2 { return l + 1..<x }
        }
        return nil
    }
    static func reconcile(
        _ output: UnsafeMutableRawBufferPointer, with last: UnsafeRawBufferPointer, width w: Int, height h: Int, total: Int,
        part: Range<Int>, footer: Int
    ) {
        let p = output.bindMemory(to: UInt32.self)
        let a = last.bindMemory(to: UInt32.self)
        let split = total - h + footer
        let band = h / 4..<min(split, total - h / 6)
        guard let lane = repeated(in: UnsafeBufferPointer(p), width: w, range: part, rows: band) else { return }
        let base = p[band.lowerBound * w + lane.lowerBound - 1]
        for y in (h / 9)..<split {
            let i = y * w
            let source = y - (total - h)
            guard contrast(p[i + lane.lowerBound - 1], base) < 3, contrast(p[i + lane.upperBound], base) < 3 else { continue }
            let useLast =
                source >= h / 9 && contrast(a[source * w + lane.lowerBound - 1], base) < 3
                && contrast(a[source * w + lane.upperBound], base) < 3
            for x in lane { p[i + x] = useLast ? a[source * w + x] : base }
        }
    }
}
