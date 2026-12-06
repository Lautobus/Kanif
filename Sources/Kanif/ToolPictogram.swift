import SwiftUI

// Kanif's own pictograms, drawn in code: no SF Symbol, whose licence forbids them in app icons
// (the tool apps take their Dock icon from these tiles). Chosen one by one from two directions,
// outline and solid; the generator that drew both is kept in kanif-icones/source/set.swift.
// Coordinates are in the 48 pt tile, y down.

/// What a tool's tile shows: the steel pictogram and the detail in the category color.
struct IconDrawing {
    /// Drawn in steel, in order: a cut takes away what is already there, a later fill comes back.
    enum Op {
        case fill(Path), stroke(Path, StrokeStyle), faint(Path, Double), cut(Path), cutStroke(Path, StrokeStyle)
    }
    private(set) var steel: [Op] = []
    private(set) var accentFills: [Path] = []
    private(set) var accentStrokes: [(Path, StrokeStyle)] = []
    /// The steel gradient runs from the top of the pictogram to its bottom, whatever its height.
    private(set) var top: CGFloat = 12
    private(set) var bottom: CGFloat = 36

    init(_ spec: IconSpec) {
        switch spec.pictogram {
        case .area: area()
        case .window: window()
        case .display(let glass): display(glass)
        case .video: video()
        case .photo: photo()
        case .eyedropper: eyedropper()
        case .cup: cup()
        case .eye: eye()
        case .moon: moon()
        }
        switch spec.mark {
        case .crosshair: crosshair()
        case .closeButton: accentFills.append(circle(windowDots[0], 1.25))
        case .paperclip: paperclip()
        case .textLines: textLines()
        case .none: break
        }
    }

    private mutating func fill(_ p: Path) { steel.append(.fill(p)) }
    private mutating func stroke(_ p: Path, _ s: StrokeStyle = line()) { steel.append(.stroke(p, s)) }
    private mutating func cut(_ p: Path) { steel.append(.cut(p)) }
    private mutating func cutStroke(_ p: Path, _ s: StrokeStyle) { steel.append(.cutStroke(p, s)) }
    private mutating func span(_ top: CGFloat, _ bottom: CGFloat) { self.top = top; self.bottom = bottom }
}

// MARK: Pictograms

/// The card the area, window, video and photo share.
private let card = CGRect(x: 11.2, y: 13.9, width: 25.6, height: 20.2)
private let cardR: CGFloat = 5
/// The steel line.
private let L: CGFloat = 2.2
private let cardOutline = rr(card.insetBy(dx: L / 2, dy: L / 2), cardR - L / 2)
private let titleBar: CGFloat = 6.4
private let windowDots = (0..<3).map { pt(card.minX + 4.7 + CGFloat($0) * 3.6, card.minY + 3.3) }
private let screenR = CGRect(x: 10.8, y: 12.7, width: 26.4, height: 17.6)

private extension IconDrawing {
    /// A selected area: a fine dashed frame held by four solid handles.
    mutating func area() {
        let r = card.insetBy(dx: 2.4, dy: 2.4)
        stroke(rr(r, 0.6), StrokeStyle(lineWidth: 1.3, lineCap: .butt, dash: [2.3, 1.9], dashPhase: 1.2))
        for c in [pt(r.minX, r.minY), pt(r.maxX, r.minY), pt(r.maxX, r.maxY), pt(r.minX, r.maxY)] {
            fill(rr(CGRect(x: c.x - 2.6, y: c.y - 2.6, width: 5.2, height: 5.2), 1.3))
        }
        span(card.minY, card.maxY)
    }

    /// A window: its outline and a solid title bar, with its three buttons cut out.
    mutating func window() {
        stroke(cardOutline)
        fill(uneven(CGRect(x: card.minX, y: card.minY, width: card.width, height: titleBar), tl: cardR, tr: cardR, br: 0, bl: 0))
        for d in windowDots { cut(circle(d, 1.25)) }
        span(card.minY, card.maxY)
    }

