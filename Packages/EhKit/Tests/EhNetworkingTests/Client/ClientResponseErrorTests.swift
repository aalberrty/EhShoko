import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// Responses that are not the page an operation asked for, through real client operations.
struct ClientResponseErrorTests {
    // MARK: ExHentai refused the session

    @Test func frontpageOnExhentaiWithAnEmptyBody() async {
        let harness = ClientHarness(
            host: .exhentai, reply: .html("", headers: ["Content-Type": "text/html; charset=UTF-8"])
        )

        await #expect(throws: AppError.exhentaiAccessDenied) {
            try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }
        }
    }

    @Test func favoritesOnExhentaiWithAnEmptyBodyIsNotAnEmptyList() async {
        let harness = ClientHarness(host: .exhentai, reply: .status(200))

        await #expect(throws: AppError.exhentaiAccessDenied) {
            try await harness.client.galleryList { $0.favoritesGalleries(favIndex: -1) }
        }
    }

    @Test func favoriteCategoriesOnExhentaiWithAnEmptyBody() async {
        let harness = ClientHarness(
            host: .exhentai, reply: .status(200, headers: ["Content-Type": "text/html; charset=UTF-8"])
        )

        await #expect(throws: AppError.exhentaiAccessDenied) { try await harness.client.favoriteCategories() }
        #expect(harness.failures.all.count == 1)
        #expect(harness.failures.all.first?.description == "favoriteCategories() failed: exhentaiAccessDenied "
            + "(recognised before parsing); GET exhentai.org/uconfig.php, status 200, text/html, 0 bytes")
    }

    @Test func exhentaiRedirectLoopWithoutCookies() async {
        let harness = ClientHarness(host: .exhentai, reply: .error(URLError(.httpTooManyRedirects)))

        await #expect(throws: AppError.exhentaiAccessDenied) {
            try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }
        }
        #expect(harness.failures.all.map(\.description) == [
            "galleryList(_:) failed: exhentaiAccessDenied (redirect loop); GET exhentai.org/"
        ])
    }

    @Test func redirectLoopElsewhereIsANetworkError() async {
        let harness = ClientHarness(reply: .error(URLError(.httpTooManyRedirects)))

        await #expect(throws: AppError.networkingFailed) {
            try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }
        }
        #expect(harness.failures.all.isEmpty)
    }

    /// It reads only the cookie (`ChallengeClientTests` has the refusals).
    @Test func fetchingIgneousStillIgnoresTheBody() async throws {
        let harness = ClientHarness()
        harness.logIn(host: .exhentai)
        harness.transport.on(.any, reply: .html("not a page", headers: ["Set-Cookie": "igneous=fresh; path=/"]))

        try await harness.client.fetchIgneous()
    }

    // MARK: Login required

    @Test func favoritesRedirectedToTheLoginPage() async throws {
        let harness = ClientHarness(reply: .redirected(
            to: "https://e-hentai.org/bounce_login.php?b=d&bt=1-6", status: 200,
            headers: ["Content-Type": "text/html; charset=UTF-8"],
            body: try Fixture.data(ClientFixture.loginRequired)
        ))

        await #expect(throws: AppError.loginRequired) {
            try await harness.client.galleryList { $0.favoritesGalleries(favIndex: -1) }
        }
        #expect(harness.failures.all.first?.description.contains("e-hentai.org/favorites.php?favcat → "
            + "e-hentai.org/bounce_login.php, status 200, text/html, 1307 bytes") == true)
    }

    @Test func settingsAnsweredWithTheLoginPrompt() async {
        let harness = ClientHarness(reply: .fixture(ClientFixture.loginRequired))

        await #expect(throws: AppError.loginRequired) { try await harness.client.ehSetting() }
    }

    // MARK: IP ban

    @Test func banOnAnOperationWhoseParserDoesNotKnowIt() async {
        let harness = ClientHarness(reply: .fixture(ClientFixture.ipBanned))

        await #expect(throws: AppError.ipBanned(.minutes(59, seconds: 48))) {
            try await harness.client.favoriteCategories()
        }
        #expect(harness.failures.all.first?.description
            .hasPrefix("favoriteCategories() failed: ipBanned") == true)
    }

    @Test func banOnAListIsStillReportedByItsParser() async {
        let harness = ClientHarness(reply: .fixture(ClientFixture.ipBanned))

        await #expect(throws: AppError.ipBanned(.minutes(59, seconds: 48))) {
            try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }
        }
    }

    // MARK: Server errors

    @Test func serverErrorPage() async {
        let harness = ClientHarness(reply: .html("<html><body>502 Bad Gateway</body></html>", status: 502))

        await #expect(throws: AppError.serverError(502)) { try await harness.client.ehSetting() }
    }

    @Test func readablePageWithAnErrorStatusIsStillRead() async throws {
        let harness = ClientHarness(reply: .fixture(ClientFixture.detail, status: 404))

        let detail = try await harness.client.galleryDetail(
            gid: "3103480", galleryURL: clientURL("https://e-hentai.org/g/3103480/0000000000/")
        )

        #expect(detail.detail.gid == "3103480")
        #expect(harness.failures.all.isEmpty)
    }

    /// On e-hentai.org the same notice says only that E-Hentai does not show the gallery
    /// (`ExhentaiRetryTests`).
    @Test func removedGalleryKeepsItsSpecificError() async {
        let harness = ClientHarness()
        let notice = #"<html><body><div class="d"><p>This gallery has been removed or is unavailable.</p>"#
            + "</div></body></html>"
        harness.transport.on(.any, reply: .html(notice, status: 404))

        await #expect(throws: AppError.expunged("This gallery has been removed or is unavailable.")) {
            try await harness.client.galleryDetail(gid: "1", galleryURL: clientURL("https://exhentai.org/g/1/a/"))
        }
    }

    // MARK: Unrecognised and normal responses

    @Test func unknownPageStaysAParseFailureAndIsLogged() async {
        let harness = ClientHarness(reply: .html("<html><body>Something new</body></html>"))

        await #expect(throws: AppError.parseFailed) { try await harness.client.ehSetting() }
        #expect(harness.failures.all.map(\.description) == [
            "ehSetting() failed: parseFailed (unrecognised response); GET e-hentai.org/uconfig.php, "
                + "status 200, no content type, 39 bytes"
        ])
    }

    @Test func normalPageOnExhentaiIsUnaffected() async throws {
        let harness = ClientHarness(
            host: .exhentai, reply: .fixture(ClientFixture.list("FrontPageCompactList"))
        )

        let page = try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }

        #expect(!page.galleries.isEmpty)
        #expect(harness.failures.all.isEmpty)
    }

    @Test func networkFailuresAreNotLogged() async {
        let harness = ClientHarness(reply: .error(URLError(.timedOut)))

        _ = try? await harness.client.ehSetting()

        #expect(harness.failures.all.isEmpty)
    }

    @Test func cancellationAfterARefusedSessionIsStillCancellation() async {
        let harness = ClientHarness(host: .exhentai, reply: .status(200))

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await harness.client.galleryList { $0.frontpageGalleries(filter: Filter()) }
        }
        let result = await task.result

        #expect(throws: CancellationError.self) { try result.get() }
        #expect(harness.failures.all.isEmpty)
    }
}
