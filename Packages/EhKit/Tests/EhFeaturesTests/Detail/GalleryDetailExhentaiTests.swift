import EhDatabase
import EhFeatures
import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// A gallery E-Hentai does not show opens from ExHentai when the user can use it, and from
/// then on the screen, its reader, the history and Continue use the ExHentai address.
@MainActor @Suite struct GalleryDetailExhentaiTests {
    static let exhentaiURL = URL(string: "https://exhentai.org/g/2725078/abcdef0123/")!

    @Test func galleryFoundOnExhentaiKeepsItsAddress() async throws {
        let env = try await DetailEnvironment()
        signInToExhentai(env)
        env.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        env.transport.on(.host("exhentai.org"), reply: .fixture("Parser/Gallery/GalleryDetail.html"))
        let model = env.makeDetailModel()

        await model.load()

        #expect(model.loadingState == .idle)
        #expect(model.detail != nil)
        #expect(model.gallery.galleryURL == Self.exhentaiURL)
        #expect(model.gallery.gid == DetailEnvironment.gid)
        // The history, which Continue reads, has the address the page came from.
        let stored = try await env.database.gallery(gid: DetailEnvironment.gid)
        #expect(stored?.galleryURL == Self.exhentaiURL)

        model.refetch()
        // Loaded again straight from ExHentai.
        await eventually {
            env.transport.requests.filter { $0.url?.host == "exhentai.org" }.count == 2
                && model.loadingState == .idle
        }
        #expect(env.transport.requests.filter { $0.url?.host == "e-hentai.org" }.count == 1)
    }

    @Test func withoutExhentaiTheGalleryIsNotOnEhentai() async throws {
        let env = try await DetailEnvironment()
        env.logIn()
        env.transport.on(.any, reply: .html(SitePages.removalNotice, status: 404))
        let model = env.makeDetailModel()

        await model.load()

        #expect(model.loadingState == .failed(.notOnEhentai))
        #expect(model.loadingState.failed?.isRetryable == true)
        #expect(model.gallery.galleryURL == DetailEnvironment.galleryURL)
        #expect(env.transport.requests.count == 1)
    }

    @Test func refusedOnBothTheNoticeStands() async throws {
        let env = try await DetailEnvironment()
        signInToExhentai(env)
        env.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        env.transport.on(.host("exhentai.org"), reply: .status(200))
        let model = env.makeDetailModel()

        await model.load()

        #expect(model.loadingState == .failed(.notOnEhentai))
        #expect(model.gallery.galleryURL == DetailEnvironment.galleryURL)
        let stored = try await env.database.gallery(gid: DetailEnvironment.gid)
        #expect(stored?.galleryURL == DetailEnvironment.galleryURL)
    }

    @Test func actionsOnTheMovedGalleryGoToExhentai() async throws {
        let env = try await DetailEnvironment()
        signInToExhentai(env)
        env.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        env.transport.on(.host("exhentai.org"), reply: .fixture("Parser/Gallery/GalleryDetail.html"))
        let model = env.makeDetailModel()
        await model.load()
        #expect(model.gallery.galleryURL == Self.exhentaiURL)

        model.favorite(category: 1)
        model.rate(8)
        let posts = { env.transport.requests.filter { $0.httpMethod == "POST" } }
        await eventually { posts().count == 2 }

        // E-Hentai is still the selected site; the gallery is acted on where it was found.
        #expect(Set(posts().compactMap { $0.url?.host }) == ["exhentai.org"])
        #expect(Set(posts().compactMap { $0.url?.path }) == ["/gallerypopups.php", "/api.php"])
    }

    private func signInToExhentai(_ env: DetailEnvironment) {
        env.logIn()
        for name in [CookieName.ipbMemberId, CookieName.ipbPassHash] {
            env.cookies.setOrEditCookie(for: GalleryHost.exhentai.url, name: name, value: "1")
        }
        env.cookies.setOrEditCookie(for: GalleryHost.exhentai.url, name: CookieName.igneous, value: "ig")
    }
}