    /// A display, its neck and its foot; the glass faintly steel, or in the category color.
    mutating func display(_ glass: Pictogram.Glass) {
        fill(poly([pt(21.7, screenR.maxY - 0.5), pt(26.3, screenR.maxY - 0.5), pt(26.9, 33.7), pt(21.1, 33.7)], close: true))
        fill(rr(CGRect(x: 16.4, y: 33.3, width: 15.2, height: 2.1), 1.05))
        stroke(rr(screenR.insetBy(dx: L / 2, dy: L / 2), 3.6 - L / 2))
        let inner = rr(screenR.insetBy(dx: L, dy: L), 1.4)
        switch glass {
        case .faint: steel.append(.faint(inner, 0.32))
        case .accent: accentFills.append(inner)
        }
        span(screenR.minY, 35.4)
    }

    /// A video: the card with a play triangle.
    mutating func video() {
        let h = card.height * 0.40, w = h * 0.9
        let cx = card.midX + w * 0.1, cy = card.midY
        let play = poly([pt(cx - w / 2, cy - h / 2), pt(cx + w / 2, cy), pt(cx - w / 2, cy + h / 2)], close: true)
        stroke(cardOutline)
        fill(play)
        stroke(play, line(1.6))
        span(card.minY, card.maxY)
    }

    /// A photo: the card with two hills and a sun.
    mutating func photo() {
        let r = card.insetBy(dx: L, dy: L)
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { pt(r.minX + r.width * x, r.minY + r.height * y) }
        var hills = Path()
        hills.move(to: at(0.46, 1.1))
        hills.addQuadCurve(to: at(0.74, 0.56), control: at(0.60, 0.56))
        hills.addQuadCurve(to: at(1.1, 0.86), control: at(0.90, 0.56))
        hills.addLine(to: at(1.1, 1.1)); hills.closeSubpath()
        hills.move(to: at(-0.1, 1.1)); hills.addLine(to: at(-0.1, 0.86))
        hills.addQuadCurve(to: at(0.34, 0.40), control: at(0.15, 0.40))
        hills.addQuadCurve(to: at(0.80, 1.1), control: at(0.54, 0.40))
        hills.closeSubpath()
        stroke(cardOutline)
        fill(hills.intersection(rr(r, cardR - L)))
        fill(circle(at(0.75, 0.27), 2.1))
        span(card.minY, card.maxY)
    }

    /// An eyedropper turned 45° up to the right: a long straight glass tube that narrows only at
    /// its tip, a collar, a small round bulb; a drop of the category color on its tip.
    mutating func eyedropper() {
        let tip = pt(16.0, 32.0)
        // Drawn along its own axis, x from the tip, then turned.
        let t = CGAffineTransform(translationX: tip.x, y: tip.y).rotated(by: -.pi / 4)
        let tubeEnd: CGFloat = 15.6, collarW: CGFloat = 3.2, collarH: CGFloat = 8.4
        let collarEnd = tubeEnd + collarW
        var tube = Path()
        tube.move(to: pt(0.9, -0.8)); tube.addLine(to: pt(5.0, -2.0)); tube.addLine(to: pt(tubeEnd, -2.0))
        tube.addLine(to: pt(tubeEnd, 2.0)); tube.addLine(to: pt(5.0, 2.0)); tube.addLine(to: pt(0.9, 0.8))
        arc(pt(0.9, 0), 0.8, 90, 270, into: &tube, move: false)
        tube.closeSubpath()
        stroke(tube.applying(t), line(1.8))
        fill(rr(CGRect(x: tubeEnd, y: -collarH / 2, width: collarW, height: collarH), 1.2).applying(t))
        fill(roundBulb(from: collarEnd, center: collarEnd + 5.3, r: 3.8, neck: 2.1).applying(t))
        cut(Path(CGRect(x: collarEnd - 0.5, y: -5.0, width: 1.0, height: 10.0)).applying(t))
        let drop = pt(tip.x - 1.3, tip.y + 1.3)
        cut(circle(drop, 4.7))
        accentFills.append(circle(drop, 3.4))
        span(12, 34)
    }

