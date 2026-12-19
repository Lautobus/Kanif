import CoreGraphics
import Foundation

/// One picture of the area: 8-bit BGRA, top row first, `width * 4` bytes a row.
struct ScrollFrame: Equatable {
    let width: Int
    let height: Int
    let pixels: [UInt8]
}

/// Puts together the pictures of an area taken while its content scrolls, into one tall picture.
///
/// Each new picture is placed against the last one kept (the anchor):
/// - The picture is cut into bands about 100 pixels wide, and each band of each row (a cell) gets a
///   fingerprint of its brightness, sampled every other pixel. A video playing, an animation, or a card
///   lighting up under the pointer only spoil their own cells; the rest of the row still counts.
/// - Rows at the top and bottom that are the same, at the same place, in both pictures are fixed bars
///   (toolbar, footer). Columns that stay the same while the rows move (a side panel, a blank gutter)
///   don't count either.
/// - Only cells with detail that appear once in their band, in each picture, vote: blank space and the
///   inside of a block repeat, and would match anywhere. Each such cell says "the content moved by d".
/// - The page moved by the distance most cells agree on, if enough cells (8) agree, no other distance
///   comes close (a third of its votes), and the cells that overlap really look alike (half of them,
///   the others may be playing). Without such a move, cells that stayed in place say it didn't move.
/// - Cells that stay in place while the page moves are pinned boxes (a cookie banner, a chat button):
///   in the lower half, new rows are taken from above them, like above a footer, so they show once.
/// - Otherwise the picture is set aside rather than glued at a wrong place ("lost"): the anchor stays,
///   and a later picture that overlaps it again picks up the thread.
/// - Panels along the left and right edges (columns that stayed, with detail in them) are noted at the
///   first move, for ScrollAssembly, which then puts each of them together on its own.
/// Moves of a few pixels aren't kept: they add up against the same anchor until they're worth it.
/// What's below the rows kept (footer, pinned boxes) is added once, from the last picture, at the end.
final class ScrollStitcher {
    /// How every part of the stitcher reads its samples (brightness, 0…255): the same rules
    /// everywhere, so that the voting, the fixed bars, the pinned boxes and the panels agree.
    enum Samples {
        /// A row or a column has detail when its lightest and darkest samples are this far apart.
        static let detail = 16
        /// Two samples are alike when they are within this many levels (compression, antialiasing).
        static let alike = 8
        /// A fingerprint (FNV-1a over samples at a quarter of their precision), from `start`.
        static let start: UInt64 = 0xcbf2_9ce4_8422_2325
        @inline(__always) static func mix(_ hash: UInt64, _ v: UInt8) -> UInt64 { (hash ^ UInt64(v >> 2)) &* 0x0000_0100_0000_01b3 }
        @inline(__always) static func hasDetail(_ low: UInt8, _ high: UInt8) -> Bool { Int(high) - Int(low) >= detail }
        @inline(__always) static func alike(_ a: Int, _ b: Int) -> Bool { abs(a - b) <= alike }

        /// The fingerprint of row `r`'s samples in `cols`, and whether they have detail.
        @inline(__always) static func print(_ l: UnsafeBufferPointer<UInt8>, row r: Int, _ cols: [Int]) -> (hash: UInt64, detail: Bool) {
            var hash = start
            var low: UInt8 = 255, high: UInt8 = 0
            for k in cols {
                let v = l[r + k]
                hash = mix(hash, v)
                if v < low { low = v }
                if v > high { high = v }
            }
            return (hash, hasDetail(low, high))
        }
    }

    enum Step: Equatable {
        /// The content hasn't moved.
        case still
        /// It moved by less than `minimumMove`: not kept yet.
        case small(Int)
        /// These many new rows were added.
        case added(Int)
        /// It went back up (by this many rows): nothing to add.
        case back(Int)
        /// No sure place for this picture: set aside.
        case lost
    }

    /// Moves shorter than this (4 points) aren't kept yet.
    let minimumMove: Int
    /// Pixels per point of the screen the pictures come from: the sizes below are in points, so that a
    /// Retina screen and a plain one are read alike.
    let scale: Int
    /// Developer aid: what `locate` saw, for the tests.
    nonisolated(unsafe) static var trace: ((String) -> Void)?
    static let credibleRows = 8

    let width: Int
    let frameHeight: Int
    let maxHeight: Int
    /// The rows kept, `width * 4` bytes each.
    private var body: [UInt8] = []
    /// The row of the anchor where the rows kept end (exclusive): nil until the first move.
    private var tail: Int?
    private var anchor: ScrollFrame
    private var anchorPrints: Prints
    /// Panels along the left and right edges, in pixels, noted at the first move.
    private(set) var panels: (left: Int, right: Int, leftOwn: Bool, rightOwn: Bool)?
    private(set) var lostInARow = 0
    private(set) var picturesKept = 1
    /// How far the content has moved since the first picture, in pixels (from one anchor to the next).
    private(set) var travelled = 0
    /// What the last move found (bars, pinned boxes): a move placed by the scroll bar alone keeps them.
    private var lastFound: Found?
    /// How far the content moved at the last move kept, in pixels.
    private(set) var lastShift = 0
    /// What the last move found (see locate's `known`).
    var known: Found? { lastFound }
    /// The rows of a picture that really scroll, at the last move: between the bars at the top and what
    /// sits over the bottom (footer, pinned boxes). A step longer than this leaves nothing to match.
    private(set) var scrollingRows: Int?

    init(first: ScrollFrame, scale: Int = 2, maxHeight: Int = 30_000) {
        self.scale = max(1, scale)
        minimumMove = 4 * max(1, scale)
        width = first.width
        frameHeight = first.height
        self.maxHeight = maxHeight
        anchor = first
        anchorPrints = Prints(first, scale: scale)
    }

    var height: Int { tail.map { body.count / (width * 4) + frameHeight - $0 } ?? frameHeight }
    var isFull: Bool { height >= maxHeight }

