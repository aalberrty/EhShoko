@testable import EhFeatures
import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// A list follows the site in use: when the app moves to the other site, a list that loaded
/// from the first starts over (`GalleryListModel+Triggers`).
@MainActor @Suite struct GalleryListSiteTests {
    @Test func aListStartsOverOnTheOtherSite() async throws {
        let env = try ListTestEnvironment()
        env.transport.on(.any, reply: .fixture(ListFixture.frontpage))
        let model = env.make { GalleryListModel(source: .frontpage) }
        var screen = ListScreenTask()
        await screen.render(model)
        let trigger = model.loadTrigger

        env.settings.galleryHost = .exhentai

        #expect(model.loadTrigger != trigger)
        await screen.render(model)
        // The reset bumps the trigger again; that second run finds the list loaded.
        await screen.render(model)
        #expect(env.transport.requests.map { $0.url?.host() } == ["e-hentai.org", "exhentai.org"])
        #expect(model.phase == .content)
        #expect(model.loadedSite == .exhentai)
        // Settled: rendering again asks for nothing.
        await screen.render(model)
        #expect(env.transport.requests.count == 2)
    }

    @Test func aListThatFailedOnExhentaiLoadsFromEhentai() async throws {
        let env = try ListTestEnvironment()
        env.settings.galleryHost = .exhentai
        env.transport.on(.host("exhentai.org"), reply: .status(200))
        env.transport.on(.host("e-hentai.org"), reply: .fixture(ListFixture.frontpage))
        let model = env.make { GalleryListModel(source: .frontpage) }
        var screen = ListScreenTask()
        await screen.render(model)
        #expect(model.phase == .failed(.exhentaiAccessDenied))

        env.settings.galleryHost = .ehentai
        await screen.render(model)
        await screen.render(model)

        #expect(model.phase == .content)
        #expect(env.transport.requests.last?.url?.host() == "e-hentai.org")
    }

    @Test func toplistsStayWhereTheyAre() async throws {
        let env = try ListTestEnvironment()
        env.transport.on(.any, reply: .fixture(ListFixture.toplists))
        let model = env.make { GalleryListModel(source: .toplists(.yesterday)) }
        var screen = ListScreenTask()
        await screen.render(model)
        let trigger = model.loadTrigger

        env.settings.galleryHost = .exhentai
        await screen.render(model)
        await model.loadIfNeeded()

        #expect(model.loadTrigger == trigger)
        #expect(env.transport.requests.count == 1)
        #expect(model.phase == .content)
    }

    @Test func noNextPageFromTheOtherSite() async throws {
        let env = try ListTestEnvironment()
        env.transport.on(.any, reply: .fixture(ListFixture.frontpage))
        let model = env.make { GalleryListModel(source: .frontpage) }
        await model.loadIfNeeded()
        #expect(model.hasNextPage)

        env.settings.galleryHost = .exhentai
        await model.loadMore()

        #expect(env.transport.requests.count == 1)
    }

    @Test func aListThatNeedsASignInSettles() async throws {
        let env = try ListTestEnvironment()
        env.transport.on(.any, reply: .fixture(ListFixture.watched))
        let model = env.make { GalleryListModel(source: .watched(keyword: "")) }
        var screen = ListScreenTask()
        await screen.render(model)
        #expect(model.phase == .content)

        env.cookies.clearAll()
        env.settings.galleryHost = .exhentai
        await screen.render(model)
        let settled = model.loadTrigger
        await screen.render(model)
        await screen.render(model)

        #expect(model.loadTrigger == settled)
        #expect(model.phase == .notLoggedIn)
        #expect(env.transport.requests.count == 1)
    }
}
