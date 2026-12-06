import Foundation

/// Where the Compare line may stand across the reader, and where a finger puts it (`README`
/// 7.4). The wipe measures two things on the screen, the engine's frame and the safe area,
/// and asks this for everything else, so the rule has tests and the view has none of it.
///
/// Every position is a horizontal one **on the screen**. A finger's place has to be read
/// there too: the handle moves with the line, so in the handle's own space a finger that
/// moves with it stands still, and a drag measured there moves the line by what the line
/// still lacks, about half the finger's way, back and forth on alternate touches.
nonisolated public struct ReaderCompareTrack: Equatable, Sendable {
    /// The sides of the engine's frame: the line's fraction is across its width. `nil` until
    /// it is laid out.
    public var engine: ClosedRange<CGFloat>?
    /// The sides of the safe area. On a phone on its side the sensor housing lies between
    /// one of them and the engine's frame. `nil` until it is laid out.
    public var safeArea: ClosedRange<CGFloat>?
    /// How far inside the safe area's sides the line stops: half the handle, so that it stays
    /// whole, and its margin.
    public let reach: CGFloat

    public init(reach: CGFloat) {
        self.reach = reach
    }

    /// The engine's width; 0 until it is laid out.
    public var width: CGFloat {
        engine.map { $0.upperBound - $0.lowerBound } ?? 0
    }

    /// The fractions the line may take: from `reach` inside the safe area's leading side to
    /// `reach` inside its trailing side, and never outside the engine's frame. `nil` until
    /// the frame is laid out and where there is no room for the handle.
    public var limits: ClosedRange<CGFloat>? {
        guard let engine, width > 0 else { return nil }
        let sides = safeArea ?? engine
        let lower = max(sides.lowerBound, engine.lowerBound) + reach
        let upper = min(sides.upperBound, engine.upperBound) - reach
        guard lower < upper else { return nil }
        return fraction(at: lower)...fraction(at: upper)
    }

    /// How far the safe area's leading side is inside the engine's frame: on a phone on its
    /// side, what lies beside the sensor housing. What is laid out in the safe area (the two
    /// labels) starts this far from where the line's fraction does.
    public var leadingInset: CGFloat {
        guard let engine, let safeArea else { return 0 }
        return max(safeArea.lowerBound - engine.lowerBound, 0)
    }

    /// How far the safe area's trailing side is inside the engine's frame.
    public var trailingInset: CGFloat {
        guard let engine, let safeArea else { return 0 }
        return max(engine.upperBound - safeArea.upperBound, 0)
    }

    /// The fraction nearest to `fraction` that the line may take, or `nil` where it may take
    /// none.
    public func clamped(_ fraction: CGFloat) -> CGFloat? {
        limits.map { min(max(fraction, $0.lowerBound), $0.upperBound) }
    }

    /// The fraction of a line at `x` on the screen, kept within the limits: where a finger
    /// puts the line. `nil` where the line may not move.
    public func fraction(atX x: CGFloat) -> CGFloat? {
        clamped(fraction(at: x))
    }

    /// Where on the screen the line at `fraction` stands.
    public func position(of fraction: CGFloat) -> CGFloat {
        (engine?.lowerBound ?? 0) + fraction * width
    }

    private func fraction(at x: CGFloat) -> CGFloat {
        (x - (engine?.lowerBound ?? 0)) / width
    }
}
