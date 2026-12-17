import EhModels
import EhTestSupport
import Foundation
import Testing
@testable import EhNetworking

/// The sign-in cookies the forum receives, which ExHentai now asks about the user, and the
/// ExHentai login a gallery page may be retried with.
extension CookieStoreTests {
    private var forum: URL { URL(string: "https://forums.e-hentai.org/remoteapi.php")! }

    @Test func aCookieAdoptedOnTheForumDomainReachesTheForum() {
        store.adoptCookie(name: CookieName.ipbMemberId, value: "7", domain: CookieStore.ehentaiDomain)

        #expect(values(CookieName.ipbMemberId, on: eh) == ["7"])
        #expect(values(CookieName.ipbMemberId, on: forum) == ["7"])
        #expect(values(CookieName.ipbMemberId, on: ex).isEmpty)
    }

    @Test func adoptingReplacesEveryCopyTheHostReceives() {
        store.setOrEditCookie(for: eh, name: CookieName.ipbPassHash, value: "old")

        store.adoptCookie(name: CookieName.ipbPassHash, value: "new", domain: CookieStore.ehentaiDomain)

        #expect(values(CookieName.ipbPassHash, on: eh) == ["new"])
    }

    @Test func exhentaiCookiesReachItsImageHost() {
        store.adoptCookie(name: CookieName.igneous, value: "ig", domain: CookieStore.exhentaiDomain)

        #expect(values(CookieName.igneous, on: sex) == ["ig"])
        #expect(values(CookieName.igneous, on: eh).isEmpty)
    }

    @Test func aLoginStoredForEhentaiAloneIsSharedWithTheForum() {
        store.setOrEditCookie(for: eh, name: CookieName.ipbMemberId, value: "1")
        store.setOrEditCookie(for: eh, name: CookieName.ipbPassHash, value: "hash")
        #expect(values(CookieName.ipbMemberId, on: forum).isEmpty)

        store.shareForumCookies()

        #expect(values(CookieName.ipbMemberId, on: forum) == ["1"])
        #expect(values(CookieName.ipbPassHash, on: forum) == ["hash"])
        #expect(values(CookieName.ipbMemberId, on: eh) == ["1"])
        #expect(store.didLogin)
    }

    @Test func sharingWithoutALoginStoresNothing() {
        store.shareForumCookies()

        #expect(storage.cookies?.isEmpty == true)
    }

    @Test func anExhentaiLoginNeedsAUsableIgneous() {
        for url in [eh, ex] {
            store.setOrEditCookie(for: url, name: CookieName.ipbMemberId, value: "1")
            store.setOrEditCookie(for: url, name: CookieName.ipbPassHash, value: "hash")
        }
        #expect(!store.hasExhentaiLogin)

        store.setOrEditCookie(for: ex, name: CookieName.igneous, value: CookieValueConstant.mystery)
        #expect(!store.hasExhentaiLogin)

        store.setOrEditCookie(for: ex, name: CookieName.igneous, value: "ig")
        #expect(store.hasExhentaiLogin)
    }
}
