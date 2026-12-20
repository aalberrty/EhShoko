import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// A gallery found on exhentai.org while E-Hentai is selected is acted on where it is: every
/// action goes to the site of the gallery's (or viewer page's) address, with that site's
/// member id and cookies (`EhClient.perform(siteOf:)`).
struct GallerySiteActionTests {
    static let exhentaiGallery = clientURL("https://exhentai.org/g/3103480/0000000000/")

    @Test func favouritesGoToTheGallerysSite() async throws {
        let harness = signedIn()
        harness.transport.on(.any, reply: .status(200))

        try await harness.client.addFavorite(
            gid: "3103480", token: "tok", category: 2, galleryURL: Self.exhentaiGallery
        )
        try await harness.client.removeFavorite(gid: "3103480", galleryURL: Self.exhentaiGallery)

        #expect(harness.requests.map(line) == [
            "POST https://exhentai.org/gallerypopups.php?gid=3103480&t=tok&act=addfav",
            "POST https://exhentai.org/favorites.php"
        ])
    }

    @Test func ratingAndVotesUseTheGallerysSiteAndItsMemberID() async throws {
        let harness = signedIn()
        harness.transport.on(.any, reply: .status(200))

        try await harness.client.rate(
            gid: "3103480", token: "tok", apiKey: "key", rating: 8, galleryURL: Self.exhentaiGallery
        )
        try await harness.client.voteComment(
            gid: "3103480", token: "tok", commentID: "5", apiKey: "key", vote: 1, galleryURL: Self.exhentaiGallery
        )
        try await harness.client.voteTag(
            gid: "3103480", token: "tok", tag: "female:glasses", apiKey: "key", vote: 1,
            galleryURL: Self.exhentaiGallery
        )

        #expect(harness.requests.map(line) == Array(repeating: "POST https://exhentai.org/api.php", count: 3))
        for request in harness.requests {
            #expect(try jsonBody(request)["apiuid"] as? Int == 222)
        }
    }

    @Test func commentsGoToTheGallerysAddress() async throws {
        let harness = signedIn()
        harness.transport.on(.any, reply: .status(200))

        try await harness.client.postComment("Hi", galleryURL: Self.exhentaiGallery)

        #expect(line(try harness.onlyRequest()) == "POST https://exhentai.org/g/3103480/0000000000/")
    }

    @Test func torrentsAreListedByTheGallerysSite() async throws {
        let harness = signedIn()
        harness.transport.on(.any, reply: .html("<html><body></body></html>"))

        _ = try await harness.client.torrents(gid: "3103480", token: "tok", galleryURL: Self.exhentaiGallery)

        #expect(line(try harness.onlyRequest()) == "GET https://exhentai.org/gallerytorrents.php?gid=3103480&t=tok")
    }

    @Test func theMultiPageViewerDispatchesOnItsOwnSite() async throws {
        let harness = signedIn()
        harness.transport.on(.any, reply: .body(Data(
            #"{"i":"https:\/\/h.example\/1.jpg","s":"1-2","lf":"fullimg\/1\/1\/abc\/1.jpg"}"#.utf8
        )))

        let image = try await harness.client.mpvPageImage(
            gid: "3103480", index: 1, mpvKey: "mpv", imageKey: "img",
            mpvURL: clientURL("https://exhentai.org/mpv/3103480/0000000000/")
        )

        #expect(line(try harness.onlyRequest()) == "POST https://exhentai.org/api.php")
        #expect(image.image.originalImageURL == clientURL("https://exhentai.org/fullimg/1/1/abc/1.jpg"))
    }

    @Test func aReloadKeepsTheSkipServerCookieOnTheViewerPagesSite() async throws {
        let harness = signedIn()
        let link = clientURL("https://exhentai.org/s/abc123/3103480-1")
        harness.transport.on(.path("/s/abc123/3103480-1"), reply: .fixture(ClientFixture.imagePage))
        harness.transport.on(
            .query("nl"),
            reply: .html(
                #"<div id="i3"><a><img id="img" src="https://other.example/1.jpg"></a></div>"#,
                headers: ["Set-Cookie": "skipserver=12345-67890; path=/s/; domain=exhentai.org"]
            )
        )

        _ = try await harness.client.refetchPageImage(
            index: 1, pageLink: link, storedImageURL: clientURL("https://failed.example/1.jpg")
        )

        #expect(harness.cookies.cookie(named: CookieName.skipServer, for: link).rawValue == "12345-67890")
        let onEhentai = clientURL("https://e-hentai.org/s/abc123/3103480-1")
        #expect(harness.cookies.cookie(named: CookieName.skipServer, for: onEhentai).rawValue.isEmpty)
    }

    @Test func anAddressOnNeitherSiteKeepsTheSelectedSite() async throws {
        let harness = signedIn()
        harness.transport.on(.any, reply: .status(200))

        try await harness.client.removeFavorite(gid: "1", galleryURL: clientURL("https://example.org/g/1/a/"))
        try await harness.client.removeFavorite(gid: "1", galleryURL: nil)

        #expect(harness.requests.map(line) == Array(repeating: "POST https://e-hentai.org/favorites.php", count: 2))
    }

    /// E-Hentai selected; signed in on both sites with different member ids.
    private func signedIn() -> ClientHarness {
        let harness = ClientHarness(host: .ehentai)
        harness.logIn(memberID: "111", host: .ehentai)
        harness.logIn(memberID: "222", host: .exhentai)
        return harness
    }
}