    /// `previous`: a picture of the same place taken just before, if any: what changed between the two
    /// moves by itself, and is left out of the checks.
    /// `expected`: how far the content was moved (in pixels), when Kanif knows it (scrolled directly, through
    /// the scroll bar). The pictures then only have to confirm it, or show it went elsewhere: when they
    /// can't tell (little to compare: an animation, a plain picture, a pinned box over most of what
    /// overlaps), it's placed where the scroll bar says.
    /// `held`: a share of the rows that scroll on screen (0 to 0.6) that new rows travel up before they're
    /// kept (a film: what fades in or loads as it comes into view has time to show). The rows held back come
    /// from the last picture, which `rest(on:)` makes the one at rest.
    /// `within`: how far the content can have moved since the last picture placed, in pixels, when Kanif
    /// knows it (what it scrolled since): moves outside are not considered (a page whose rows repeat, like
    /// a log or a table, offers several places that look right).
    func add(_ frame: ScrollFrame, previous: ScrollFrame? = nil, expected: Int? = nil, held: Double = 0,
             within: ClosedRange<Int>? = nil) -> Step {
        guard frame.width == width, frame.height == frameHeight, !isFull else { return .lost }
        let prints = Prints(frame, scale: scale, previous: previous)
        var located = Self.locate(prints, against: anchorPrints, sureOnly: expected != nil, known: lastFound, within: within)
        // Rows held back: what the last picture showed below the rows kept was still changing (fading in,
        // loading), and may not look like it any more. The picture is then placed against the rows kept,
        // which no longer change.
        if located == nil, held > 0, let tail, tail > (lastFound?.top ?? 0) + 8 * scale {
            located = Self.locate(prints, against: Prints(keptAsPicture(down: tail), scale: scale), sureOnly: true, known: lastFound,
                                  within: within)
            if located != nil { Self.trace?("placed against the rows kept") }
        }
        if located == nil, let expected, expected >= minimumMove, let last = lastFound {
            located = Found(shift: expected, top: last.top, bottom: last.bottom, left: last.left, right: last.right, pinned: last.pinned)
            Self.trace?("placed where the scroll bar says: \(expected)")
        }
        guard let found = located else {
            lostInARow += 1
            return .lost
        }
        let d = found.shift
        if d <= 0 || d < minimumMove { lostInARow = 0 }
        if d == 0 {
            // At rest: the rows held back that have stopped changing since the picture before are kept.
            if held > 0, tail != nil, let take = heldTake {
                _ = keepSettled(frame, prints, d: 0, take: take, compareEnd: frameHeight - min(max(found.bottom, found.pinned), frameHeight * 3 / 5),
                                latest: 0)
                anchor = frame
                anchorPrints = prints
            }
            return .still
        }
        if d < 0 { return .back(-d) }
        if d < minimumMove, held == 0 || tail == nil { return .small(d) }

        lastFound = found
        lastShift = d
        likeness = found.likeness
        let h = frameHeight, row = width * 4
        // The rows kept end above the footer and pinned boxes of this pair (at most 60 % of the picture).
        let limit = h - min(max(found.bottom, found.pinned), h * 3 / 5)
        scrollingRows = limit - found.top
        let take = limit - Int(Double(limit - found.top) * min(0.6, max(0, held)))
        if tail == nil {
            // First move: the picture so far is the anchor, down to that limit; rows held back, down to
            // `take` only: what's below hasn't been seen settled yet (a box pinned at the bottom of the
            // screen that this first move was too short to tell from the page, rows still fading in).
            // (Down to the limit when the move is already too long for that: the first picture was taken at
            // rest, and this move has just found the boxes pinned at the bottom.)
            tail = held > 0 && take - d >= found.top ? take : limit
            body = Array(anchor.pixels[0..<(tail! * row)])
            panels = (found.left, found.right, found.leftOwn, found.rightOwn)
        }
        // The rows that came into view: from where the kept rows ended (now `d` rows higher) down to the
        // limit. A move so long that where they ended is now under the top bar would leave a gap: set aside.
        guard tail! - d >= found.top else {
            lostInARow += 1
            return .lost
        }
        lostInARow = 0
        if held > 0 {
            // Rows held back: kept once they've reached `take` and stopped changing; at the latest when
            // they reach the top quarter of what scrolls, settled or not (a row lost off the top would
            // leave a gap, and every picture after it could no longer be joined).
            tail! -= d
            heldTake = take
            let latest = min(take, found.top + (limit - found.top) / 4)
            let kept = keepSettled(frame, prints, d: d, take: take, compareEnd: limit, latest: latest)
            anchor = frame
            anchorPrints = prints
            travelled += d
            if kept > 0 { picturesKept += 1 }
            return .added(kept)
        }
        // The last rows kept (an eighth of a picture) are taken again from this picture, where they're
        // higher, away from what sits over the bottom of the screen: a pinned box's soft shadow, which
        // can't be told from the page where it falls.
        let redo = min(body.count / row, frameHeight / 8, tail! - d - found.top)
        body.removeLast(redo * row)
        let start = tail! - d - redo
        let end = max(start, limit)
        tail = end
        anchor = frame
        anchorPrints = prints
        travelled += d
        guard end > start else { return .added(0) } // moved, but everything new is under a pinned box
        let room = (maxHeight - height) * row
        let slice = frame.pixels[(start * row)..<(end * row)].prefix(max(0, room + redo * row))
        body.append(contentsOf: slice)
        picturesKept += 1
        return .added(slice.count / row - redo)
    }

