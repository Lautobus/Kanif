import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation

// The parts of Scrolling Capture that only read pictures and decide: no window, no mouse, no app. Kanif runs
// them live (ScrollCapture); a recorded capture can be played again through them (the lab).

extension ScrollFrame {
    /// The part `crop` (pixels) of a picture of the window, as ScrollAssembly reads it.
    init?(buffer: CVPixelBuffer, crop: CGRect) {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bw = CVPixelBufferGetWidth(buffer), bh = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        let x0 = max(0, min(bw - 1, Int(crop.minX))), y0 = max(0, min(bh - 1, Int(crop.minY)))
        let w = max(1, min(bw - x0, Int(crop.width))), h = max(1, min(bh - y0, Int(crop.height)))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { dst in
            for y in 0..<h { memcpy(dst.baseAddress! + y * w * 4, base + (y0 + y) * stride + x0 * 4, w * 4) }
        }
        self.init(width: w, height: h, pixels: pixels)
    }
}

/// Joins the film as it comes, on its own queue: always the newest picture (those that came while it was
/// busy are skipped: each one overlaps the last one kept by far). Rule 4, with one change for a film: the
/// rows that come into view are kept once they've reached the middle of what scrolls, not as they appear at
/// the bottom, so that what fades in or loads as it comes into view has had time to show.
final class ScrollEngine: @unchecked Sendable {
    struct State {
        var height = 0, frameHeight = 1
        var full = false
        /// The last picture where the content had moved, and the last one placed (new rows or not).
        var lastMoved: Date?, lastPlaced: Date?
        /// Pictures in a row that couldn't be placed.
        var lostRun = 0
        var scrollingRows: Int?
        var pictures = 0, joined = 0, lost = 0
        /// How long joining a picture takes, on average (seconds): the scrolling never goes faster than
        /// what can be followed.
        var pace: Double = 0.02
        /// How far the content has moved since the start, in pixels.
        var travelled = 0
        /// Rows that reached where they're kept but still change (pixels): Kanif slows down for them.
        var heldBack = 0
        /// The share of what overlapped that looked alike at the last move: low, the page changes as it
        /// moves (fading in, loading), and Kanif slows down for it.
        var likeness = 1.0
        /// When the last picture placed was taken (host time; 0: the first picture, before any scrolling).
        var lastPlacedTakenAt: UInt64 = 0
    }

    /// Share of what scrolls on screen that rows travel up before they're kept.
    static let held = 0.5

    private let assembly: ScrollAssembly
    private let queue = DispatchQueue(label: "tools.kanif.scroll.join", qos: .userInitiated)
    private let lock = NSLock()
    private var pending: CMSampleBuffer?
    private var draining = false
    private var done = false
    private var _state = State()
    private let space: CGColorSpace?
    private let previewWidth: Int
    private var previewedRows = 0, previewPixels = 0
    /// The stitcher the preview follows: the content's, which changes once if panels are found beside it.
    private var previewSource: ObjectIdentifier?
    /// How far Kanif had scrolled, down less up (points), at a given host time, when it scrolls: a picture
    /// has moved from the last one placed by about what Kanif scrolled between the moments both were taken.
    var scrolledAt: ((UInt64) -> CGFloat)?
    /// When the last picture placed was taken: 0 for the first one, taken before Kanif scrolled at all.
    private var lastPlacedTakenAt: UInt64 = 0
    private let scale: Int

    /// The newest rows of the content, shrunk for the preview, on the main thread; `true`: start again
    /// (the content was found to be narrower than the whole part).
    var onPreview: (@MainActor (CGImage, Bool) -> Void)?
    let crop: CGRect

    init(first: ScrollFrame, scale: Int, space: CGColorSpace?, previewWidth: Int, crop: CGRect) {
        assembly = ScrollAssembly(first: first, scale: scale)
        self.scale = scale
        self.space = space
        self.previewWidth = previewWidth
        self.crop = crop
        _state.height = first.height
        _state.frameHeight = first.height
    }

    var state: State { lock.withLock { _state } }
    var travelled: Int { queue.sync { assembly.main.travelled } }

    /// A picture of the film: kept as the newest, joined as soon as the queue is free.
    func offer(_ sample: CMSampleBuffer) {
        lock.lock()
        guard !done else { lock.unlock(); return }
        pending = sample
        _state.pictures += 1
        let start = !draining
        draining = true
        lock.unlock()
        if start { queue.async { self.drain() } }
    }

    private func drain() {
        while true {
            lock.lock()
            guard let sample = pending, !done else {
                draining = false
                lock.unlock()
                return
            }
            pending = nil
            lock.unlock()
            guard let buffer = sample.imageBuffer, let frame = ScrollFrame(buffer: buffer, crop: crop) else { continue }
            join(frame, takenAt: CMClockConvertHostTimeToSystemUnits(sample.presentationTimeStamp))
        }
    }

    /// Replay: a picture joined now, on the caller's thread, as `offer` would on the queue.
    func joinNow(_ frame: ScrollFrame, takenAt: UInt64) {
        queue.sync { join(frame, takenAt: takenAt) }
    }

