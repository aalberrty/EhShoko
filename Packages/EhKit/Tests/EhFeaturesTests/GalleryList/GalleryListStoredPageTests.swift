@testable import EhFeatures
import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// The front page keeps its first page for the next launch (`GalleryListModel+StoredPage`).
@Suite struct GalleryListStoredPageTests {
    /// A launch that loaded the front page, which kept it.
    private func launchedOnce() async throws -> (ListTestEnvironment, [Gallery]) {
        let env = try ListTestEnvironment()
        let first = await env.loadedList()
        return (env, first.entries.galleries)
    }

    /// The next launch's front page, whose request is answered with `reply` once `gate` opens.
    private func nextLaunch(
        _ env: ListTestEnvironment, gate: Gate, reply: @escaping @Sendable (URLRequest) throws -> HTTPResponse
    ) async throws -> (GalleryListModel, Task<Void, Never>) {
        env.transport.on(.any, reply: .handler { request in
            await gate.wait()
            return try reply(request)
        })
        let model = env.make { GalleryListModel(source: .frontpage) }
        let load = Task { await model.loadIfNeeded() }
        for _ in 0..<400 where model.entries.isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }
        return (model, load)
    }

    @Test func theKeptRowsShowUntilTheSitesReplaceThem() async throws {
        let (env, kept) = try await launchedOnce()
        let gate = Gate()
        let (model, load) = try await nextLaunch(env, gate: gate) {
            try Fixture.response(ListFixture.popular, for: $0)
        }

        #expect(model.entries.galleries == kept)
        #expect(model.loadingState == .loading)
        #expect(model.loadMore() == nil)

        gate.open()
        await load.value

        #expect(model.phase == .content)
        #expect(model.entries.galleries != kept)
        #expect(env.transport.requests.count == 2)
        // The site's page is kept in its place.
        let stored = try #require(env.make { GalleryListModel(source: .frontpage) }.storedPage())
        let page = try #require(await stored.read(of: .frontpage))
        #expect(page.entries.map(\.gallery) == model.entries.galleries)
    }

    @Test func aFailedRequestKeepsTheRowsAndSaysSo() async throws {
        let (env, kept) = try await launchedOnce()
        let gate = Gate()
        let (model, load) = try await nextLaunch(env, gate: gate) { _ in throw URLError(.notConnectedToInternet) }
        #expect(model.entries.galleries == kept)

        gate.open()
        await load.value

        #expect(model.entries.galleries == kept)
        #expect(model.loadingState == .failed(.networkingFailed))
    }

    /// The site, a filter and the account make the request; only the front page keeps one.
    @Test func whatMakesTheRequestKeysThePage() throws {
        let env = try ListTestEnvironment()
        let key = { env.make { GalleryListModel(source: .frontpage) }.storedPage()?.request }
        let first = try #require(key())

        env.filterStore[.global].doujinshi = true
        let filtered = try #require(key())
        env.settings.galleryHost = .exhentai
        let otherSite = try #require(key())
        env.settings.galleryHost = .ehentai
        env.cookies.setOrEditCookie(for: GalleryHost.ehentai.url, name: CookieName.ipbMemberId, value: "2")
        let otherAccount = try #require(key())

        #expect(Set([first, filtered, otherSite, otherAccount]).count == 4)
        #expect(env.make { GalleryListModel(source: .popular) }.storedPage() == nil)
        #expect(env.make { GalleryListModel(source: .watched(keyword: "")) }.storedPage() == nil)
    }

    /// The app lock locks every launch; nothing may show beneath it.
    @Test func withTheAppLockNothingIsKept() throws {
        let env = try ListTestEnvironment()
        env.settings.backgroundBlurRadius = 10
        env.settings.autoLockPolicy = .instantly

        #expect(env.make { GalleryListModel(source: .frontpage) }.storedPage() == nil)
    }
}