    /// The last picture as far as the rows kept go: its rows above `down` are the last rows kept; below, a
    /// plain grey that says nothing (what was there was still changing).
    private func keptAsPicture(down: Int) -> ScrollFrame {
        let row = width * 4
        var pixels = anchor.pixels
        let rows = min(down, body.count / row)
        pixels.replaceSubrange(((down - rows) * row)..<(down * row), with: body[(body.count - rows * row)..<body.count])
        for i in stride(from: down * row, to: pixels.count, by: 4) {
            pixels[i] = 128; pixels[i + 1] = 128; pixels[i + 2] = 128; pixels[i + 3] = 255
        }
        return ScrollFrame(width: width, height: frameHeight, pixels: pixels)
    }

    /// What `Found.likeness` said at the last move.
    private(set) var likeness = 1.0

    /// Where rows held back are kept (see `add`), and since when some wait because they still change.
    private var heldTake: Int?
    private var waitingSince: Date?
    /// Rows that reached where they're kept but still change (fading in, sliding in, loading): Kanif slows
    /// down for them.
    var heldBack: Int { heldTake.map { max(0, $0 - (tail ?? $0)) } ?? 0 }

    /// Rows held back, from `tail` down to `take`: those that look the same as in the picture before (where
    /// they were `d` rows lower) are kept; from the first one that changed (5 % of it), they wait (fading in,
    /// sliding in, loading), a second at most, and never above `latest`: then they're kept as they are (a
    /// video never stops).
    private func keepSettled(_ frame: ScrollFrame, _ prints: Prints, d: Int, take: Int, compareEnd: Int, latest: Int) -> Int {
        guard let t = tail, take > t else {
            waitingSince = nil
            return 0
        }
        var end = take
        let n = prints.samples
        if waitingSince.map({ Date().timeIntervalSince($0) < 1 }) ?? true {
            prints.luma.withUnsafeBufferPointer { now in
                anchorPrints.luma.withUnsafeBufferPointer { before in
                    for y in t..<take {
                        let yb = y + d
                        guard yb < compareEnd else { end = y; break }
                        var changed = 0
                        for k in 0..<n where !Samples.alike(Int(now[y * n + k]), Int(before[yb * n + k])) { changed += 1 }
                        if changed * 20 > n { end = y; break } // more than 5 % of the row (a small fixed tab is less)
                    }
                }
            }
        }
        end = max(end, min(take, latest))
        if end < take {
            if waitingSince == nil { waitingSince = Date() }
        } else {
            waitingSince = nil
        }
        Self.trace?("held: from \(t) to \(take) (latest \(latest)), kept to \(end), body \(body.count / (width * 4))")
        guard end > t else { return 0 }
        let row = width * 4
        let room = (maxHeight - height) * row
        let slice = frame.pixels[(t * row)..<(end * row)].prefix(max(0, room))
        body.append(contentsOf: slice)
        tail = t + slice.count / row
        return slice.count / row
    }

    /// Whether a picture could be placed now, without placing it: there's a sure place for it, and joining it
    /// there leaves no gap.
    func canPlace(_ frame: ScrollFrame, previous: ScrollFrame? = nil) -> Bool {
        guard frame.width == width, frame.height == frameHeight,
              let found = Self.locate(Prints(frame, scale: scale, previous: previous), against: anchorPrints, known: lastFound) else { return false }
        if let tail, found.shift >= minimumMove, tail - found.shift < found.top { return false }
        return true
    }

    /// The content came back down by itself (it overshot its end and bounced): the end of the picture is
    /// taken from this picture, where it has settled, rather than from the one that overshot (whose
    /// bottom rows show what's past the end). False if this picture isn't one that moved back.
    @discardableResult
    func settle(on frame: ScrollFrame) -> Bool {
        guard frame.width == width, frame.height == frameHeight, let tail else { return false }
        let prints = Prints(frame, scale: scale)
        guard let found = Self.locate(prints, against: anchorPrints), found.shift < 0, tail - found.shift <= frameHeight else { return false }
        self.tail = tail - found.shift
        anchor = frame
        anchorPrints = prints
        travelled += found.shift
        return true
    }

    /// The last picture, at rest: it becomes the one the rows below those kept come from (rows held back
    /// while scrolling, the footer), wherever it sits against the last one (a few rows further, or back).
    func rest(on frame: ScrollFrame) {
        guard frame.width == width, frame.height == frameHeight, let tail else { return }
        let prints = Prints(frame, scale: scale)
        guard let found = Self.locate(prints, against: anchorPrints) else { return }
        let next = tail - found.shift
        guard next >= found.top, next <= frameHeight else { return }
        self.tail = next
        anchor = frame
        anchorPrints = prints
        travelled += found.shift
    }

    /// The tall picture: the rows kept, then the footer of the last picture.
    func image(colorSpace: CGColorSpace) -> CGImage? {
        let pixels = pixels(total: height)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: pixels.count / (width * 4), bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: width * 4, space: colorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Where the footer starts in a picture (the rows below are added once, at the end): nil until the first move.
    var footerStart: Int? { tail }

    /// The tall picture's pixels, made `total` rows high with blank rows (the background of the last row
    /// kept) above the footer: for the parts of a window that end before the longest one. A part that
    /// never moved has its blank rows at `line` (the footer of the part beside it), or at the bottom.
    func pixels(total: Int, footerFrom line: Int? = nil) -> [UInt8] {
        let row = width * 4
        let split = tail ?? min(frameHeight, max(0, line ?? frameHeight))
        var out = tail == nil ? Array(anchor.pixels[0..<(split * row)]) : body
        let footerRows = frameHeight - split
        let blanks = total - out.count / row - footerRows
        if blanks > 0 {
            let last = out.count >= row ? Array(out[(out.count - row)..<out.count]) : Array(anchor.pixels[0..<row])
            let fill = Self.background(last)
            var blank = [UInt8](repeating: 0, count: row)
            for x in 0..<width { blank[x * 4] = fill.0; blank[x * 4 + 1] = fill.1; blank[x * 4 + 2] = fill.2; blank[x * 4 + 3] = fill.3 }
            out.reserveCapacity((out.count / row + blanks + footerRows) * row)
            for _ in 0..<blanks { out.append(contentsOf: blank) }
        }
        out.append(contentsOf: anchor.pixels[(split * row)..<(frameHeight * row)])
        return out
    }

    /// The most common colour of a row.
    private static func background(_ row: [UInt8]) -> (UInt8, UInt8, UInt8, UInt8) {
        var counts: [UInt32: Int] = [:]
        for i in stride(from: 0, to: row.count - 3, by: 8) {
            let v = UInt32(row[i]) | UInt32(row[i + 1]) << 8 | UInt32(row[i + 2]) << 16 | UInt32(row[i + 3]) << 24
            counts[v, default: 0] += 1
        }
        let v = counts.max { $0.value < $1.value }?.key ?? 0xFFFF_FFFF
        return (UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24 & 0xFF))
    }

