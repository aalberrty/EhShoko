import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// Each list's request is tested by `ListRequestTests`; here, what comes of its answer.
struct ListClientTests {
    @Test(arguments: [
        ("FrontPageCompactList", 100, "2668617", "2668517"), ("FrontPageMinimalList", 100, nil, nil),
        ("PopularCompactList", 100, nil, nil), ("WatchedCompactList", 100, nil, "2592671"),
        // The next favourites page is asked for with a time, the others' with the last gallery.
        ("FavoritesCompactList", 100, "2636342", "1610434311"), ("ToplistsCompactList", 50, "596447", nil)
    ] as [(String, Int, String?, String?)])
    func aPageIsReadForItsGalleriesAndItsPaging(
        fixture: String, count: Int, firstID: String?, lastItem: String?
    ) async throws {
        let harness = ClientHarness(reply: .fixture(ClientFixture.list(fixture)))

        let page = try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }

        #expect(try harness.onlyRequest().url?.absoluteString == "https://e-hentai.org/")
        #expect(page.galleries.count == count)
        if let firstID { #expect(page.galleries.first?.gid == firstID) }
        if let lastItem { #expect(page.pageNumber.lastItemTimestamp == lastItem) }
        // None of these pages has a sort toggle.
        #expect(page.sortOrder == nil)
    }

    /// The request is built for the site in use; a toplist's says e-hentai.org itself.
    @Test func theRequestIsForTheSiteInUse() async throws {
        let harness = ClientHarness(host: .exhentai, reply: .fixture(ClientFixture.list("ToplistsCompactList")))

        _ = try await harness.client.galleryList { $0.watchedGalleries(filter: Filter()) }
        _ = try await harness.client.galleryList { $0.toplistsGalleries(type: .allTime, pageNum: 2) }

        #expect(harness.requests.map(\.url?.host) == ["exhentai.org", "e-hentai.org"])
    }

    @Test func favoritesSortOrderComesFromTheSamePage() async throws {
        let harness = ClientHarness(reply: .html(
            ##"<div class="ido"><div><div><a href="#">Use Posted</a></div></div></div>"##
        ))

        let page = try await harness.client.galleryList { $0.favoritesGalleries(favIndex: -1) }

        #expect(page.sortOrder == .favoritedTime)
        #expect(page.galleries.isEmpty)
    }

    /// Other lists are not searched for folders: that would add a tenth to reading their pages.
    @Test func onlyTheFavoritesAreReadForTheirFolders() async throws {
        let harness = ClientHarness(reply: .fixture(ClientFixture.list("FavoritesCompactList")))

        let favorites = try await harness.client.galleryList { $0.favoritesGalleries(favIndex: -1) }
        let frontPage = try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }

        #expect(favorites.folders.count == 10)
        #expect(frontPage.folders.isEmpty)
    }

    @Test func ipBannedListPage() async throws {
        let harness = ClientHarness(reply: .fixture(ClientFixture.ipBanned))

        await #expect(throws: AppError.ipBanned(.minutes(59, seconds: 48))) {
            try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }
        }
    }
}
