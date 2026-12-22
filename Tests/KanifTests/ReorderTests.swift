import AppKit
import SwiftUI
import Testing
@testable import Kanif

/// The one reorder engine (Settings › Tools, the Color Studio's palette): where a held item goes,
/// and the palette's single choice. Its state only: no window.
@MainActor struct ReorderTests {
    private final class Box { var selection: Set<String> = []; var moved: [([String], Int)] = [] }

    private func state(_ ids: [String], pitch: CGFloat, single: Bool = false, _ box: Box) -> ReorderState {
        let state = ReorderState()
        state.configure(ids: ids, pitch: pitch, single: single,
                        selection: Binding(get: { box.selection }, set: { box.selection = $0 }),
                        move: { box.moved.append(($0, $1)) }, activate: { _ in })
        return state
    }

    /// Two palette blocks, 200 pt each: the other makes room after 28 pt, not after half a block
    /// (100 pt felt stuck).
    @Test func wideItemsMoveAfterReach() {
        let box = Box()
        let s = state(["a", "b"], pitch: 200, box)
        s.changed("a", at: 20, from: 0, flags: [])
        #expect(s.target == 0)
        s.changed("a", at: 40, from: 0, flags: [])
        #expect(s.target == 1)
        s.ended()
        #expect(box.moved.first?.1 == 1)
    }

    /// A list's rows (34 pt) still change place at half a row.
    @Test func listRowsStillMoveAtHalf() {
        let box = Box()
        let s = state(["a", "b"], pitch: 34, box)
        s.changed("a", at: 16, from: 0, flags: [])
        #expect(s.target == 0)
        s.changed("a", at: 18, from: 0, flags: [])
        #expect(s.target == 1)
        s.ended()
    }

    /// The palette: one color at a time. ⌘ (or ⇧) on a press chooses that one alone.
    @Test func singleChoiceIgnoresCommand() {
        let box = Box()
        box.selection = ["a"]
        let s = state(["a", "b", "c"], pitch: 100, single: true, box)
        s.changed("b", at: 150, from: 150, flags: [.command])
        s.ended()
        #expect(box.selection == ["b"])
        s.changed("c", at: 250, from: 250, flags: [.shift])
        s.ended()
        #expect(box.selection == ["c"])
    }

    /// Settings › Tools keeps the Finder's clicks: ⌘ adds.
    @Test func listChoiceKeepsCommand() {
        let box = Box()
        box.selection = ["a"]
        let s = state(["a", "b"], pitch: 34, box)
        s.changed("b", at: 40, from: 40, flags: [.command])
        s.ended()
        #expect(box.selection == ["a", "b"])
    }

    /// Single: a drag takes the held item alone, even when another one was chosen.
    @Test func singleDragMovesTheHeldItemAlone() {
        let box = Box()
        box.selection = ["a"]
        let s = state(["a", "b", "c"], pitch: 100, single: true, box)
        s.changed("c", at: 250, from: 250, flags: [])
        s.changed("c", at: 60, from: 250, flags: [])
        s.ended()
        #expect(box.moved.first?.0 == ["c"])
        #expect(box.moved.first?.1 == 0)
    }
}