    /// The rows kept so far (for the preview), from `row` on.
    var keptRows: Int { body.count / (width * 4) }
    func keptPixels(from first: Int) -> ArraySlice<UInt8> { body[(first * width * 4)..<body.count] }

    // MARK: Matching

    /// What the rows of a picture look like: a fingerprint per row, and its sampled brightness.
    struct Prints {
        let rows: [UInt64]
        let luma: [UInt8]   // `samples` values per row
        let samples: Int
        /// The pixel column of each sample.
        let xs: [Int]
        let width: Int
        /// Pixels per point: a sample per point, so a thin stroke is seen on any screen.
        let scale: Int
        /// Samples that changed by themselves (more than 8 levels) since a picture taken just before at the
        /// same place: a video playing, an animation. Empty when not known.
        var moving: [Bool] = []

        /// `previous`: a picture of the same place taken just before, if any, to tell what moves by itself.
        init(_ frame: ScrollFrame, scale: Int = 2, previous: ScrollFrame? = nil) {
            let w = frame.width, h = frame.height
            let scale = max(1, scale)
            self.scale = scale
            // The edges left out (a scroll bar, the window's border): as wide in points at any size.
            let margin = min(16 * scale, w / 8)
            let xs = Array(stride(from: margin, to: w - margin, by: scale))
            self.xs = xs
            width = w
            samples = xs.count
            var luma = [UInt8](repeating: 0, count: h * xs.count)
            var rows = [UInt64](repeating: 0, count: h)
            frame.pixels.withUnsafeBufferPointer { p in
                for y in 0..<h {
                    var hash = Samples.start
                    let base = y * w * 4
                    for (k, x) in xs.enumerated() {
                        let i = base + x * 4 // B, G, R, A
                        let red = UInt32(p[i + 2]) * 77, green = UInt32(p[i + 1]) * 150, blue = UInt32(p[i]) * 29
                        let l = UInt8((red + green + blue) >> 8)
                        luma[y * xs.count + k] = l
                        hash = Samples.mix(hash, l)
                    }
                    rows[y] = hash
                }
            }
            self.rows = rows
            self.luma = luma
            if let previous, previous.width == w, previous.height == h {
                let before = Prints(previous, scale: scale)
                moving = zip(luma, before.luma).map { !Samples.alike(Int($0), Int($1)) }
            }
        }

        /// Whether a cell (the samples `cols` of row `y`) is mostly moving by itself (a fifth of it).
        func isMoving(_ y: Int, _ cols: [Int]) -> Bool {
            guard !moving.isEmpty else { return false }
            let r = y * samples
            var count = 0
            for k in cols where moving[r + k] { count += 1 }
            return count * 5 >= cols.count
        }
    }

    struct Found {
        let shift: Int, top: Int, bottom: Int
        /// Panels along the left and right edges, in pixels.
        var left = 0, right = 0
        /// Whether each panel shows something of its own beside the rows that scroll (between the head and
        /// the pinned box), like a menu; a page's margin shows nothing there.
        var leftOwn = false, rightOwn = false
        /// Rows from the bottom down from the highest box pinned in the lower part of the picture.
        var pinned = 0
        /// The columns (samples) that moved their own way, not with the content (a minimap), at this move or
        /// an earlier one: they don't vote any more.
        var apart: [Int] = []
        /// The share of what overlaps that looked alike (1 when not checked): low, the page changes as it
        /// moves (fading in, loading), and a film should slow down for it.
        var likeness = 1.0
    }

    /// Whether the content moved between `before` and `now`, two pictures of the same part: judged on the
    /// rows with detail that don't move by themselves (those that changed between `previous` and `now`,
    /// two pictures at rest, do) and aren't the bars or pinned boxes (`known`). Most of those rows the
    /// same: it didn't move. Nil when there's nothing to judge by.
    static func moved(from before: Prints, to now: Prints, previous: Prints?, known: Found?) -> Bool? {
        let h = now.rows.count
        guard before.rows.count == h, before.samples == now.samples else { return nil }
        let top = known?.top ?? 0, bottom = h - max(known?.pinned ?? 0, known?.bottom ?? 0)
        var judged = 0, same = 0
        for y in top..<max(top, bottom) {
            if let previous, previous.rows.count == h, previous.rows[y] != now.rows[y] { continue }
            let r = y * now.samples
            var low: UInt8 = 255, high: UInt8 = 0
            for k in 0..<now.samples {
                let v = now.luma[r + k]
                if v < low { low = v }
                if v > high { high = v }
            }
            guard Samples.hasDetail(low, high) else { continue }
            judged += 1
            if before.rows[y] == now.rows[y] { same += 1 }
        }
        guard judged >= 8 else { return nil }
        return same * 2 < judged
    }

    /// The width of a band, in samples (every other pixel).
    static let band = 48