    /// A solid cup on its saucer, with a ring for a handle; three wisps of steam in the category color.
    mutating func cup() {
        fill(uneven(CGRect(x: 13.0, y: 21.8, width: 17.4, height: 11.2), tl: 1.2, tr: 1.2, br: 6.4, bl: 6.4))
        stroke(circle(pt(31.4, 26.4), 3.0))
        fill(rr(CGRect(x: 11.6, y: 34.0, width: 23.8, height: 2.1), 1.05))
        for x in [17.6, 21.7, 25.8] as [CGFloat] {
            var wisp = Path()
            for i in 0...24 {
                let f = CGFloat(i) / 24
                let q = pt(x + 1.1 * CGFloat(sin(Double(f) * 2 * .pi)), 19.8 - f * 7.4)
                i == 0 ? wisp.move(to: q) : wisp.addLine(to: q)
            }
            accentStrokes.append((wisp, line(1.9)))
        }
        span(21.8, 36.1)
    }

    /// A solid eye with its pupil, struck through in the category color.
    mutating func eye() {
        var almond = Path()
        almond.move(to: pt(9.6, 24))
        almond.addCurve(to: pt(38.4, 24), control1: pt(15.0, 15.0), control2: pt(33.0, 15.0))
        almond.addCurve(to: pt(9.6, 24), control1: pt(33.0, 33.0), control2: pt(15.0, 33.0))
        almond.closeSubpath()
        fill(almond)
        cut(circle(pt(24, 24), 5.0))
        fill(circle(pt(24, 24), 2.6))
        let slash = poly([pt(14.6, 14.2), pt(33.4, 33.8)])
        cutStroke(slash, line(5.8))
        accentStrokes.append((slash, line()))
        span(16, 32)
    }

    /// A solid crescent low on the left and three thin z's in the category color: the big one on
    /// top, a middle one down to its right, the small one back left in the crescent's hollow.
    mutating func moon() {
        fill(crescent(pt(20.8, 26.6), 9.2, pt(26.93, 20.66), 7.86))
        for (x, y, s) in [(27.6, 14.15, 4.0), (33.2, 18.85, 3.2), (28.5, 22.9, 2.6)] as [(CGFloat, CGFloat, CGFloat)] {
            let l = x - s / 2, r = x + s / 2, t = y - s / 2, b = y + s / 2
            accentStrokes.append((poly([pt(l, t), pt(r, t), pt(l, b), pt(r, b)]), line(1.3)))
        }
        span(17.4, 35.8)
    }
}

// MARK: Marks (the detail in the category color, cut out of the steel under it)

private extension IconDrawing {
    /// "Aim here": a cross at the corner of the area.
    mutating func crosshair() {
        var p = Path()
        p.move(to: pt(33.0, 35.0)); p.addLine(to: pt(41.0, 35.0))
        p.move(to: pt(37.0, 31.0)); p.addLine(to: pt(37.0, 39.0))
        cutStroke(p, line(5.8))
        accentStrokes.append((p, line(2.4)))
    }

    /// "Copied": a paperclip on the top right corner.
    mutating func paperclip() {
        var p = Path()
        p.move(to: pt(-0.9, -2.0)); p.addLine(to: pt(-0.9, 3.4))
        arc(pt(0.8, 3.4), 1.7, 180, 0, into: &p, move: false)
        p.addLine(to: pt(2.5, -3.9))
        arc(pt(-0.1, -3.9), 2.6, 0, -180, into: &p, move: false)
        p.addLine(to: pt(-2.7, 4.9))
        let clip = p.applying(CGAffineTransform(translationX: 35.0, y: 15.4).rotated(by: 40 * .pi / 180))
        cutStroke(clip, line(4.4))
        accentStrokes.append((clip, line(1.7)))
    }

    /// Three lines of text inside the area, clear of its handles.
    mutating func textLines() {
        for (y, w) in [(20.0, 12.0), (24.0, 8.4), (28.0, 10.2)] as [(CGFloat, CGFloat)] {
            accentStrokes.append((poly([pt(18.0, y), pt(18.0 + w, y)]), line()))
        }
    }
}

// MARK: Rendering

