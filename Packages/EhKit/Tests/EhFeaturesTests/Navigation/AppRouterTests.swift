import EhFeatures
import EhModels
import Foundation
import Testing

@Suite struct AppRouterTests {
    private func makeGallery(gid: String = "1") -> Gallery {
        .stub(gid)
    }

    @Test func selectingAnotherTabOnlySwitches() {
        let router = AppRouter()
        router.home.push(.galleryList(.popular))

        router.select(.search)

        #expect(router.selectedTab == .search)
        #expect(router.home.path == [.galleryList(.popular)])
        #expect(router.rootReselectionCount(for: .search) == 0)
    }

    @Test func leavingATabKeepsItsSidePaneButNotWhatItsGalleryWasOpenedToDo() {
        let router = AppRouter()
        let gallery = makeGallery()
        router.select(.watched)
        router.watched.open(gallery, intent: .comments(scrollTo: nil), inSidePane: true)
        router.watched.side.push(.search(keyword: "artist:a"))
        router.top.open(makeGallery(gid: "2"), intent: .read(page: 4), inSidePane: true)

        router.select(.top)

        #expect(router.watched.sideGallery == gallery)
        #expect(router.watched.sideIntent == nil)
        #expect(router.watched.side.path == [.search(keyword: "artist:a")])
        // Only the tab that was left: the one coming in still has its own.
        #expect(router.top.sideIntent == .read(page: 4))
    }

    @Test func reselectingATabKeepsWhatItsSidePaneGalleryWasOpenedToDo() {
        let router = AppRouter()
        router.home.open(makeGallery(), intent: .read(page: 2), inSidePane: true)

        router.select(.home)

        #expect(router.home.sideIntent == .read(page: 2))
    }

    @Test func reselectingATabWithPushedScreensPopsToRoot() {
        let router = AppRouter()
        router.home.push(.galleryList(.popular))
        router.home.push(.search(keyword: "language:english"))

        router.select(.home)

        #expect(router.home.isAtRoot)
        #expect(router.rootReselectionCount(for: .home) == 0)
    }

    @Test func reselectingATabPopsChildScreensAndSearchesInOneTap() {
        let router = AppRouter()
        let gallery = makeGallery()
        router.select(.search)
        router.search.push(.typedSearch(keyword: "a"))
        router.search.push(.detail(gallery))
        router.search.push(.detailChild(DetailChildRoute(
            parent: GalleryDetailModel(gallery: gallery), destination: .comments(scrollTo: nil)
        )))

        router.select(.search)

        #expect(router.search.isAtRoot)
        #expect(router.rootReselectionCount(for: .search) == 0)
    }

    @Test func reselectingATabAtItsRootBumpsTheCounter() {
        let router = AppRouter()

        router.select(.home)
        router.select(.home)

        #expect(router.rootReselectionCount(for: .home) == 2)
        #expect(router.rootReselectionCount(for: .library) == 0)
    }

    @Test func presentingAGalleryStartsWithAnEmptyStack() {
        let router = AppRouter()
        router.present(makeGallery(gid: "1"))
        router.presented.push(.search(keyword: "a"))

        router.present(makeGallery(gid: "2"))

        #expect(router.presentedGallery?.gid == "2")
        #expect(router.presented.isAtRoot)

        router.dismissPresentedGallery()
        #expect(router.presentedGallery == nil)
    }

    @Test func stackRouterPushAndPop() {
        let stack = StackRouter()
        stack.push(.settings(.account))
        stack.push(.settings(.general))
        stack.pop()
        #expect(stack.path == [.settings(.account)])
        stack.popToRoot()
        #expect(stack.isAtRoot)
    }

    // MARK: - The sign-in sheet

    @Test func signInIsASheetOfItsOwn() {
        let router = AppRouter()
        router.presentSignIn()

        #expect(router.isSignInPresented)
        // It rises over where the user is: Settings does not open for it.
        #expect(!router.isSettingsPresented)
        #expect(router.selectedTab == .home)

        router.dismissSignIn()
        #expect(!router.isSignInPresented)
    }

    @Test func signInOverSettingsLeavesSettingsWhereItWas() {
        let router = AppRouter()
        router.presentSettings()
        router.presentSignIn()
        router.dismissSignIn()

        #expect(router.isSettingsPresented)
        #expect(router.settings.path.isEmpty)
    }

    @Test func signInWithCookiesClosesTheSheetAndThenShowsTheCookies() {
        let router = AppRouter()
        router.presentSignIn()
        router.signInWithCookies()

        // Settings waits until the sheet has left the screen: two sheets cannot change places at once.
        #expect(!router.isSignInPresented)
        #expect(!router.isSettingsPresented)

        router.signInDidClose()
        #expect(router.isSettingsPresented)
        #expect(router.settings.path == [.settings(.account)])
    }

    @Test func aSignInSheetThatJustClosesOpensNothing() {
        let router = AppRouter()
        router.presentSignIn()
        router.dismissSignIn()
        router.signInDidClose()

        #expect(!router.isSettingsPresented)
    }
}
