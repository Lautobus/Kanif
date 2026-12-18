import AppKit
import SwiftUI

/// A short confirmation ("Text copied", "#FF5A45 copied") on a small plate under the menu bar, which
/// fades away by itself. Same style as the recording one; clicks go through it.
@MainActor
final class ToastHUD {
    static let shared = ToastHUD()
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?

    func show(_ text: String, swatch: NSColor? = nil, symbol: String = "checkmark.circle") {
        hide()
        let panel = Floating.window(NSHostingView(rootView: ToastView(text: text, swatch: swatch.map { Color(nsColor: $0) }, symbol: symbol)),
                                    .notice)
        panel.setFrameOrigin(Floating.underMenuBar(panel.frame.size))
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = 1 }
        self.panel = panel

        let work = DispatchWorkItem { [weak self] in
            guard let self, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; panel.animator().alphaValue = 0 }) {
                MainActor.assumeIsolated { if self.panel === panel { self.hide() } }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
    }

    /// Something that didn't work, in the same place, with its own sign.
    func failed(_ text: String) { show(text, symbol: "exclamationmark.circle") }

    func hide() {
        hideWork?.cancel()
        hideWork = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct ToastView: View {
    let text: String
    let swatch: Color?
    let symbol: String

    private static let widest: CGFloat = 460

    /// On one line at its own width, whatever the window is given: macOS rounds a window's size, and
    /// half a point less would send the last word to a second line. Only a message longer than a
    /// confirmation (an error in macOS's words) takes several.
    @ViewBuilder private var message: some View {
        let font = NSFont.monospacedDigitSystemFont(ofSize: KanifUI.Size.body, weight: .medium)
        let line = Text(text).font(.system(size: KanifUI.Size.body, weight: .medium).monospacedDigit())
        if (text as NSString).size(withAttributes: [.font: font]).width <= Self.widest {
            line.lineLimit(1).fixedSize()
        } else {
            line.lineSpacing(KanifUI.Space.line).frame(width: Self.widest, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        HStack(spacing: KanifUI.Space.s) {
            if let swatch {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(swatch)
                    .frame(width: 16, height: 16)
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(KanifUI.lineColor, lineWidth: 1))
            } else {
                Image(systemName: symbol).font(.system(size: KanifUI.Glyph.regular, weight: .light)).foregroundStyle(KanifUI.accentColor)
                    .frame(width: 19)
            }
            message
        }
        .padding(.horizontal, KanifUI.Space.margin)
        .padding(.vertical, KanifUI.Space.m)
        .frame(minHeight: KanifUI.Plate.height)
        .plate()
        .padding(KanifUI.Plate.shadowRoom)
    }
}

extension ToastHUD {
    /// Developer aid: `Kanif --snapshot-toast file.png` draws two confirmations, light and dark.
    static func render(to path: String) {
        let both = HStack(spacing: 0) {
            ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
                VStack(spacing: 8) {
                    ToastView(text: "Copied to clipboard", swatch: nil, symbol: "checkmark.circle")
                    ToastView(text: "Copied #365AE2", swatch: Color(red: 0.21, green: 0.35, blue: 0.89), symbol: "")
                }
                .padding(16)
                .background(Color(white: scheme == .light ? 0.9 : 0.1))
                .environment(\.colorScheme, scheme)
            }
        }
        let renderer = ImageRenderer(content: both)
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
