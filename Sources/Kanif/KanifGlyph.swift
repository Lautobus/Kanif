import AppKit

/// Kanif's mark: a pocket knife ("canif") in a Z — diagonal handle with two rivets, one blade out at
/// each end (top one pointing left, bottom one pointing right).
/// Solid in one color for the menu bar and the panel header, colored for the app icon.
enum KanifGlyph {
    /// One-color glyph of `size` points, rendered at `scale`× in its own bitmap (the rivet holes and the
    /// gap around the handle are cut out of the glyph only, never out of what it is drawn on).
    static func image(size: CGFloat, color: NSColor = .black, scale: CGFloat = 3) -> NSImage {
        render(size: size, scale: scale) { draw(in: $0, style: .solid(color)) }
    }

    /// Colored glyph (red handle, steel blades) for the app icon.
    static func coloredImage(size: CGFloat, scale: CGFloat = 1) -> NSImage {
        render(size: size, scale: scale) { draw(in: $0, style: .colored) }
    }

    /// Template image for the menu bar (macOS colors it for light or dark menu bars).
    static var menuBarImage: NSImage { menuBarImage(badged: false) }

    /// Where the update dot sits on the 18-point menu bar icon: its top right corner (origin at the
    /// bottom left).
    static let updateDot = CGRect(x: 12.25, y: 12.25, width: 5.75, height: 5.75)