    /// Where `b` sits against `a`: the content moved up by `shift` rows (negative: down).
    /// `sureOnly`: no guessing that it didn't move when unsure (the caller knows better: nil then).
    /// `known`: what the last move found (the top bar, the pinned boxes at the bottom): cells there stay in
    /// place whether the page moved or not, so they don't vote for "it didn't move".
    static func locate(_ b: Prints, against a: Prints, sureOnly: Bool = false, known: Found? = nil,
                       within: ClosedRange<Int>? = nil) -> Found? {
        let h = a.rows.count
        var top = 0
        while top < h && a.rows[top] == b.rows[top] { top += 1 }
        if top == h { return Found(shift: 0, top: h, bottom: 0) }
        var bottom = 0
        while bottom < h - top && a.rows[h - 1 - bottom] == b.rows[h - 1 - bottom] { bottom += 1 }
        // Most of the picture in place: only something small changed (a spinner, a blinking cursor).
        if top + bottom >= h * 3 / 4 { return Found(shift: 0, top: top, bottom: bottom) }
        let m = h - bottom - top

        // Columns that didn't change (a side panel, a blank gutter) say nothing about the move.
        let n = a.samples
        var same = [Int](repeating: 0, count: n)
        var lo = [UInt8](repeating: 255, count: n), hi = [UInt8](repeating: 0, count: n)
        a.luma.withUnsafeBufferPointer { la in
            b.luma.withUnsafeBufferPointer { lb in
                for y in top..<(h - bottom) {
                    let r = y * n
                    for k in 0..<n {
                        let v = la[r + k]
                        if v == lb[r + k] { same[k] += 1 }
                        if v < lo[k] { lo[k] = v }
                        if v > hi[k] { hi[k] = v }
                    }
                }
            }
        }
        let fixed = same.map { $0 * 100 >= m * 97 }
        // Columns that moved their own way at the last move (a minimap scrolling much slower than the
        // text) say nothing about this one either.
        let apartBefore = Set(known?.apart.filter { $0 < n } ?? [])

        // The bands, each with its columns that may move.
        var bands: [[Int]] = []
        for k0 in stride(from: 0, to: n, by: band) {
            let cols = (k0..<min(n, k0 + band)).filter { !fixed[$0] && !apartBefore.contains($0) }
            if cols.count >= 8 { bands.append(cols) }
        }
        trace?("bars \(top)/\(bottom) fixed \(fixed.filter { $0 }.count)/\(n) bands \(bands.count)")
        if bands.isEmpty { return Found(shift: 0, top: top, bottom: bottom) }

        // A fingerprint per cell (band × row), and whether it has detail. Index: band * m + row - top.
        func cells(_ p: Prints) -> (prints: [UInt64], detail: [Bool]) {
            var prints = [UInt64](repeating: 0, count: bands.count * m)
            var detail = [Bool](repeating: false, count: bands.count * m)
            p.luma.withUnsafeBufferPointer { l in
                for (j, cols) in bands.enumerated() {
                    for i in 0..<m {
                        let cell = Samples.print(l, row: (top + i) * n, cols)
                        prints[j * m + i] = cell.hash
                        detail[j * m + i] = cell.detail
                    }
                }
            }
            return (prints, detail)
        }
        let ca = cells(a), cb = cells(b)

        var votes: [Int: Int] = [:]
        for j in bands.indices {
            let o = j * m
            var countA: [UInt64: Int] = [:], whereA: [UInt64: Int] = [:]
            for i in 0..<m where ca.detail[o + i] { countA[ca.prints[o + i], default: 0] += 1; whereA[ca.prints[o + i]] = i }
            var countB: [UInt64: Int] = [:]
            for i in 0..<m where cb.detail[o + i] { countB[cb.prints[o + i], default: 0] += 1 }
            for i in 0..<m where cb.detail[o + i] {
                let p = cb.prints[o + i]
                guard countB[p] == 1, countA[p] == 1, let ia = whereA[p] else { continue }
                if ia == i, let known, top + i < known.top || top + i >= h - max(known.pinned, known.bottom) { continue }
                votes[ia - i, default: 0] += 1
            }
        }
        if let within { votes = votes.filter { $0.key == 0 || within.contains($0.key) } }
        let ranked = votes.sorted { $0.value > $1.value }.prefix(3).map { "\($0.key):\($0.value)" }.joined(separator: " ")
        trace?("votes \(ranked)")

        // No move that enough cells agree on: the page didn't move, if cells say they stayed in place
        // (what changed is playing). A move that some other one comes close to is unsure.
        let inPlace = votes[0] ?? 0
        let moves = votes.filter { $0.key != 0 }
        guard let best = moves.max(by: { $0.value < $1.value || ($0.value == $1.value && abs($0.key) > abs($1.key)) }),
              best.value >= credibleRows else {
            return inPlace >= credibleRows && !sureOnly ? Found(shift: 0, top: top, bottom: bottom) : nil
        }
        // The cells that overlap must really look alike: a cell with detail, not pinned in place, not moving
        // by itself (in either picture, when known: a video, an animation), counts as alike when 80 % of
        // its samples are within 8 levels; half of them must be alike (the others may still be playing).
        // A bar at the top that stays but isn't the same in both pictures (a translucent title bar or a
        // site's sticky menu, the content blurred under it): from the top, the rows that don't look like
        // the page as it moved by `d` (more than 2 levels apart on average), with gaps of 16 points at
        // most (where the bar is plain over plain content, it can't be told apart), within a quarter of
        // the picture. Its rows are left out of the check below, and new rows are taken below it.
        func headRows(_ d: Int) -> Int {
            var head = top
            guard d > 0 else { return head }
            let moving = (0..<n).filter { !fixed[$0] }
            var y = top
            while y < top + m / 4, y + d < h - bottom, y - head < 16 * a.scale, !moving.isEmpty {
                let rb = y * n, ra = (y + d) * n
                var diff = 0
                for k in moving { diff += abs(Int(b.luma[rb + k]) - Int(a.luma[ra + k])) }
                if diff > 2 * moving.count { head = y + 1 }
                y += 1
            }
            return head
        }

        func likeness(_ d: Int) -> (alike: Int, checked: Int) {
            var checked = 0, alike = 0
            let below = headRows(d) - top
            a.luma.withUnsafeBufferPointer { la in
                b.luma.withUnsafeBufferPointer { lb in
                    for (j, cols) in bands.enumerated() {
                        let o = j * m
                        // The rows that overlap at this move, below the head (none when the move is longer).
                        for i in max(0, -d, below)..<max(0, -d, below, min(m, m - d)) {
                            let ia = i + d
                            // Cells pinned in place, in either picture, didn't move with the page.
                            guard ca.detail[o + ia], cb.prints[o + i] != ca.prints[o + i],
                                  ca.prints[o + ia] != cb.prints[o + ia],
                                  !b.isMoving(top + i, cols), !a.isMoving(top + ia, cols) else { continue }
                            checked += 1
                            let ra = (top + ia) * n, rb = (top + i) * n
                            var close = 0
                            for k in cols where Samples.alike(Int(la[ra + k]), Int(lb[rb + k])) { close += 1 }
                            if close * 5 >= cols.count * 4 { alike += 1 }
                        }
                    }
                }
            }
            return (alike, checked)
        }
        func passes(_ l: (alike: Int, checked: Int)) -> Bool { l.checked >= 8 && l.alike * 2 >= l.checked }

        // Staying in place is a move like the others: far ahead of the best one (three times its votes),
        // the page didn't move; the few cells that agree elsewhere are a coincidence, or something playing.
        if inPlace >= best.value * 3 { return sureOnly ? nil : Found(shift: 0, top: top, bottom: bottom) }

        // One move far ahead of any other (three times its votes): it, if its overlap looks alike.
        // Otherwise the votes hesitate (the same lines shown in several places, like a log printed twice):
        // the moves with enough votes are each checked, and the one whose overlap looks alike by far
        // wins. None: it didn't move, if more cells stayed in place than agreed on a move.
        var d = best.key
        var share = 1.0
        let rival = moves.filter { abs($0.key - best.key) > 2 }.map(\.value).max() ?? 0
        if rival * 3 <= best.value {
            let l = likeness(d)
            share = l.checked > 0 ? Double(l.alike) / Double(l.checked) : 1
            trace?("alike \(l.alike)/\(l.checked)")
            // Votes this many (four times the least), without a rival worth a sixth of them, are no
            // coincidence: the move is sure even if much of what overlaps changed meanwhile (a page that
            // fades in as it scrolls, filmed while it moves: nothing is at rest between two pictures).
            guard passes(l) || best.value >= 4 * credibleRows && rival * 6 <= best.value else { return nil }
        } else {
            var candidates: [(shift: Int, ratio: Double)] = []
            var tried: [Int] = []
            for (shift, count) in moves.sorted(by: { $0.value > $1.value }) where count >= credibleRows {
                guard !tried.contains(where: { abs($0 - shift) <= 2 }) else { continue }
                tried.append(shift)
                let l = likeness(shift)
                if passes(l) { candidates.append((shift, Double(l.alike) / Double(l.checked))) }
                if tried.count == 4 { break }
            }
            candidates.sort { $0.ratio > $1.ratio }
            share = candidates.first?.ratio ?? 1
            trace?("unsure, alike: \(candidates.map { "\($0.shift): \(Int($0.ratio * 100)) %" })")
            guard let first = candidates.first, candidates.count == 1 || first.ratio >= candidates[1].ratio + 0.15 else {
                return inPlace >= credibleRows && inPlace > best.value && !sureOnly ? Found(shift: 0, top: top, bottom: bottom) : nil
            }
            d = first.shift
        }

        // A bar at the top doesn't grow while the page scrolls: past what the last move found, rows that
        // don't look like the page moved are the page changing as it moves (fading in), not a bar.
        let head = max(top, min(headRows(d), known.map { $0.top + 4 * a.scale } ?? h))

        // Boxes pinned over the page (a cookie banner, a chat button, often narrower than a band): with
        // narrow cells (16 samples), those with detail, once in each picture, at the same place in both.
        // From the top of the box highest in the lower half (3 rows at least), the rows are kept out of
        // the middle, like a footer. The box's top is above its first line of detail: its plain margin
        // stays in place too, in most of its cells. (Its shadow, just above, is dealt with in `add`.)
        var stayed = [Bool](repeating: false, count: m)
        var stayedCells: [(a: [UInt64], b: [UInt64])] = []
        a.luma.withUnsafeBufferPointer { la in
            b.luma.withUnsafeBufferPointer { lb in
                for k0 in stride(from: 0, to: n, by: 16) {
                    let cols = (k0..<min(n, k0 + 16)).filter { !fixed[$0] }
                    guard cols.count >= 6 else { continue }
                    func narrow(_ l: UnsafeBufferPointer<UInt8>) -> (prints: [UInt64], detail: [Bool]) {
                        var prints = [UInt64](repeating: 0, count: m), detail = [Bool](repeating: false, count: m)
                        for i in 0..<m {
                            let cell = Samples.print(l, row: (top + i) * n, cols)
                            prints[i] = cell.hash
                            detail[i] = cell.detail
                        }
                        return (prints, detail)
                    }
                    let na = narrow(la), nb = narrow(lb)
                    var countA: [UInt64: Int] = [:], countB: [UInt64: Int] = [:]
                    for i in 0..<m where na.detail[i] { countA[na.prints[i], default: 0] += 1 }
                    for i in 0..<m where nb.detail[i] { countB[nb.prints[i], default: 0] += 1 }
                    var any = false
                    // The lower half of the picture (nothing when the rows that move are all above it).
                    for i in min(m, max(0, h / 2 - top))..<m where nb.detail[i] && nb.prints[i] == na.prints[i]
                        && countB[nb.prints[i]] == 1 && countA[na.prints[i]] == 1 {
                        stayed[i] = true
                        any = true
                    }
                    if any { stayedCells.append((na.prints, nb.prints)) }
                }
            }
        }
        var pinnedRow: Int?
        var pinnedRows = 0
        for i in 0..<m where stayed[i] {
            pinnedRows += 1
            if pinnedRow == nil { pinnedRow = i }
        }
        var pinned = 0
        if pinnedRows >= 3, var i = pinnedRow {
            while i > 0, pinnedRow! - i < m / 4,
                  stayedCells.filter({ $0.a[i - 1] == $0.b[i - 1] }).count * 2 >= stayedCells.count { i -= 1 }
            pinned = h - (top + i)
        }

        // Panels along the edges: columns that stayed while the content moved, from the edge in. A panel
        // shows something of its own beside the content: detail in a fifth of its columns at least, on
        // rows other than the bars across the whole width and the pinned box (a chat button belongs to
        // the box), and 2 % of the width at least. It ends at its last column with detail: a blank strip
        // on its inner side goes with the content, which may fill it later (line numbers growing a digit).
        let lower = top, upper = h - max(pinned, bottom)
        /// Below the head and above the box (in both pictures: a box hides what's under it): the rows where a
        /// column changed, and those of them that changed to what was `d` rows further in the picture
        /// before. Most of 16 at least didn't: it moved apart.
        func changes(_ k: Int) -> (changed: Int, followed: Int) {
            var changed = 0, followed = 0
            for y in max(lower, head)..<max(lower, head, upper) where y + d >= max(lower, head) && y + d < upper {
                let v = Int(b.luma[y * n + k])
                guard !Samples.alike(v, Int(a.luma[y * n + k])) else { continue }
                changed += 1
                if Samples.alike(v, Int(a.luma[(y + d) * n + k])) { followed += 1 }
            }
            return (changed, followed)
        }
        func detailed(_ k: Int) -> Bool {
            var low: UInt8 = 255, high: UInt8 = 0
            // Below the head: a bar across the top (a translucent one, a site's menu) has detail in every
            // column, and would make the page's blank margins look like panels.
            for y in max(lower, head)..<max(lower, head, upper) {
                let v = b.luma[y * n + k]
                if v < low { low = v }
                if v > high { high = v }
            }
            return Samples.hasDetail(low, high)
        }
        func panel(_ ks: [Int]) -> Int {
            var run = 0, detail = 0, end = 0
            for k in ks {
                guard fixed[k] else { break }
                run += 1
                if detailed(k) { detail += 1; end = run }
            }
            return end > 0 && detail * 5 >= end && end * 100 >= n * 2 ? end : 0
        }
        var left = panel(Array(0..<n)), right = panel(Array((0..<n).reversed()))
        if left + right > n * 2 / 3 { left = 0; right = 0 }
        func own(_ ks: [Int]) -> Bool {
            let beside = ks.filter { k in
                var low: UInt8 = 255, high: UInt8 = 0
                for y in head..<max(head, upper) {
                    let v = b.luma[y * n + k]
                    if v < low { low = v }
                    if v > high { high = v }
                }
                return Samples.hasDetail(low, high)
            }
            return !ks.isEmpty && beside.count * 5 >= ks.count
        }
        let leftOwn = own(Array(0..<left)), rightOwn = own(Array((n - right)..<n))
        let leftPixels = left == 0 ? 0 : a.xs[left - 1] + 2
        let rightPixels = right == 0 ? 0 : a.width - a.xs[n - right]
        trace?("head \(head), pinned \(pinnedRows) rows from \(pinnedRow.map { top + $0 } ?? -1), box from \(h - pinned), panels \(leftPixels)/\(rightPixels) px")
        // Kept for the whole capture: a minimap stays where it is, even at a move where it happens to say
        // nothing (the same lines in it before and after).
        // A part that moves its own way is narrow (a minimap): when more than a quarter of the columns seem
        // to, it's the page itself that changed as it moved (fading in, loading), and none is set apart.
        let newlyApart = (0..<n).filter { k in
            guard !apartBefore.contains(k), !fixed[k] else { return false }
            let c = changes(k)
            return c.changed >= 16 && c.followed * 2 < c.changed
        }
        let apart = apartBefore.union(newlyApart.count * 4 <= n ? newlyApart : []).sorted()
        trace?("apart \(apart.count) columns")
        return Found(shift: d, top: head, bottom: bottom, left: leftPixels, right: rightPixels, leftOwn: leftOwn,
                     rightOwn: rightOwn, pinned: pinned, apart: apart, likeness: share)
    }
}

