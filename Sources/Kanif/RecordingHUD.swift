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
        let host = NSHostingView(rootView: RecordingHUDView(model: model))
        let size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = host
        panel.isFloatingPanel = true
        // In front of what macOS lays over the screen while it records an area: the dimming
        // outside the area is a full-screen window of `screencapture`, which takes the
        // assistive-technology level minus one (read in its code, macOS 15: 1499). The capsule
        // takes that level itself, so it stays just above wherever macOS puts it.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.sharingType = .none // not in the recording itself
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.setFrameOrigin(Self.origin(for: size, avoiding: zone))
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
        let screen = NSScreen.screens.first { NSMouseInRect(anchor, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let x = visible.midX - size.width / 2
        let candidates = [
            NSPoint(x: x, y: visible.maxY - size.height - 10), // under the menu bar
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
        HStack(spacing: 10) {
            Circle()
                .fill(KanifColor.red.color)
                .frame(width: 9, height: 9)
                .opacity(model.recordingStopping || dotVisible ? 1 : 0.25)
            Text(model.recordingStopping ? "Saving…" : elapsed)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white)
                .frame(minWidth: 44, alignment: .leading)
            Button {
                _ = model.stopRecordingIfRunning()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(KanifColor.red.color))
            }
            .buttonStyle(.plain)
            .disabled(model.recordingStopping)
            .help("Stop recording")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(LinearGradient(colors: KanifColor.red.tileColors, startPoint: .top, endPoint: .bottom))
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
        .padding(4) // room for the window shadow
        .onReceive(blink) { _ in dotVisible.toggle() }
    }

    private var elapsed: String {
        String(format: "%d:%02d", model.recordingSeconds / 60, model.recordingSeconds % 60)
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
