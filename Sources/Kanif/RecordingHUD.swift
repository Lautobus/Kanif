import AppKit
import SwiftUI

/// Small floating capsule shown during a screen recording: blinking dot, elapsed time, Stop button.
/// It doesn't depend on the menu bar (where Kanif's icon can be hidden behind the notch), stays on
/// every Space, can be dragged, and asks macOS to keep it out of screenshots and recordings.
@MainActor
final class RecordingHUD {
    static let shared = RecordingHUD()
    private var panel: NSPanel?

    /// `zone`: the recorded rectangle in global top-left points (the capsule avoids it), nil for a whole screen.
    func show(model: ToolboxModel, avoiding zone: CGRect?) {
        hide()
        // Above the dimming macOS lays over the screen while it records an area, and not in the
        // recording itself (Floating's `.control`).
        let panel = Floating.window(NSHostingView(rootView: RecordingHUDView(model: model)), .control)
        panel.setFrameOrigin(Self.origin(for: panel.frame.size, avoiding: zone))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    /// Under the menu bar, centered, on the recorded screen; at the bottom if the zone is in the way.
    private static func origin(for size: NSSize, avoiding zone: CGRect?) -> NSPoint {
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
        // The zone in AppKit coordinates (bottom-left origin).
        let zoneRect = zone.map { CGRect(x: $0.minX, y: primaryHeight - $0.maxY, width: $0.width, height: $0.height) }
        let anchor = zoneRect.map { NSPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
        let visible = Floating.screen(at: anchor).visibleFrame
        let x = visible.midX - size.width / 2
        let candidates = [
            Floating.underMenuBar(size, near: anchor),
            NSPoint(x: x, y: visible.minY + 24),                // bottom
            NSPoint(x: visible.maxX - size.width - 16, y: visible.maxY - size.height - 10),
        ]
        guard let zoneRect else { return candidates[0] }
        return candidates.first { !NSRect(origin: $0, size: size).insetBy(dx: -8, dy: -8).intersects(zoneRect) } ?? candidates[0]
    }
}

struct RecordingHUDView: View {
    @ObservedObject var model: ToolboxModel
    @State private var dotVisible = true
    private let blink = Timer.publish(every: 0.6, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: KanifUI.Space.s) {
            Circle()
                .fill(Color(nsColor: KanifUI.record))
                .frame(width: 10, height: 10)
                .opacity(model.recordingStopping || dotVisible ? 1 : 0.25)
            Text(elapsed)
                .font(.system(size: KanifUI.Size.body, weight: .semibold).monospacedDigit())
                .frame(minWidth: 44, alignment: .leading)
            Text(model.recordingStopping ? "Saving…" : "Recording")
                .font(.system(size: KanifUI.Size.secondary))
                .foregroundStyle(KanifUI.secondaryColor)
            Spacer(minLength: KanifUI.Space.s)
            Button("Stop") { _ = model.stopRecordingIfRunning() }
                .buttonStyle(KanifButtonStyle(minWidth: 58))
                .disabled(model.recordingStopping)
                .help("Stop recording")
        }
        // A plate, not a window: the same room at both ends, the Stop button's edge included.
        .padding(.horizontal, KanifUI.Space.m)
        .frame(width: 252, height: KanifUI.Plate.height)
        .plate()
        .padding(KanifUI.Plate.shadowRoom)
        .onReceive(blink) { _ in dotVisible.toggle() }
    }

    private var elapsed: String {
        String(format: "%02d:%02d", model.recordingSeconds / 60, model.recordingSeconds % 60)
    }

    /// Developer aid: `Kanif --snapshot-hud file.png` renders the capsule.
    @MainActor static func render(to path: String) {
        let renderer = ImageRenderer(content: RecordingHUDView(model: ToolboxModel()).padding(20).background(Color(white: 0.9)))
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