// MARK: - Assembly

/// A window, or the part of it chosen, put together from its pictures. One ScrollStitcher, until the
/// first move shows panels along the edges that stayed while the content moved between them (a list
/// of conversations beside one): from then on, one ScrollStitcher per column, each on its own pictures.
/// The panels may scroll too (Kanif scrolls them as well) or stay. Each column grows to its own end;
/// the shorter ones get blank rows, of their own background, above their bottom bar, so the bars line up.
final class ScrollAssembly {
    struct Part {
        let x: Int
        let width: Int
        let stitcher: ScrollStitcher
        let isMain: Bool
        /// A panel showing something of its own beside the rows that scroll (a menu): it stays a part.
        var showsOwn = false
    }

    let width: Int
    let frameHeight: Int
    private(set) var parts: [Part]
    /// The first picture, until the first move says whether there are panels.
    private var first: ScrollFrame?
    /// The first picture and every picture given since, while a panel may still turn out to be the page's
    /// own side (see `rejoin`): a few pictures at most.
    private let start: ScrollFrame
    private var history: [(frame: ScrollFrame, previous: ScrollFrame?, expected: Int?)]? = []
    /// The edges where a panel turned out to be the page's own side: no panel there any more.
    private var joined: (left: Bool, right: Bool) = (false, false)