    /// `badged`: a new version of Kanif is waiting (see Updates). The glyph keeps a thin gap where
    /// the update dot goes; the dot itself is `MenuBarUpdateDot`, in red, over the icon. The image
    /// stays a template either way, so macOS still colors the knife for light and dark menu bars.
    static func menuBarImage(badged: Bool) -> NSImage {
        let glyph = image(size: 18)
        guard badged else {
            glyph.isTemplate = true
            glyph.accessibilityDescription = "Kanif"
            return glyph
        }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            glyph.draw(in: rect)
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSBezierPath(ovalIn: updateDot.insetBy(dx: -1.25, dy: -1.25)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Kanif, update available"
        return image
    }

    /// Developer aid (`--render-menu-bar-icon file.png`): the menu bar icon, without and with the
    /// update dot, on a light and a dark menu bar, enlarged 6×.
    static func renderMenuBarIcons(to path: String) {
        let zoom: CGFloat = 6, cell: CGFloat = 30
        let size = NSSize(width: cell * 2 * zoom, height: cell * 2 * zoom)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let bars: [(NSColor, NSColor)] = [(NSColor(white: 0.93, alpha: 1), .black), (NSColor(white: 0.16, alpha: 1), .white)]
        for (row, (background, ink)) in bars.enumerated() {
            let y = size.height - CGFloat(row + 1) * cell * zoom
            background.setFill()
            NSRect(x: 0, y: y, width: size.width, height: cell * zoom).fill()
            for (column, badged) in [false, true].enumerated() {
                let icon = menuBarImage(badged: badged)
                let frame = NSRect(x: (CGFloat(column) * cell + 6) * zoom, y: y + 6 * zoom, width: 18 * zoom, height: 18 * zoom)
                let tinted = NSImage(size: frame.size, flipped: false) { rect in
                    icon.draw(in: rect)
                    ink.set()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: frame)
                if badged {
                    NSAppearance(named: row == 0 ? .aqua : .darkAqua)?.performAsCurrentDrawingAppearance {
                        MenuBarUpdateDot.color.setFill()
                        NSBezierPath(ovalIn: NSRect(x: frame.minX + updateDot.minX * zoom, y: frame.minY + updateDot.minY * zoom,
                                                    width: updateDot.width * zoom, height: updateDot.height * zoom)).fill()
                    }
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Developer aid (`--snapshot-menu-bar`): a view as it draws itself (the status item's button,
    /// with the update dot), on a mid gray, enlarged 6×.
    static func snapshot(_ view: NSView, to path: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let drawn = NSImage(size: view.bounds.size)
        drawn.addRepresentation(rep)
        let zoom: CGFloat = 6
        let size = NSSize(width: view.bounds.width * zoom, height: view.bounds.height * zoom)
        guard let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        NSGraphicsContext.current?.imageInterpolation = .none
        NSColor(white: 0.5, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        drawn.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        try? out.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    // MARK: Drawing

    private enum Style {
        case solid(NSColor)
        case colored
    }

    private static func render(size: CGFloat, scale: CGFloat, _ drawing: (CGRect) -> Void) -> NSImage {
        let pixels = Int((size * scale).rounded())
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            return NSImage(size: NSSize(width: size, height: size))
        }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        drawing(CGRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        return image
    }

    /// Shapes in a 24×24 design space, y up.
    private static func shapes() -> (handle: NSBezierPath, blades: [NSBezierPath], rivets: [NSBezierPath]) {
        var tilt = AffineTransform(translationByX: 12, byY: 12)
        tilt.rotate(byDegrees: 45)
        let handle = NSBezierPath(roundedRect: NSRect(x: -11.2, y: -3.7, width: 22.4, height: 7.4), xRadius: 3.7, yRadius: 3.7)
        handle.transform(using: tilt)

        // Like a Swiss Army knife, two blades that do different jobs.
        // Cutting blade: straight spine, curved edge, tip on the left. Its base hides under the handle.
        let top = NSBezierPath()
        top.move(to: CGPoint(x: 18.5, y: 21.7))
        top.line(to: CGPoint(x: 6.2, y: 21.7))
        top.curve(to: CGPoint(x: 1.5, y: 18.6), controlPoint1: CGPoint(x: 3.4, y: 21.7), controlPoint2: CGPoint(x: 1.5, y: 20.3))
        top.curve(to: CGPoint(x: 12, y: 16.1), controlPoint1: CGPoint(x: 4.6, y: 16.7), controlPoint2: CGPoint(x: 8.5, y: 16.1))
        top.line(to: CGPoint(x: 18.5, y: 16.1))
        top.close()

        // Saw: straight back, pointed nose, a row of raked teeth underneath.
        let bottom = NSBezierPath()
        bottom.move(to: CGPoint(x: 5.5, y: 7.9))
        bottom.line(to: CGPoint(x: 19.6, y: 7.9))
        bottom.line(to: CGPoint(x: 22.7, y: 4.9))
        var x: CGFloat = 21.3
        bottom.line(to: CGPoint(x: x, y: 2.5))
        for _ in 0..<5 {
            bottom.line(to: CGPoint(x: x - 0.6, y: 4.2))
            x -= 2.4
            bottom.line(to: CGPoint(x: x, y: 2.5))
        }
        bottom.line(to: CGPoint(x: 5.5, y: 2.5))
        bottom.close()

        let rivets = [CGPoint(x: 17, y: 17), CGPoint(x: 7, y: 7)].map {
            NSBezierPath(ovalIn: NSRect(x: $0.x - 1.55, y: $0.y - 1.55, width: 3.1, height: 3.1))
        }
        return (handle, [top, bottom], rivets)
    }

    private static func draw(in rect: CGRect, style: Style) {
        guard let context = NSGraphicsContext.current else { return }
        let (handle, blades, rivets) = shapes()
        var fit = AffineTransform(translationByX: rect.minX, byY: rect.minY)
        let unit = rect.width / 24
        fit.scale(unit)
        ([handle] + blades + rivets).forEach { $0.transform(using: fit) }

        let steel = NSGradient(starting: NSColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1),
                               ending: NSColor(srgbRed: 0.70, green: 0.73, blue: 0.78, alpha: 1))
        // Blades, behind the handle.
        for blade in blades {
            switch style {
            case .solid(let color):
                color.setFill()
                blade.fill()
            case .colored:
                steel?.draw(in: blade, angle: -90)
            }
        }
        // Thin gap around the handle, then the handle.
        context.compositingOperation = .destinationOut
        handle.lineWidth = 2.4 * unit
        handle.stroke()
        context.compositingOperation = .sourceOver
        switch style {
        case .solid(let color):
            color.setFill()
            handle.fill()
            context.compositingOperation = .destinationOut
            rivets.forEach { $0.fill() }
            context.compositingOperation = .sourceOver
        case .colored:
            NSGradient(starting: NSColor(srgbRed: 0.98, green: 0.36, blue: 0.27, alpha: 1),
                       ending: NSColor(srgbRed: 0.80, green: 0.15, blue: 0.16, alpha: 1))?.draw(in: handle, angle: -45)
            NSColor(srgbRed: 0.93, green: 0.94, blue: 0.96, alpha: 1).setFill()
            rivets.forEach { $0.fill() }
        }
    }
}

/// Kanif's app icon (Finder, System Settings): the colored knife on a dark tile.
/// `Kanif --render-app-icon icon.png`, used by scripts/make-icon.sh.
enum KanifAppIcon {
    @MainActor static func render(to path: String) {
        let pixels = 1024
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let size = CGFloat(pixels)
        let tile = NSRect(x: size * 0.1, y: size * 0.1, width: size * 0.8, height: size * 0.8)
        let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
        NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.24, blue: 0.32, alpha: 1),
                   ending: NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 1))?.draw(in: shape, angle: -90)
        let glyphSize = tile.width * 0.76
        KanifGlyph.coloredImage(size: glyphSize)
            .draw(in: NSRect(x: tile.midX - glyphSize / 2, y: tile.midY - glyphSize / 2, width: glyphSize, height: glyphSize))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

/// The update dot, in the system red of the Dock's badges, over the menu bar icon. A view of its own
/// on the status item's button: inside the icon it would be a template like the knife, so one color
/// with it. It follows the icon when the button changes width (the recording time beside it).
final class MenuBarUpdateDot: NSView {
    static let color = NSColor.systemRed
    private weak var button: NSStatusBarButton?

    init(on button: NSStatusBarButton) {
        self.button = button
        super.init(frame: .zero)
        isHidden = true
        button.addSubview(self)
        button.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(place), name: NSView.frameDidChangeNotification,
                                               object: button)
    }

    required init?(coder: NSCoder) { nil }

    /// Shows or hides the dot, with the icon's gap around it.
    var isShown: Bool {
        get { !isHidden }
        set {
            button?.image = KanifGlyph.menuBarImage(badged: newValue)
            isHidden = !newValue
            place()
        }
    }

    /// Over the icon's corner, wherever the button draws it.
    @objc private func place() {
        guard let button, let cell = button.cell else { return }
        let area = cell.imageRect(forBounds: button.bounds)
        let scale = min(1, area.width / 18, area.height / 18)
        let icon = CGRect(x: area.midX - 9 * scale, y: area.midY - 9 * scale, width: 18 * scale, height: 18 * scale)
        let dot = KanifGlyph.updateDot
        let y = button.isFlipped ? icon.minY + (18 - dot.maxY) * scale : icon.minY + dot.minY * scale
        frame = CGRect(x: icon.minX + dot.minX * scale, y: y, width: dot.width * scale, height: dot.height * scale)
    }

    override func draw(_ dirtyRect: NSRect) {
        Self.color.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }

    /// Clicks and drops go to the button underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
