import Foundation

/// Visibility requested for Ledger's leading sidebar column on regular width.
public nonisolated enum LeadingColumnVisibility: Equatable, Sendable {
    case shown
    case hidden
}

/// Tracks whether Ledger's Index sits beside or over the list column and hides it when room runs out.
public nonisolated struct LeadingColumnLayout: Equatable, Sendable {
    private var split: CGFloat = 0
    private var list: CGFloat = 0
    private var column: CGFloat = 0
    private var measuredInset: CGFloat = 0
    private var isMeasured = false
    private var isShown = true
    private var narrowestBeside = CGFloat.infinity
    private var besideSplit: CGFloat?
    private var hiddenAt: CGFloat?
    private var isReturning = false
    private var awaitsPane = false

    static let columnMargins: CGFloat = 24

    public init() {}

    public var listInset: CGFloat { isShown ? measuredInset : 0 }

    public var isColumnOverList: Bool { isShown && isMeasured && measuredInset == 0 && !isReturning }

    public mutating func measured(split: CGFloat) -> LeadingColumnVisibility? {
        self.split = split
        return settle()
    }

    public mutating func measured(list: CGFloat) -> LeadingColumnVisibility? {
        self.list = list
        return settle()
    }

    public mutating func measured(column: CGFloat) -> LeadingColumnVisibility? {
        self.column = column
        return settle()
    }

    public mutating func userChose(isShown: Bool) {
        self.isShown = isShown
        hiddenAt = nil
        awaitsPane = false
    }

    @discardableResult
    public mutating func sidePane(width: CGFloat) -> LeadingColumnVisibility? {
        guard width > 0 else {
            guard awaitsPane else { return nil }
            awaitsPane = false
            hiddenAt = nil
            isShown = true
            isReturning = true
            return .shown
        }
        let isBeside = isMeasured && isShown && measuredInset > 0
        guard isBeside, column > 0, split > width else { return nil }
        let room = split - width
        guard room < narrowestBeside, room < Self.roomForBoth(column: column) else { return nil }
        isShown = false
        hiddenAt = room
        awaitsPane = true
        return .hidden
    }

    private static func roomForBoth(column: CGFloat) -> CGFloat {
        2 * (column + columnMargins)
    }

    private mutating func settle() -> LeadingColumnVisibility? {
        guard list > 0, split > 0, list <= split + 1 else { return nil }
        let inset = split - list > 1 ? split - list : 0
        let wasBeside = isMeasured && isShown && measuredInset > 0
        if wasBeside, inset == 0, let besideSplit, abs(split - besideSplit) <= 1 {
            return nil
        }
        let wasReturning = isReturning
        isMeasured = true
        isReturning = false
        measuredInset = inset
        if awaitsPane, let hiddenAt, split <= hiddenAt + 1 {
            awaitsPane = false
        }
        if isShown, inset > 0 {
            if abs(inset - column) <= Self.columnMargins {
                narrowestBeside = min(narrowestBeside, split)
                besideSplit = split
            }
        } else if isShown, wasBeside || wasReturning {
            isShown = false
            hiddenAt = split
            return .hidden
        } else if !isShown, !awaitsPane, inset == 0, column > 0, let hiddenAt, split > hiddenAt,
                  split >= min(narrowestBeside, Self.roomForBoth(column: column)) {
            self.hiddenAt = nil
            isShown = true
            isReturning = true
            return .shown
        }
        return nil
    }
}

/// Stabilizes the root screen identity of Ledger's list column across split-view collapse/expansion.
public nonisolated struct ListColumnRoot: Equatable, Sendable {
    private var settled: Route?
    private var settledIsRoot = false
    private var keepsFallback = false

    public init() {}

    public func root(of path: [Route], isCollapsed: Bool) -> Route? {
        guard let first = path.first else { return nil }
        if first.isPlace { return first }
        let isRoot = first == settled ? settledIsRoot : isCollapsed
        return isRoot ? first : nil
    }

    public func holdsFallback(under path: [Route], isCollapsed: Bool) -> Bool {
        root(of: path, isCollapsed: isCollapsed) == nil && (!isCollapsed || keepsFallback)
    }

    public func pathAfterCollapse(_ path: [Route], fallback: Route) -> [Route]? {
        holdsFallback(under: path, isCollapsed: true) ? [fallback] + path : nil
    }

    public mutating func settle(path: [Route], isCollapsed: Bool) {
        let holdsFallback = holdsFallback(under: path, isCollapsed: isCollapsed)
        if let first = path.first, !first.isPlace {
            if first != settled {
                settledIsRoot = isCollapsed
                settled = first
            }
        } else {
            settled = nil
        }
        keepsFallback = holdsFallback
    }
}

extension Route {
    /// Whether this route at the bottom of the `home` stack represents a place.
    public nonisolated var isPlace: Bool { Place(baseRoute: self) != nil }
}

/// Computes the available stack width with the side pane closed from synchronized container/stack frames.
public nonisolated struct SidePaneRoom: Equatable, Sendable {
    public private(set) var width: CGFloat = 0

    public init() {}

    public mutating func measured(container: ClosedRange<CGFloat>, stack: ClosedRange<CGFloat>, column: CGFloat) {
        let end = stack.upperBound
        guard Self.agree(end, container.upperBound) || (column > 0 && Self.agree(end, container.upperBound - column))
        else { return }
        width = max(0, container.upperBound - max(container.lowerBound, stack.lowerBound))
    }

    private static func agree(_ a: CGFloat, _ b: CGFloat) -> Bool {
        abs(a - b) <= 1
    }
}