    let scale: Int

    init(first: ScrollFrame, scale: Int = 2) {
        self.scale = scale
        width = first.width
        frameHeight = first.height
        parts = [Part(x: 0, width: first.width, stitcher: ScrollStitcher(first: first, scale: scale), isMain: true)]
        self.first = first
        start = first
    }

    /// Rule 5: a panel whose scrolling moved the page, and that shows nothing of its own beside the rows
    /// that scroll, is the page's own side (a margin): everything given so far is put together again
    /// without it. False for a panel showing something of its own (a site's fixed menu), or when too much
    /// was given since the start to do it again.
    func rejoin(_ x: Int) -> Bool {
        guard let given = history, parts.contains(where: { !$0.isMain && $0.x == x && !$0.showsOwn }) else { return false }
        if x == 0 { joined.left = true } else { joined.right = true }
        parts = [Part(x: 0, width: width, stitcher: ScrollStitcher(first: start, scale: scale), isMain: true)]
        first = start
        history = []
        for g in given {
            _ = add(g.frame, previous: g.previous, expected: g.expected.map { [parts[mainIndex].x: $0] } ?? [:])
        }
        return true
    }

    /// Every panel was tried: no part will join the content any more.
    func forgetHistory() { history = nil }

    var main: ScrollStitcher { parts.first { $0.isMain }!.stitcher }
    var mainIndex: Int { parts.firstIndex { $0.isMain }! }
    var height: Int { parts.map(\.stitcher.height).max() ?? frameHeight }
    var isFull: Bool { parts.contains { $0.stitcher.isFull } }