    /// Lab: each picture joined (when it was taken) and what was made of it.
    var onJoined: ((UInt64, ScrollStitcher.Step) -> Void)?
    /// What time it is (a replay gives the time of the picture being joined).
    var clock: () -> Date = Date.init

    private func join(_ frame: ScrollFrame, takenAt: UInt64) {
        guard frame.width == assembly.width, frame.height == assembly.frameHeight else { return }
        let began = Date()
        // How far the content can have moved since the last picture placed: about what Kanif scrolled
        // between the moments both were taken, from half as much to half as much again (an app may scroll a
        // little more or less than it's sent, and draws a moment after), 60 points either way. A page whose
        // rows repeat (a log, a table, a list) offers other places that look right, a period away.
        var within: ClosedRange<Int>?
        if let scrolledAt {
            let between: CGFloat = scrolledAt(takenAt) - scrolledAt(lastPlacedTakenAt)
            let low: CGFloat = min(between * 0.5, between * 1.5) - 60, high: CGFloat = max(between * 0.5, between * 1.5) + 60
            within = Int(low * CGFloat(scale))...Int(high * CGFloat(scale))
        }
        let steps = assembly.add(frame, held: Self.held, within: within)
        if case .added = steps[assembly.mainIndex] { lastPlacedTakenAt = takenAt }
        let placedAt = lastPlacedTakenAt
        let took = Date().timeIntervalSince(began)
        let now = clock()
        let step = steps[assembly.mainIndex]
        lock.withLock {
            switch step {
            case .added, .small, .back:
                _state.lastMoved = now
                _state.lastPlaced = now
                _state.lostRun = 0
                _state.joined += 1
            case .still:
                _state.lastPlaced = now
                _state.lostRun = 0
            case .lost:
                _state.lastMoved = now
                _state.lostRun += 1
                _state.lost += 1
            }
            _state.pace = _state.pace * 0.8 + took * 0.2
            _state.travelled = assembly.main.travelled
            _state.heldBack = assembly.main.heldBack
            _state.likeness = assembly.main.likeness
            _state.lastPlacedTakenAt = placedAt
            _state.height = assembly.height
            _state.full = assembly.isFull
            _state.scrollingRows = assembly.main.scrollingRows
        }
        onJoined?(takenAt, step)
        if case .added = step { updatePreview() }
    }

    /// The last picture, at rest: joined, then the tall picture.
    func finish(on last: ScrollFrame?, space: CGColorSpace) async -> CGImage? {
        lock.withLock { done = true; pending = nil }
        return await withCheckedContinuation { continuation in
            queue.async {
                if let last, last.width == self.assembly.width, last.height == self.assembly.frameHeight {
                    self.assembly.rest(on: last)
                }
                continuation.resume(returning: self.assembly.image(colorSpace: space))
            }
        }
    }

    private func updatePreview() {
        let stitcher = assembly.main
        var restart = false
        if previewSource != ObjectIdentifier(stitcher) {
            restart = previewSource != nil
            previewSource = ObjectIdentifier(stitcher)
            previewedRows = 0
            previewPixels = 0
        }
        let kept = stitcher.keptRows
        let target = Int((Double(kept) * Double(previewWidth) / Double(stitcher.width)).rounded())
        let height = target - previewPixels
        // A slice every 40 preview pixels or so: not one image per picture of the film.
        guard height >= 40 || (height > 0 && previewPixels == 0), kept > previewedRows else { return }
        guard let image = Self.scaled(stitcher.keptPixels(from: previewedRows), width: stitcher.width, rows: kept - previewedRows,
                                      toWidth: previewWidth, height: height, space: space) else { return }
        previewedRows = kept
        previewPixels = target
        let onPreview = self.onPreview
        DispatchQueue.main.async { MainActor.assumeIsolated { onPreview?(image, restart) } }
    }

    static func scaled(_ pixels: ArraySlice<UInt8>, width: Int, rows: Int, toWidth pw: Int, height: Int?,
                       space: CGColorSpace?) -> CGImage? {
        let space = space ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard rows > 0, let provider = CGDataProvider(data: Data(pixels) as CFData),
              let source = CGImage(width: width, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                   space: space, bitmapInfo: info, provider: provider, decode: nil,
                                   shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let ph = height ?? max(1, Int((Double(rows) * Double(pw) / Double(width)).rounded()))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: info.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: pw, height: ph))
        return ctx.makeImage()
    }
}


