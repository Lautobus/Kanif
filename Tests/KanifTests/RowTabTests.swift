import Foundation
import Testing
@testable import Kanif

/// A row's value is a setting of its own: what the tool's window shows never changes it (the bug of
/// 2026-12-21: Pick Color… set to Color, the window switched to Contrast, and the row said Contrast).
@MainActor struct RowTabTests {
    private let m = ToolboxModel()
    private func value(_ id: String) -> String {
        let tool = ToolCatalog.all.first { $0.id == id }!
        return tool.value!.text(m, Date())
    }

    @Test func theWindowsTabNeverChangesTheRow() {
        let saved = (ColorWindow.row.current, QRCodeWindow.row.current, ColorWindow.shared.page, QRCodeWindow.shared.tab)
        defer {
            ColorWindow.row.current = saved.0
            QRCodeWindow.row.current = saved.1
            ColorWindow.shared.page = saved.2
            QRCodeWindow.shared.tab = saved.3
        }
        // Colors…: Pick in the row, Contrast in the Studio.
        ColorWindow.row.current = .pick
        ColorWindow.shared.page = .contrast
        #expect(value("color-picker") == "Pick")
        // QR Code…: Read in the row, Create in the window (a click must still read the screen).
        QRCodeWindow.row.current = .read
        QRCodeWindow.shared.tab = .create
        #expect(value("qr-code") == "Read")
        // The row's own setting is what it shows, and it leaves the Studio where it is.
        ColorWindow.row.current = .studio
        #expect(value("color-picker") == "Studio")
        #expect(ColorWindow.shared.page == .contrast)
    }

    @Test func mediaRowsKeepTheirChoice() {
        let saved = (MediaTool.convert.row.current, MediaTool.download.row.current)
        defer {
            MediaTool.convert.row.current = saved.0
            MediaTool.download.row.current = saved.1
        }
        MediaTool.convert.row.current = .sound
        MediaTool.download.row.current = .image
        #expect(value(MediaTool.convert.rawValue) == "Sound")
        #expect(value(MediaTool.download.rawValue) == "Image")
    }
}