    /// What each part did with this picture, in the order of `parts`.
    /// `expected`: how far each part was moved, by its left edge, when known (see ScrollStitcher.add).
    func add(_ frame: ScrollFrame, previous: ScrollFrame? = nil, expected: [Int: Int] = [:], held: Double = 0,
             within: ClosedRange<Int>? = nil) -> [ScrollStitcher.Step] {
        if history != nil {
            if history!.count < 8 { history!.append((frame, previous, expected[parts[mainIndex].x])) } else { history = nil }
        }
        guard let first else {
            return parts.map { part in
                parts.count == 1 ? part.stitcher.add(frame, previous: previous, expected: expected[part.x], held: held, within: within)
                    : part.stitcher.add(Self.crop(frame, part.x, part.width), previous: previous.map { Self.crop($0, part.x, part.width) },
                                        expected: expected[part.x], held: held, within: within)
            }
        }
        let step = parts[0].stitcher.add(frame, previous: previous, expected: expected[0], held: held, within: within)
        guard case .added = step else { return [step] }
        self.first = nil
        let left = joined.left ? 0 : parts[0].stitcher.panels?.left ?? 0
        let right = joined.right ? 0 : parts[0].stitcher.panels?.right ?? 0
        guard left + right > 0 else {
            history = nil // no panel to try
            return [step]
        }
        let panels = parts[0].stitcher.panels
        var cuts: [(x: Int, width: Int, main: Bool, own: Bool)] = []
        if left > 0 { cuts.append((0, left, false, panels?.leftOwn ?? false)) }
        cuts.append((left, width - left - right, true, false))
        if right > 0 { cuts.append((width - right, right, false, panels?.rightOwn ?? false)) }
        parts = cuts.map { Part(x: $0.x, width: $0.width, stitcher: ScrollStitcher(first: Self.crop(first, $0.x, $0.width), scale: scale),
                                isMain: $0.main, showsOwn: $0.own) }
        history = nil // the panels aren't tried on their own while the content scrolls in one move
        return parts.map { $0.stitcher.add(Self.crop(frame, $0.x, $0.width), held: held, within: within) }
    }

    /// Whether the content's part of a picture could be placed now (see ScrollStitcher.canPlace).
    func canPlace(_ frame: ScrollFrame, previous: ScrollFrame? = nil) -> Bool {
        guard let part = parts.first(where: { $0.isMain }) else { return false }
        if parts.count == 1 { return part.stitcher.canPlace(frame, previous: previous) }
        return part.stitcher.canPlace(Self.crop(frame, part.x, part.width), previous: previous.map { Self.crop($0, part.x, part.width) })
    }

    /// See ScrollStitcher.settle: for each part that came back down.
    func settle(on frame: ScrollFrame) {
        for part in parts { part.stitcher.settle(on: parts.count == 1 ? frame : Self.crop(frame, part.x, part.width)) }
    }

    /// See ScrollStitcher.rest: the last picture, at rest, for each part.
    func rest(on frame: ScrollFrame) {
        for part in parts { part.stitcher.rest(on: parts.count == 1 ? frame : Self.crop(frame, part.x, part.width)) }
    }

    func image(colorSpace: CGColorSpace) -> CGImage? {
        if parts.count == 1 { return parts[0].stitcher.image(colorSpace: colorSpace) }
        let total = height, row = width * 4
        let line = main.footerStart
        var out = [UInt8](repeating: 0, count: total * row)
        out.withUnsafeMutableBytes { dst in
            for part in parts {
                let pixels = part.stitcher.pixels(total: total, footerFrom: part.isMain ? nil : line)
                let pr = part.width * 4
                pixels.withUnsafeBytes { src in
                    for y in 0..<min(total, pixels.count / pr) {
                        memcpy(dst.baseAddress! + y * row + part.x * 4, src.baseAddress! + y * pr, pr)
                    }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: width, height: total, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
                       space: colorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    static func crop(_ frame: ScrollFrame, _ x: Int, _ w: Int) -> ScrollFrame {
        var pixels = [UInt8](repeating: 0, count: w * frame.height * 4)
        pixels.withUnsafeMutableBytes { dst in
            frame.pixels.withUnsafeBytes { src in
                for y in 0..<frame.height {
                    memcpy(dst.baseAddress! + y * w * 4, src.baseAddress! + (y * frame.width + x) * 4, w * 4)
                }
            }
        }
        return ScrollFrame(width: w, height: frame.height, pixels: pixels)
    }
}
