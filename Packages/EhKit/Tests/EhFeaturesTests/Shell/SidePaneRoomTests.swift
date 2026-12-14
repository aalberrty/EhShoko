import EhFeatures
import Foundation
import Testing

/// The stacks' room under the side pane. Widths are a 13-inch iPad's: 1032 pt upright, 1376 pt
/// on its side with the tab view's 280 pt sidebar, and Ledger's pane (454 pt upright, 482 pt
/// beside the sidebar).
@Suite struct SidePaneRoomTests {
    /// What the shell measures in one layout.
    struct Layout {
        var container: ClosedRange<CGFloat>
        var contentEnd: CGFloat
        var stack: ClosedRange<CGFloat>
        var column: CGFloat = 0
    }

    static let upright = Layout(container: 0...1032, contentEnd: 1032, stack: 0...1032)
    static let onItsSide = Layout(container: 0...1376, contentEnd: 1376, stack: 280...1376)
    static let uprightWithPane = Layout(container: 0...1032, contentEnd: 578, stack: 0...578, column: 454)
    static let onItsSideWithPane = Layout(container: 0...1376, contentEnd: 894, stack: 280...894, column: 482)

    private func room(after layouts: Layout...) -> CGFloat {
        var room = SidePaneRoom()
        for layout in layouts {
            room.measured(
                container: layout.container, contentEnd: layout.contentEnd, stack: layout.stack, column: layout.column
            )
        }
        return room.width
    }

    @Test func nothingMeasuredIsNoRoom() {
        #expect(SidePaneRoom().width == 0)
    }

    @Test func theStacksHaveTheContainersWidth() {
        #expect(room(after: Self.upright) == 1032)
    }

    @Test func theSidebarIsNotRoom() {
        #expect(room(after: Self.onItsSide) == 1096)
    }

    @Test func theOpenPanesColumnIsRoom() {
        #expect(room(after: Self.uprightWithPane) == 1032)
        #expect(room(after: Self.onItsSideWithPane) == 1096)
    }

    @Test func aPaneOverTheContentIsNotMeasured() {
        // iOS 18 upright: the pane lies over the content, which keeps its width.
        #expect(room(after: Layout(container: 0...1032, contentEnd: 1032, stack: 0...1032, column: 454)) == 1032)
    }

    @Test func aPhoneOnItsSideKeepsItsSafeArea() {
        #expect(room(after: Layout(container: 62...894, contentEnd: 894, stack: 62...894)) == 832)
    }

    /// I32 on an iPad: the container comes upright at once, the content's column and the stack
    /// with its sidebar later. Nothing in between is taken for the room.
    @Test func aTurnKeepsTheRoomUntilTheStackIsLaidOut() {
        let containerFirst = Layout(container: 0...1032, contentEnd: 894, stack: 280...894, column: 482)
        let contentNext = Layout(container: 0...1032, contentEnd: 550, stack: 280...894, column: 482)
        let stackLast = Layout(container: 0...1032, contentEnd: 550, stack: 0...550, column: 482)

        #expect(room(after: Self.onItsSideWithPane, containerFirst) == 1096)
        #expect(room(after: Self.onItsSideWithPane, containerFirst, contentNext) == 1096)
        #expect(room(after: Self.onItsSideWithPane, containerFirst, contentNext, stackLast) == 1032)
    }

    @Test func aTurnWhoseContainerComesLast() {
        // The content and the stack on their side already, the container still upright.
        let contentFirst = Layout(container: 0...1032, contentEnd: 922, stack: 280...922, column: 454)
        let containerLast = Layout(container: 0...1376, contentEnd: 922, stack: 280...922, column: 454)

        #expect(room(after: Self.uprightWithPane, contentFirst) == 1032)
        #expect(room(after: Self.uprightWithPane, contentFirst, containerLast) == 1096)
    }

    @Test func thePaneOpeningLeavesTheRoomAsItWas() {
        let asked = Layout(container: 0...1032, contentEnd: 1032, stack: 0...1032, column: 454)
        let columnTaken = Layout(container: 0...1032, contentEnd: 578, stack: 0...1032, column: 454)

        #expect(room(after: Self.upright, asked) == 1032)
        #expect(room(after: Self.upright, asked, columnTaken) == 1032)
        #expect(room(after: Self.upright, asked, columnTaken, Self.uprightWithPane) == 1032)
    }

    @Test func aColumnOfAnotherWidthIsNotTaken() {
        // The pane's column still has the width asked for before: the content does not end
        // where the column asked for now starts.
        let stale = Layout(container: 0...1376, contentEnd: 856, stack: 280...856, column: 482)
        #expect(room(after: Self.onItsSide, stale) == 1096)
        #expect(room(after: Layout(container: 0...1376, contentEnd: 856, stack: 0...856, column: 482)) == 0)
    }

    @Test func aNarrowerWindowIsTaken() {
        // A Split View drag: the stack and the container shrink together.
        #expect(room(after: Self.upright, Layout(container: 0...694, contentEnd: 694, stack: 0...694)) == 694)
    }
}