/// How Kanif drives the scrolling from what the film shows (rules 3, 6 and 7), apart from the windows and
/// the mouse, so that a recorded capture can be played again through it:
/// - cruise: as fast as asked, never more than a fifth of what scrolls on screen per picture joined;
///   slower while the page changes as it moves (rows waiting to settle, what overlaps looking less alike),
///   never to a stop (a page that stops sends no new picture);
/// - a picture it can't place: it holds still; still lost 0.5 s later, it goes back up slowly until it
///   finds its place again, then goes on at half speed for a moment;
/// - the end: with the wheel, the content no longer follows what's sent; the bar at its end and the
///   content still; or nothing moved for 3 s.
struct ScrollSteering {
    enum Decision: Equatable {
        case go(CGFloat)
        /// You have the mouse (the wheel waits for it).
        case mouse
        case end(String, lost: Bool)
        case keep
    }
    enum Mode { case cruise, hold(Date), back(Date) }
    var mode = Mode.cruise
    var started = Date()
    /// Until when it goes at half speed, after getting lost.
    var slowUntil = Date.distantPast
    /// The wheel: what was sent and how far the content had moved, at each look (the last second); how far
    /// it moves for what's sent while it scrolls freely (over 0.2 s); looks in a row where it moved far less.
    var looks: [(at: Date, sent: CGFloat, travelled: Int)] = []
    var follows: [CGFloat] = []
    var resisting = 0
    /// How far the content moves for what's sent, scrolling freely (the median of what was seen).
    var ratio: CGFloat? {
        guard follows.count >= 4 else { return nil }
        return follows.sorted()[follows.count / 2]
    }

    /// `wanted`: points a second asked for; `part`: the part's height, points.
    /// `ahead`: how far Kanif has scrolled, both ways, since the last picture placed was taken (points).
    mutating func step(now: Date, state: ScrollEngine.State, wanted: CGFloat, part: CGFloat, scale: CGFloat, wheel: Bool,
                       sentForward: CGFloat, barAtEnd: Bool, mouseTaken: Bool, ahead: CGFloat? = nil) -> Decision {
        let scrollingPoints = CGFloat(state.scrollingRows ?? Int(part * scale)) / scale
        let cruise = min(wanted, scrollingPoints * 0.2 / CGFloat(max(0.004, state.pace)))
        let sinceStart = now.timeIntervalSince(started)
        let lastMoved = max(state.lastMoved ?? .distantPast, started)
        switch mode {
        case .cruise:
            if mouseTaken {
                started = now
                return .mouse
            }
            if wheel {
                looks.append((now, sentForward, state.travelled))
                looks.removeAll { now.timeIntervalSince($0.at) > 1 }
                // Over the last 0.2 s: pictures are joined a moment after they're sent, sometimes a few at once.
                let before = looks.last { now.timeIntervalSince($0.at) >= 0.2 }
                let sentNow = before.map { sentForward - $0.sent } ?? 0
                let movedNow = before.map { CGFloat(state.travelled - $0.travelled) / scale } ?? 0
                if sentNow > 40, movedNow >= 0, state.lostRun == 0 {
                    let follows = movedNow / sentNow
                    if let usual = ratio, follows < usual / 3 {
                        resisting += 1
                        if resisting >= 2 { return .end("the content no longer follows: \(follows) for \(usual)", lost: false) }
                    } else {
                        resisting = 0
                        if sinceStart > 0.4 { self.follows.append(follows) }
                    }
                }
            }
            // The end without the wheel: the bar at its end and the content still. With the wheel, before its
            // usual ratio is known (a short page): nothing moved for 0.9 s. In any case, nothing moved for 3 s.
            // A window that stops drawing for a moment (a page busy loading) isn't the end: the bar says it,
            // or, with the wheel, the content not following what's sent.
            let still = now.timeIntervalSince(lastMoved)
            if barAtEnd && still > 0.25 || wheel && ratio == nil && still > 0.9 || still > 3 {
                return .end("still \(still) bar at end \(barAtEnd)", lost: false)
            }
            // Lost for longer than a third of what scrolls on screen takes to pass: hold still.
            if state.lostRun > 0, let placed = state.lastPlaced, now.timeIntervalSince(placed) > Double(scrollingPoints * 0.35 / cruise) {
                mode = .hold(now)
                return .go(0)
            }
            let rowsWaiting = Double(state.heldBack) / Double(max(1, state.scrollingRows ?? 1))
            let forRows = rowsWaiting > 0.1 ? max(0.15, 1 - (rowsWaiting - 0.1) * 3) : 1
            let forLikeness = min(1, max(0.15, (state.likeness - 0.55) / 0.30))
            // Never further than the film has seen: from a sixth of what scrolls on screen scrolled since the
            // last picture placed was taken, slower, to a stop at a third (a window that stops drawing for a
            // moment, a page busy loading: the next picture would be too far to join).
            let forFilm = ahead.map { max(0, min(1, (scrollingPoints / 3 - $0) / (scrollingPoints / 6))) } ?? 1
            return .go(cruise * (now < slowUntil ? 0.5 : 1) * CGFloat(min(forRows, forLikeness, forFilm)))
        case .hold(let since):
            if state.lostRun == 0 {
                mode = .cruise
                slowUntil = now.addingTimeInterval(1.5)
                return .keep
            }
            if now.timeIntervalSince(since) > 0.5 {
                mode = .back(now)
                return .go(-cruise / 3)
            }
            return .keep
        case .back(let since):
            if state.lostRun == 0 {
                mode = .cruise
                slowUntil = now.addingTimeInterval(1.5)
                return .go(0)
            }
            if now.timeIntervalSince(since) > 2.5 { return .end("lost", lost: true) }
            return .keep
        }
    }
}
