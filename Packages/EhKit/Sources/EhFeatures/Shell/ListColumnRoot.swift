/// What stands at the root of the list column's stack in Ledger's split view, whose form must
/// be the same whether the split view is collapsed (one column at a time: the Index, and this
/// stack over it) or shows its columns side by side. A screen that is the root in one form and
/// pushed in the other is another screen to SwiftUI: turning a large phone under the reader
/// would build it again, with new models, and close whatever it presents.
///
/// - A place at the bottom of the path is the root in both forms: on a phone its list is the
///   first screen over the Index, on an iPad the list beside the Index.
/// - Any other first route (search results from the Index, a gallery from Continue) is the root
///   while collapsed, as the first screen over the Index, and is pushed over the fallback list
///   while the columns stand side by side. Whichever it was when it arrived, it stays until
///   it leaves the bottom of the path.
/// - The fallback list (the list to open on, beside the Index) is built only beside the Index.
///   When the split view collapses under it, its route goes to the bottom of the path
///   (`pathAfterCollapse`): the list is on top then, as the system shows it, and it is that
///   place's screen from then on. A split view that is collapsed from the start has nothing at
///   the column's root: a phone loads no list it never shows.
public nonisolated struct ListColumnRoot: Equatable, Sendable {
    /// The first route whose form is settled, and whether it is the root.
    private var settled: Route?
    private var settledIsRoot = false
    private var keepsFallback = false

    public init() {}

    /// The route whose screen is the column's root; `nil` when the fallback list is, or nothing.
    public func root(of path: [Route], isCollapsed: Bool) -> Route? {
        guard let first = path.first else { return nil }
        if first.isPlace { return first }
        // Not settled yet in the update it arrives in: `settle` then records the same answer.
        let isRoot = first == settled ? settledIsRoot : isCollapsed
        return isRoot ? first : nil
    }

    /// Whether the fallback list is built at the root.
    public func holdsFallback(under path: [Route], isCollapsed: Bool) -> Bool {
        root(of: path, isCollapsed: isCollapsed) == nil && (!isCollapsed || keepsFallback)
    }

    /// The path once the split view has collapsed over the fallback list, with the list's own
    /// route under whatever was pushed over it; `nil` when the path stays as it is.
    public func pathAfterCollapse(_ path: [Route], fallback: Route) -> [Route]? {
        holdsFallback(under: path, isCollapsed: true) ? [fallback] + path : nil
    }

    /// Records the form for the path's first route. Called after each update in which the
    /// first route or the split view's form changed.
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
    /// Whether this route, at the bottom of the `home` stack, is a place (`AppRouter.place`).
    public nonisolated var isPlace: Bool { Place(baseRoute: self) != nil }
}
