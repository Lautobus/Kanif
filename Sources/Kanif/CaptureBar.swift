import AppKit
import SwiftUI

/// The bar beside what has just been chosen on the frozen screen: Copy, Save…, Record, and a cross
/// to cancel. It is the only thing that acts then: a click inside the area or Return does nothing.
struct CaptureBar: View {
    static let size = CGSize(width: 357, height: 42)

    let choose: (CaptureResult) -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            BarButton(title: "Copy", help: "To the clipboard, without a file (⌘C)", action: { choose(.copy) }) {
                Image(systemName: "square.on.square").font(.system(size: KanifUI.Glyph.regular, weight: .light))
            }
            .frame(width: 97)
            divider
            BarButton(title: "Save…", help: "To macOS's thumbnail, to mark up or crop, then a file (⌘S)", action: { choose(.save) }) {
                Image(systemName: "arrow.down.to.line").font(.system(size: KanifUI.Glyph.regular, weight: .light))
            }
            .frame(width: 101)
            divider
            BarButton(title: "Record", help: "A video, until you press Stop", action: { choose(.record) }) {
                Circle().fill(Color(nsColor: KanifUI.record)).frame(width: 14, height: 14)
            }
            .frame(width: 109)
            divider
            BarButton(title: nil, help: "Cancel (Esc)", action: cancel) {
                Image(systemName: "xmark").font(.system(size: KanifUI.Glyph.small, weight: .regular))
            }
        }
        .padding(.horizontal, KanifUI.Space.xxs)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(KanifUI.bodyColor))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(KanifUI.lineColor, lineWidth: 0.5))
        .kanifInk()
    }

    private var divider: some View {
        KanifUI.inkColor.opacity(0.25).frame(width: 0.75, height: 20)
    }

    private struct BarButton<Symbol: View>: View {
        let title: String?
        let help: String
        let action: () -> Void
        @ViewBuilder let symbol: Symbol
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: KanifUI.Space.s) {
                    symbol
                    if let title { Text(title).font(.system(size: KanifUI.Size.body)) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(KanifUI.inkColor.opacity(hovering ? 0.10 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, KanifUI.Space.xxs)
            .padding(.vertical, KanifUI.Space.xs)
            .onHover { hovering = $0 }
            .help(help)
            .accessibilityLabel(title ?? "Cancel")
        }
    }

    /// Where the bar goes for a chosen rectangle: centred under it; above it when there is no room
    /// below; else at the bottom, inside it (the picture comes from the frozen screen, so the bar
    /// is never in it). `taken`: what the top of the screen already holds (the hint).
    static func origin(for chosen: NSRect, in bounds: NSRect, gap: CGFloat = 11, taken: CGFloat = 64) -> NSPoint {
        let visible = chosen.intersection(bounds)
        let x = min(max((visible.midX - size.width / 2).rounded(), bounds.minX + 10), bounds.maxX - size.width - 10)
        if visible.minY - gap - size.height >= bounds.minY + 10 {
            return NSPoint(x: x, y: visible.minY - gap - size.height)
        }
        // Above, over the pill that says the area's size (see SelectionOverlay.paint).
        if visible.maxY + 34 + size.height <= bounds.maxY - taken {
            return NSPoint(x: x, y: visible.maxY + 34)
        }
        return NSPoint(x: x, y: max(visible.minY, bounds.minY) + 24)
    }
}

/// The bar as a view of the overlay: a plate that holds the SwiftUI bar. The bar gets its clicks;
/// one that lands beside its buttons goes up to the plate and stops there, or it would reach the
/// overlay and start another area.
final class CaptureBarHost: NSView {
    let bar: CaptureBar

    init(choose: @escaping (CaptureResult) -> Void, cancel: @escaping () -> Void) {
        bar = CaptureBar(choose: choose, cancel: cancel)
        super.init(frame: NSRect(origin: .zero, size: CaptureBar.size))
        let content = Content(rootView: bar)
        content.sizingOptions = []
        content.frame = bounds
        addSubview(content)
        wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 14
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        self.shadow = shadow
        layer?.masksToBounds = false
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}

    /// Its first click counts, on a screen that isn't in front too.
    private final class Content: NSHostingView<CaptureBar> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
