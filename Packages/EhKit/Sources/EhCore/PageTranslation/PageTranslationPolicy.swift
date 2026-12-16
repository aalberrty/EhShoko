import EhModels
import EhPageTranslation
import Foundation

/// How much of a reader's window the service works on.
///
/// The pages on screen are always worked on. How far ahead it goes depends on the state of
/// the phone.
public struct PageTranslationPolicy: Sendable, Equatable {
    /// How many of the window's pages ahead are worked on.
    public var pagesAhead: Int
    /// Whether the page before is worked on.
    public var includesPageBehind: Bool

    /// Only the pages on screen.
    public static let onScreenOnly = PageTranslationPolicy(pagesAhead: 0, includesPageBehind: false)

    /// The pages ahead when nothing holds the service back: the translator finishes a page in
    /// under a second.
    static let mostPagesAhead = 3

    /// The policy for the phone's state.
    ///
    /// - At thermal "serious" or above: only the pages on screen.
    /// - After a memory warning, until the reader moves: only the pages on screen.
    /// - In Low Power Mode: one page ahead, and not the page before.
    /// - Otherwise three pages ahead and the page before: it is the last of the window, so it
    ///   never holds back a page that is on screen or ahead, and one that was read with
    ///   Translate on is stored and costs nothing.
    public static func current(
        heat: PageTranslationHeat, isLowPowerModeEnabled: Bool, isUnderMemoryPressure: Bool
    ) -> PageTranslationPolicy {
        if heat >= .serious || isUnderMemoryPressure { return .onScreenOnly }
        if isLowPowerModeEnabled { return PageTranslationPolicy(pagesAhead: 1, includesPageBehind: false) }
        return PageTranslationPolicy(pagesAhead: mostPagesAhead, includesPageBehind: true)
    }

    /// The pages of `window` that are worked on, in order of priority.
    public func pages(of window: PageTranslationWindow) -> [PageTranslationPage] {
        var seen = Set<Int>()
        let wanted = window.onScreen + Array(window.ahead.prefix(pagesAhead)) + (includesPageBehind ? window.behind : [])
        return wanted.filter { seen.insert($0.index).inserted }
    }
}

/// The phone's thermal state, as `ProcessInfo` reports it.
public enum PageTranslationHeat: Int, Sendable, Comparable, CaseIterable {
    case nominal, fair, serious, critical

    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .serious
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}
