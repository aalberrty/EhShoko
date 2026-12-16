import EhFeatures
import EhModels
import EhTestSupport
import Testing

/// A new screen's list is asked for before the screen is built, and the screen's model takes the
/// answer: one request for each new list, and none where no new list is built.
@Suite struct ListHeadStartTests {
    private let env: ListTestEnvironment
    private let router: AppRouter

    init() throws {
        env = try ListTestEnvironment()
        env.transport.on(.any, reply: .fixture(ListFixture.frontpage))
        env.filterStore.globalFilter.misc = true
        env.filterStore.searchFilter.manga = true
        env.filterStore.watchedFilter.western = true
        router = env.make { AppRouter() }
    }

    /// Loads `source` as the new screen's model does, and says how many requests there were.
    private func requests(afterLoading source: GalleryListSource) async -> Int {
        let list = env.make { GalleryListModel(source: source) }
        await list.loadIfNeeded()
        #expect(!list.entries.isEmpty)
        return env.transport.requests.count
    }

    @Test(arguments: [
        (.search(keyword: "artist:name$"), .search(keyword: "artist:name$")),
        (.typedSearch(keyword: "a b"), .search(keyword: "a b")),
        (.listSearch(.watched, keyword: "a"), .watched(keyword: "a")),
        (.galleryList(.frontpage), .frontpage),
        (.galleryList(.popular), .popular),
        (.galleryList(.watched), .watched(keyword: "")),
        (.galleryList(.toplists), .toplists(.yesterday)),
    ] as [(Route, GalleryListSource)])
    func aPushedListIsAskedForOnce(route: Route, source: GalleryListSource) async {
        router.home.push(route)
        await eventually { env.transport.requests.count == 1 }

        #expect(await requests(afterLoading: source) == 1)
        #expect(router.home.path == [route])
    }

    @Test(arguments: [
        .galleryList(.history), .galleryList(.favorites), .favoritesFolder(2), .settings(.about),
        .listSearch(.favorites, keyword: "a"),
    ] as [Route])
    func otherScreensAskForNothingAhead(route: Route) async {
        router.home.push(route)

        #expect(await requests(afterLoading: .popular) == 1)
    }

    @Test func aListThatNeedsTheLoginIsNotAskedForWithoutIt() async throws {
        let signedOut = try ListTestEnvironment(loggedIn: false)
        signedOut.transport.on(.any, reply: .fixture(ListFixture.frontpage))
        let router = signedOut.make { AppRouter() }

        router.select(.watched)
        router.home.push(.galleryList(.watched))

        let popular = signedOut.make { GalleryListModel(source: .popular) }
        await popular.loadIfNeeded()
        #expect(signedOut.transport.requests.compactMap { $0.url?.path() } == ["/popular"])
    }

    @Test(arguments: [DesignStyle.shelf, .ledger])
    func aPlaceOverTheFirstScreenIsAskedForOnlyWhenItIsNew(start: DesignStyle) async {
        router.go(to: .list(.popular), start: start)
        #expect(await requests(afterLoading: .popular) == 1)

        // Back to the list that is there, then to the first screen, which is there as well.
        router.home.push(.settings(.about))
        router.go(to: .list(.popular), start: start)
        #expect(router.home.path == [.galleryList(.popular)])
        router.go(to: .start, start: start)
        #expect(await requests(afterLoading: .search(keyword: "a")) == 2)
    }

    /// Wall's first screen is the Front Page, so going back to it builds that list anew.
    @Test func aPlaceInPlaceOfWallsFirstScreenIsAskedForOnlyWhenItIsNew() async {
        router.go(to: .list(.frontpage), start: .wall)
        router.go(to: .list(.popular), start: .wall)
        #expect(await requests(afterLoading: .popular) == 1)

        router.go(to: .list(.popular), start: .wall)
        router.go(to: .start, start: .wall)
        #expect(await requests(afterLoading: .frontpage) == 2)
    }

    @Test func aTabsListIsAskedForWhenTheTabIsFirstShown() async {
        router.select(.watched)
        #expect(await requests(afterLoading: .watched(keyword: "")) == 1)
        router.select(.top)
        #expect(await requests(afterLoading: .popular) == 2)

        router.select(.watched)
        router.select(.watched)
        router.select(.home)
        #expect(await requests(afterLoading: .frontpage) == 3)

        // Another bar builds its tabs anew.
        router.resetNavigation()
        router.select(.top)
        #expect(await requests(afterLoading: .popular) == 4)
    }
}
