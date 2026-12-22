import AppKit
import SwiftUI
@testable import Kanif

/// Where things are in the Studio, worked out from its own measures: the tests click there.
extension StudioLayout {
    /// A large block's tools, top to bottom: lock, shades, duplicate, trash.
    static let toolCount = 4

    static func toolRowTop(large: Bool) -> CGFloat { stripTop + (large ? stripLarge : stripSmall) + KanifUI.Space.m }

    /// Where tool `i` is, from the middle of its block.
    static func toolOffset(_ i: Int) -> CGFloat {
        let column = CGFloat(toolCount) * tool + CGFloat(toolCount - 1) * toolGap
        return -column / 2 + CGFloat(i) * (tool + toolGap) + tool / 2
    }

    /// The page under the tool row (Color, Adjust, Contrast).
    static var pageTop: CGFloat { toolRowTop(large: false) + toolRow + KanifUI.Space.m }

    /// Color's band: under the editor (square 104, hue 14, its row 26, R G B 24, 12 between) and
    /// the row of tabs (24).
    static var colorBandTop: CGFloat { pageTop + 104 + 14 + 26 + 24 + 3 * KanifUI.Space.m + KanifUI.Space.s + 24 + KanifUI.Space.s }
}