/// The pictogram over the tile: steel masked by the drawing, the category color on top.
struct PictogramView: View {
    let drawing: IconDrawing
    let accent: Color

    var body: some View {
        ZStack {
            Rectangle()
                .fill(LinearGradient(colors: KanifColor.steel,
                                     startPoint: UnitPoint(x: 0.5, y: drawing.top / 48),
                                     endPoint: UnitPoint(x: 0.5, y: drawing.bottom / 48)))
                .mask(steelMask)
            ForEach(drawing.accentFills.indices, id: \.self) { drawing.accentFills[$0].fill(accent) }
            ForEach(drawing.accentStrokes.indices, id: \.self) { i in
                drawing.accentStrokes[i].0.stroke(accent, style: drawing.accentStrokes[i].1)
            }
        }
        .frame(width: 48, height: 48)
    }

    private var steelMask: some View {
        ZStack {
            ForEach(drawing.steel.indices, id: \.self) { i in
                switch drawing.steel[i] {
                case .fill(let p): p.fill(.white)
                case .stroke(let p, let s): p.stroke(.white, style: s)
                case .faint(let p, let o): p.fill(.white.opacity(o))
                case .cut(let p): p.fill(.white).blendMode(.destinationOut)
                case .cutStroke(let p, let s): p.stroke(.white, style: s).blendMode(.destinationOut)
                }
            }
        }
        .frame(width: 48, height: 48)
        .compositingGroup()
    }
}

/// What the corner dot says, in white: nothing for a recording, an arrow down, two arrows going round.
struct BadgeGlyph: View {
    let badge: IconBadge

    var body: some View {
        switch badge {
        case .record:
            EmptyView()
        case .download:
            DownArrow()
                .stroke(.white, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                .frame(width: 9, height: 9)
        case .convert:
            ZStack {
                CycleArcs().stroke(.white, style: StrokeStyle(lineWidth: 1.45, lineCap: .round))
                CycleHeads().fill(.white)
                CycleHeads().stroke(.white, style: StrokeStyle(lineWidth: 0.5, lineJoin: .round))
            }
            .frame(width: 11, height: 11)
        }
    }
}

private struct DownArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let c = pt(rect.midX, rect.midY)
        var p = Path()
        p.move(to: pt(c.x, c.y - 3.2)); p.addLine(to: pt(c.x, c.y + 3.0))
        p.move(to: pt(c.x - 2.7, c.y + 0.4)); p.addLine(to: pt(c.x, c.y + 3.1)); p.addLine(to: pt(c.x + 2.7, c.y + 0.4))
        return p
    }
}

private let cycleR: CGFloat = 3.4
private let cycleArcs: [(Double, Double)] = [(205, 330), (25, 150)]

private struct CycleArcs: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for (from, to) in cycleArcs { arc(pt(rect.midX, rect.midY), cycleR, from, to, into: &p) }
        return p
    }
}

/// The arrowheads at the end of each arc, pointing along it.
private struct CycleHeads: Shape {
    func path(in rect: CGRect) -> Path {
        let c = pt(rect.midX, rect.midY)
        var p = Path()
        for (_, to) in cycleArcs {
            let a = to * .pi / 180
            let base = pt(c.x + cycleR * CGFloat(cos(a)), c.y + cycleR * CGFloat(sin(a)))
            let dir = pt(CGFloat(-sin(a)), CGFloat(cos(a))), out = pt(CGFloat(cos(a)), CGFloat(sin(a)))
            p.move(to: pt(base.x + dir.x * 1.9, base.y + dir.y * 1.9))
            p.addLine(to: pt(base.x + out.x * 1.55, base.y + out.y * 1.55))
            p.addLine(to: pt(base.x - out.x * 1.55, base.y - out.y * 1.55))
            p.closeSubpath()
        }
        return p
    }
}

// MARK: Geometry

