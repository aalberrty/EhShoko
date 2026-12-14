import Foundation

/// The room the browse stacks under a side pane have: their width with the pane closed, which
/// decides whether a gallery opens in the pane and how wide the pane is.
///
/// The shell measures two things in the window, and they arrive apart: where the container
/// lies, outside the inspector (which the pane opening does not change), and where the stack
/// holding the pane lies, which starts past the tab view's sidebar under `tabs`. Each is laid
/// out by a hosting controller of its own. After an iPad turns, the tab view takes its
/// new size at once and its sidebar comes or goes about a second later, and a 1032 pt
/// container less a 280 pt sidebar that was already gone moved the pane onto the stack. So the
/// width is taken only from measurements that belong to one layout, and until then the last
/// one stands: the stack ends where the container does, or where the open pane's column, as
/// wide as the shell asked, starts.
public nonisolated struct SidePaneRoom: Equatable, Sendable {
    /// The stacks' width with the pane closed, from the last measurements that agreed; zero
    /// until then.
    public private(set) var width: CGFloat = 0

    public init() {}

    /// - Parameters:
    ///   - container: where the container lies across.
    ///   - stack: where the stack holding the pane lies across.
    ///   - column: the open pane's width as the shell asks for it, zero while it is closed.
    public mutating func measured(container: ClosedRange<CGFloat>, stack: ClosedRange<CGFloat>, column: CGFloat) {
        let end = stack.upperBound
        // An open pane lies over the stack (iOS 18 in portrait) or stands beside it.
        guard Self.agree(end, container.upperBound) || (column > 0 && Self.agree(end, container.upperBound - column))
        else { return }
        width = max(0, container.upperBound - max(container.lowerBound, stack.lowerBound))
    }

    /// Within a point: the system lays out on the screen's pixels.
    private static func agree(_ a: CGFloat, _ b: CGFloat) -> Bool {
        abs(a - b) <= 1
    }
}
