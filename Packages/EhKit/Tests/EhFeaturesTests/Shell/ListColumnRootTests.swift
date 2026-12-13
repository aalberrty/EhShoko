import EhFeatures
import EhModels
import Testing

/// The root of the list column's stack in Ledger's split view: the same screen stays the root,
/// or stays pushed, when the split view collapses and expands, so nothing is built again.
@Suite struct ListColumnRootTests {
    static let place = Route.galleryList(.popular)
    static let search = Route.search(keyword: "language:english")
    static let fallback = Route.galleryList(.frontpage)

    /// The stack as its view drives it: the form is read in an update and settled after it.
    struct Column {
        var root = ListColumnRoot()
        var path: [Route] = []
        var isCollapsed: Bool

        mutating func update(path: [Route]? = nil, isCollapsed: Bool? = nil) {
            if let path { self.path = path }
            if let isCollapsed { self.isCollapsed = isCollapsed }
            let before = base
            let heldFallback = holdsFallback
            root.settle(path: self.path, isCollapsed: self.isCollapsed)
            // Settling never changes what the update it follows has drawn.
            #expect(before == base)
            #expect(heldFallback == holdsFallback)
        }

        /// What the view does after an update in which the split view collapsed.
        mutating func collapse() {
            update(path: root.pathAfterCollapse(path, fallback: ListColumnRootTests.fallback))
        }

        var base: Route? { root.root(of: path, isCollapsed: isCollapsed) }
        var holdsFallback: Bool { root.holdsFallback(under: path, isCollapsed: isCollapsed) }
    }

    @Test func aPlaceIsTheRootInBothForms() {
        var column = Column(isCollapsed: true)
        column.update(path: [Self.place, Self.search])
        #expect(column.base == Self.place)
        column.update(isCollapsed: false)
        #expect(column.base == Self.place)
        #expect(!column.holdsFallback)
        column.update(isCollapsed: true)
        #expect(column.base == Self.place)
    }

    @Test func onlyListsAndFavouritesFoldersArePlaces() {
        #expect(Route.galleryList(.frontpage).isPlace)
        #expect(!Self.search.isPlace)
        #expect(!Route.typedSearch(keyword: "a").isPlace)
        #expect(!Route.settings(.about).isPlace)
    }

    @Test func aCollapsedColumnThatNeverStoodBesideTheIndexHoldsNoList() {
        var column = Column(isCollapsed: true)
        column.update()
        #expect(column.base == nil)
        #expect(!column.holdsFallback)
    }

    @Test func aRoutePushedWhileCollapsedIsTheRootAndStaysIt() {
        var column = Column(isCollapsed: true)
        column.update()
        column.update(path: [Self.search])
        #expect(column.base == Self.search)
        // A large phone turned on its side under the reader, and back.
        column.update(isCollapsed: false)
        #expect(column.base == Self.search)
        #expect(!column.holdsFallback)
        column.update(isCollapsed: true)
        #expect(column.base == Self.search)
    }

    @Test func aRoutePushedBesideTheIndexStaysOverTheListWhenTheSplitViewCollapses() {
        var column = Column(isCollapsed: false)
        column.update()
        #expect(column.holdsFallback)
        column.update(path: [Self.search])
        #expect(column.base == nil)
        #expect(column.holdsFallback)
        // The window narrowed: in that update the list is still the root, under the search.
        column.isCollapsed = true
        #expect(column.base == nil)
        #expect(column.holdsFallback)
        // Then its route is on the path, and it is that place's screen.
        column.collapse()
        #expect(column.path == [Self.fallback, Self.search])
        #expect(column.base == Self.fallback)
        column.update(isCollapsed: false)
        #expect(column.base == Self.fallback)
        #expect(!column.holdsFallback)
    }

    @Test func theFormIsSettledAgainForARouteThatCameBack() {
        var column = Column(isCollapsed: false)
        column.update(path: [Self.search])
        #expect(column.base == nil)
        column.update(path: [], isCollapsed: true)
        column.update(path: [Self.search])
        #expect(column.base == Self.search)
        // Through a place as well.
        column.update(path: [Self.place])
        column.update(isCollapsed: false)
        column.update(path: [Self.search])
        #expect(column.base == nil)
    }

    @Test func theListBesideTheIndexIsOnThePathOnceTheSplitViewCollapses() {
        var column = Column(isCollapsed: false)
        column.update()
        #expect(column.holdsFallback)
        column.isCollapsed = true
        #expect(column.holdsFallback)
        column.collapse()
        #expect(column.path == [Self.fallback])
        #expect(column.base == Self.fallback)
        // Back on the Index of a collapsed split view, nothing loads behind it.
        column.update(path: [])
        #expect(column.base == nil)
        #expect(!column.holdsFallback)
        #expect(column.root.pathAfterCollapse(column.path, fallback: Self.fallback) == nil)
    }

    @Test func aPathWithARootStaysAsItIsWhenTheSplitViewCollapses() {
        var column = Column(isCollapsed: false)
        column.update(path: [Self.place, Self.search])
        column.isCollapsed = true
        #expect(column.root.pathAfterCollapse(column.path, fallback: Self.fallback) == nil)
        // A route that became the root while collapsed is still it after a round trip.
        column.update(path: [])
        column.update(path: [Self.search])
        column.update(isCollapsed: false)
        column.isCollapsed = true
        #expect(column.root.pathAfterCollapse(column.path, fallback: Self.fallback) == nil)
        #expect(column.base == Self.search)
    }
}
