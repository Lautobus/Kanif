// From Ruban 0.6.1 (Lautobus's scrolling capture app). Kanif's changes: `budget`, the size limit; `settledRows`,
// `settled` and `live`, read only, for the preview; without the PNG export of Ruban's own window. See
// ScrollCapture.swift.
import CoreGraphics
import Foundation

/// A picture: BGRA, top row first. Nothing of AppKit or of the window it comes from.
struct Raster {
    let w: Int, h: Int
    var data: Data
    func slice(_ from: Int, _ to: Int) -> Data {
        data.subdata(in: from * w * 4..<to * w * 4)
    }
    var image: CGImage {
        CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: CGDataProvider(data: data as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

/// 12 vertical bands, each on its own. Every row is sampled, so that a Retina move is never rounded.
private struct Profile {
    static let bands = 12
    let h: Int
    var samples: [SIMD32<UInt8>]
    init(_ frame: Raster) {
        h = frame.h
        let n = Self.bands * 32
        var xs = [Int]()
        for x in 0..<n {
            let ratio = (Double(x) + 0.5) / Double(n)
            xs.append(Int((0.012 + 0.976 * ratio) * Double(frame.w)) * 4)
        }
        var values = [SIMD32<UInt8>](repeating: .zero, count: h * Self.bands)
        frame.data.withUnsafeBytes { bytes in
            let src = bytes.bindMemory(to: UInt8.self)
            for y in 0..<frame.h {
                let base = y * frame.w * 4
                for b in 0..<Self.bands {
                    var v = SIMD32<UInt8>.zero
                    for j in 0..<32 {
                        let x = base + xs[b * 32 + j]
                        v[j] = UInt8((Int(src[x]) + 2 * Int(src[x + 1]) + Int(src[x + 2])) >> 2)
                    }
                    values[b * frame.h + y] = v
                }
            }
        }
        samples = values
    }
    @inline(__always) static func error(_ a: SIMD32<UInt8>, _ b: SIMD32<UInt8>) -> Int {
        let diff = (a &- b).replacing(with: b &- a, where: b .> a)
        return Int(diff.max())
    }

    /// How far the content moved from `old`: the rows that changed with the most contrast, spread over the whole
    /// height, each say where they were. Bars and columns that stay say nothing.
    func displacement(from old: Profile) -> Int? {
        let reach = h / 2
        var hits = [Int](repeating: 0, count: reach * 2 + 1)
        var changed = 0
        var votes = 0
        var active = 0
        for b in 0..<Self.bands {
            let base = b * h
            let start = changed
            for y0 in stride(from: h / 10, to: h - h / 10, by: max(6, h / 38)) {
                var best = 0
                var index = 0
                for y in y0..<min(y0 + max(6, h / 38), h - h / 10) {
                    let i = base + y
                    let row = samples[i]
                    let change = Self.error(row, old.samples[i])
                    if change < 13 { continue }
                    changed += 1
                    let contrast = Self.error(row, samples[i - 1])
                    if min(change, contrast) > best {
                        best = min(change, contrast)
                        index = i
                    }
                }
                if best < 17 { continue }
                let line = samples[index]
                let before = samples[index - 1]
                let after = samples[index + 1]
                var candidates = [Int]()
                var probe = 0
                var signal = 0
                for j in 0..<32 {
                    let gradient = abs(Int(line[j]) - Int(before[j]))
                    if gradient > signal {
                        probe = j
                        signal = gradient
                    }
                }
                let v0 = Int(line[probe])
                let v1 = Int(before[probe])
                let low = max(-reach, base + 1 - index)
                let high = min(reach, base + h - 2 - index)
                for d in low...high where d != 0 {
                    let k = index + d
                    if abs(v0 - Int(old.samples[k][probe])) > 14 || abs(v1 - Int(old.samples[k - 1][probe])) > 15 { continue }
                    if Self.error(line, old.samples[k]) <= 14 && Self.error(before, old.samples[k - 1]) <= 15
                        && Self.error(after, old.samples[k + 1]) <= 15
                    {
                        candidates.append(d)
                        if candidates.count > 6 { break }
                    }
                }
                if candidates.count > 6 { continue }
                if candidates.count == 1 { votes += 1 }
                for d in candidates { hits[d + reach] += 12 / candidates.count }
            }
            if changed - start > max(12, h / 22) { active += 1 }
        }
        if changed == 0 { return 0 }
        guard let peak = hits.max(), peak >= 36, let index = hits.firstIndex(of: peak) else {
            return changed <= max(12, h / 12) && active < 2 ? 0 : nil
        }
        hits[index] = 0
        guard peak > (hits.max() ?? 0) * 3 / 2, peak >= votes * 3 else {
            return active == 0 && changed < h / 12 ? 0 : nil
        }
        let d = index - reach
        // Checked again on the rows that changed, away from the edges.
        var agree = 0
        var count = 0
        var support = 0
        for band in 0..<Self.bands {
            var a = 0
            var c = 0
            for y in max(h / 6, h / 6 - d)..<min(h - h / 6, h - h / 6 - d) {
                let i = band * h + y
                if Self.error(samples[i], old.samples[i]) < 14 { continue }
                c += 1
                if Self.error(samples[i], old.samples[i + d]) <= 18 { a += 1 }
            }
            if a >= 6 && a * 100 >= 62 * c { support += 1 }
            count += c
            agree += a
        }
        let coherent = agree * 100 >= count * 48 || (support >= 2 && agree * 100 >= count * 26)
        return agree >= 5 && coherent ? d : nil
    }
}

final class Ribbon {
    let motion: MotionMap?
    private var startRow = 0
    init(window: Bool = false) { motion = window ? MotionMap() : nil }
    private var reference: Profile?
    private var tail: Raster?
    private var prefix = Data()
    private var position = 0
    private(set) var maximum = 0
    private(set) var failures = 0
    private(set) var frames = 0
    private(set) var limit = false
    private(set) var lastDelta = 0
    var height: Int { (tail?.h ?? 0) + maximum }
    var width: Int { tail?.w ?? 0 }
    var backtrack: Int { maximum - position }
    var ceiling: Int { min(60_000, Self.budget / max(4, width * 4)) }
    /// Kanif: the memory the tall picture may take, a sixteenth of the Mac's, 2 GB at most (Ruban: 240 MB, about
    /// 9 screens for a Retina window 1,725 points wide). Past 60,000 rows, JPEG can't follow (65,535 at most).
    static let budget = Int(min(2_000_000_000, ProcessInfo.processInfo.physicalMemory / 16))

    enum Result { case first, steady, advance, returning, uncertain, full, resized }

    @discardableResult
    func take(_ f: Raster) -> Result {
        guard f.h >= 80, f.w >= 80, f.data.count == f.w * f.h * 4 else { return .resized }
        if limit { return .full }
        let now = Profile(f)
        frames += 1
        guard let previous = reference, let end = tail else {
            reference = now
            tail = f
            prefix = Data()
            limit = height >= ceiling
            return .first
        }
        guard f.h == end.h, f.w == end.w else { return .resized }
        guard let delta = now.displacement(from: previous) else {
            if position == maximum, motion?.idle(end, f) == true {
                failures = 0
                lastDelta = 0
                return .steady
            }
            failures += 1
            return .uncertain
        }
        failures = 0
        lastDelta = delta
        if delta == 0 { return .steady }
        reference = now
        position += delta
        guard position > maximum else { return .returning }
        if f.h + position > ceiling {
            limit = true
            return .full
        }
        let added = position - maximum
        motion?.inspect(end, f, added)
        let target = motion?.cut(f.h) ?? f.h / 2
        let cut = min(f.h, max(startRow, added, target + added / 2))
        prefix.append(end.slice(startRow, cut))
        startRow = cut - added
        maximum = position
        tail = f
        return .advance
    }

    /// Kanif, for the preview, read only: the rows at the top of the tall picture that won't change any more,
    /// those from `row` on, and the last picture with the first of its rows that goes below them.
    var settledRows: Int { width == 0 ? 0 : prefix.count / (width * 4) }
    func settled(from row: Int) -> Data { prefix.subdata(in: min(prefix.count, row * width * 4)..<prefix.count) }
    var live: (picture: Raster, from: Int)? { tail.map { ($0, startRow) } }

    func composed() -> Raster? {
        guard let tail else { return nil }
        var pixels = prefix
        pixels.append(tail.slice(startRow, tail.h))
        return Raster(w: tail.w, h: height, data: pixels)
    }
}