private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
private func line(_ width: CGFloat = L) -> StrokeStyle { StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
private func rr(_ r: CGRect, _ radius: CGFloat) -> Path {
    RoundedRectangle(cornerRadius: max(radius, 0), style: .continuous).path(in: r)
}
private func uneven(_ r: CGRect, tl: CGFloat, tr: CGFloat, br: CGFloat, bl: CGFloat) -> Path {
    UnevenRoundedRectangle(topLeadingRadius: tl, bottomLeadingRadius: bl, bottomTrailingRadius: br,
                           topTrailingRadius: tr, style: .continuous).path(in: r)
}
private func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
}
private func poly(_ points: [CGPoint], close: Bool = false) -> Path {
    var p = Path()
    p.move(to: points[0])
    points.dropFirst().forEach { p.addLine(to: $0) }
    if close { p.closeSubpath() }
    return p
}

/// Samples an arc (degrees; y is down, so angles turn clockwise on screen).
private func arc(_ c: CGPoint, _ r: CGFloat, _ from: Double, _ to: Double, into p: inout Path, move: Bool = true) {
    let n = max(8, Int(abs(to - from) / 6))
    for i in 0...n {
        let a = (from + (to - from) * Double(i) / Double(n)) * .pi / 180
        let q = CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
        (i == 0 && move) ? p.move(to: q) : p.addLine(to: q)
    }
}

/// The eyedropper's bulb, along its own axis: a short neck out of the collar that swells into a
/// ball, joined by a curve tangent to both.
private func roundBulb(from x0: CGFloat, center cx: CGFloat, r: CGFloat, neck: CGFloat) -> Path {
    let c = pt(cx, 0), join = 225.0
    let a = join * .pi / 180
    let onBall = pt(c.x + r * CGFloat(cos(a)), c.y + r * CGFloat(sin(a)))
    let tangent = pt(CGFloat(-sin(a)), CGFloat(cos(a)))
    // Where the ball's tangent at the join meets the neck's edge: the curve's control point.
    let t = (onBall.y + neck) / tangent.y
    let ctrl = pt(onBall.x - tangent.x * t, -neck)
    let start = pt(ctrl.x - 0.9, -neck)
    var p = Path()
    p.move(to: pt(x0, -neck)); p.addLine(to: start)
    p.addQuadCurve(to: onBall, control: ctrl)
    arc(c, r, join, 360 + (360 - join), into: &p, move: false)
    p.addQuadCurve(to: pt(start.x, neck), control: pt(ctrl.x, neck))
    p.addLine(to: pt(x0, neck)); p.closeSubpath()
    return p
}

/// A crescent: the part of one circle outside another.
private func crescent(_ c1: CGPoint, _ r1: CGFloat, _ c2: CGPoint, _ r2: CGFloat) -> Path {
    let dx = c2.x - c1.x, dy = c2.y - c1.y, d = sqrt(dx * dx + dy * dy)
    let a = (r1 * r1 - r2 * r2 + d * d) / (2 * d), h = sqrt(r1 * r1 - a * a)
    let px = c1.x + a * dx / d, py = c1.y + a * dy / d
    let i1 = pt(px + h * dy / d, py - h * dx / d), i2 = pt(px - h * dy / d, py + h * dx / d)
    func angle(_ c: CGPoint, _ p: CGPoint) -> Double { atan2(Double(p.y - c.y), Double(p.x - c.x)) * 180 / .pi }
    func between(_ x: Double, _ s: Double, _ e: Double) -> Bool { var t = x; while t < s { t += 360 }; return t <= e }
    // Outer arc on circle 1, from i1 to i2, the way that stays away from circle 2.
    let a1 = angle(c1, i1)
    var a2 = angle(c1, i2)
    if a2 < a1 { a2 += 360 }
    if between(angle(c1, c2), a1, a2) { a2 -= 360 }
    var p = Path()
    arc(c1, r1, a1, a2, into: &p)
    // Inner arc on circle 2, from i2 back to i1, the way inside circle 1.
    let b1 = angle(c2, i2)
    var b2 = angle(c2, i1)
    if b2 < b1 { b2 += 360 }
    if !between(angle(c2, c1), b1, b2) { b2 -= 360 }
    arc(c2, r2, b1, b2, into: &p, move: false)
    p.closeSubpath()
    return p
}
