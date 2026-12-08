import EhModels
@testable import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// A gallery page e-hentai.org does not show is asked of exhentai.org when ExHentai is signed
/// in (`EhClient.galleryDetail`, `previewPage`, `gallery(from:)`), and is never called removed
/// on E-Hentai's word.
struct ExhentaiRetryTests {
    static let ehentaiURL = URL(string: "https://e-hentai.org/g/3103480/0000000000/")!
    static let exhentaiURL = URL(string: "https://exhentai.org/g/3103480/0000000000/")!

    @Test func noticeOnEhentaiLoadsTheGalleryFromExhentai() async throws {
        let harness = signedInToExhentai()
        harness.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        harness.transport.on(.host("exhentai.org"), reply: .fixture(ClientFixture.detail))

        let response = try await harness.client.galleryDetail(gid: "3103480", galleryURL: Self.ehentaiURL)

        #expect(response.detail.gid == "3103480")
        #expect(response.galleryURL == Self.exhentaiURL)
        #expect(harness.requests.map(line) == [
            "GET https://e-hentai.org/g/3103480/0000000000/?hc=1",
            "GET https://exhentai.org/g/3103480/0000000000/?hc=1"
        ])
    }

    @Test func aPageLoadedWhereAskedKeepsItsAddress() async throws {
        let harness = ClientHarness()
        harness.transport.on(.any, reply: .fixture(ClientFixture.detail))

        let response = try await harness.client.galleryDetail(gid: "3103480", galleryURL: Self.ehentaiURL)

        #expect(response.galleryURL == Self.ehentaiURL)
    }

    @Test func refusalOnBothIsNotOnEhentai() async {
        let harness = signedInToExhentai()
        harness.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        harness.transport.on(.host("exhentai.org"), reply: .status(200))

        let error = await thrownError {
            try await harness.client.galleryDetail(gid: "3103480", galleryURL: Self.ehentaiURL)
        }

        #expect(error as? AppError == .notOnEhentai)
        #expect(harness.requests.count == 2)
    }

    @Test func removalOnExhentaiIsARemoval() async {
        let harness = signedInToExhentai()
        harness.transport.on(.any, reply: .html(SitePages.removalNotice, status: 404))

        let error = await thrownError {
            try await harness.client.galleryDetail(gid: "3103480", galleryURL: Self.ehentaiURL)
        }

        #expect(error as? AppError == .expunged("This gallery has been removed or is unavailable."))
    }

    @Test func networkFailureOnExhentaiIsANetworkFailure() async {
        let harness = signedInToExhentai()
        harness.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        harness.transport.on(.host("exhentai.org"), reply: .error(URLError(.notConnectedToInternet)))

        let error = await thrownError {
            try await harness.client.galleryDetail(gid: "3103480", galleryURL: Self.ehentaiURL)
        }

        #expect(error as? AppError == .networkingFailed)
    }

    @Test(arguments: [nil, CookieValueConstant.mystery])
    func withoutAnExhentaiLoginTheNoticeStands(igneous: String?) async {
        let harness = ClientHarness()
        harness.logIn(host: .ehentai)
        harness.logIn(host: .exhentai)
        if let igneous {
            harness.cookies.setOrEditCookie(for: GalleryHost.exhentai.url, name: CookieName.igneous, value: igneous)
        }
        harness.transport.on(.any, reply: .html(SitePages.removalNotice, status: 404))

        let error = await thrownError {
            try await harness.client.galleryDetail(gid: "3103480", galleryURL: Self.ehentaiURL)
        }

        #expect(error as? AppError == .notOnEhentai)
        #expect(harness.requests.count == 1)
        #expect(harness.failures.all.map(\.description) == [
            "galleryDetail(gid:galleryURL:) failed: notOnEhentai (removal notice from e-hentai.org); "
                + "GET e-hentai.org/g/3103480/0000000000/?hc, status 404, no content type, 151 bytes"
        ])
    }

    @Test func copyrightClaimIsNeverRetried() async {
        let harness = signedInToExhentai()
        harness.transport.on(.any, reply: .html(SitePages.copyrightNotice, status: 404))

        let error = await thrownError {
            try await harness.client.galleryDetail(gid: "3103480", galleryURL: Self.ehentaiURL)
        }

        #expect(error as? AppError == .copyrightClaim("Owner Inc"))
        #expect(harness.requests.count == 1)
    }

    @Test func noticeOnExhentaiItselfIsARemovalAndNotRetried() async {
        let harness = signedInToExhentai()
        harness.transport.on(.any, reply: .html(SitePages.removalNotice, status: 404))

        let error = await thrownError {
            try await harness.client.galleryDetail(gid: "3103480", galleryURL: Self.exhentaiURL)
        }

        #expect(error as? AppError == .expunged("This gallery has been removed or is unavailable."))
        #expect(harness.requests.count == 1)
    }

    // MARK: Preview pages

    @Test func previewPageEHentaiDoesNotShowIsLoadedFromExhentai() async throws {
        let harness = signedInToExhentai()
        harness.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        harness.transport.on(.host("exhentai.org"), reply: .fixture(ClientFixture.detail))

        let listed = try await harness.client.previewPage(galleryURL: Self.ehentaiURL, pageNumber: 1)

        #expect(listed.pageURLs.count == 40)
        #expect(harness.requests.map(line) == [
            "GET https://e-hentai.org/g/3103480/0000000000/?p=1",
            "GET https://exhentai.org/g/3103480/0000000000/?p=1"
        ])
    }

    @Test func previewPageWithoutAnExhentaiLoginIsNotOnEhentai() async {
        let harness = ClientHarness()
        harness.transport.on(.any, reply: .html(SitePages.removalNotice, status: 404))

        let error = await thrownError {
            try await harness.client.previewPage(galleryURL: Self.ehentaiURL, pageNumber: 1)
        }

        #expect(error as? AppError == .notOnEhentai)
        #expect(harness.requests.count == 1)
    }

    @Test func previewPageUnderACopyrightClaimIsNeverRetried() async {
        let harness = signedInToExhentai()
        harness.transport.on(.any, reply: .html(SitePages.copyrightNotice, status: 404))

        let error = await thrownError {
            try await harness.client.previewPage(galleryURL: Self.ehentaiURL, pageNumber: 1)
        }

        #expect(error as? AppError == .copyrightClaim("Owner Inc"))
        #expect(harness.requests.count == 1)
    }

    // MARK: Links (deep links, the clipboard, the share extension, comments)

    @Test func linkToAGalleryEhentaiDoesNotShowIsFollowedOnExhentai() async throws {
        let harness = signedInToExhentai()
        harness.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        harness.transport.on(.host("exhentai.org"), reply: .fixture(ClientFixture.detail))

        let gallery = try await harness.client.gallery(from: Self.ehentaiURL)

        #expect(gallery.gid == "3103480")
        #expect(gallery.galleryURL == Self.exhentaiURL)
        #expect(harness.requests.map(line) == [
            "GET https://e-hentai.org/g/3103480/0000000000/",
            "GET https://exhentai.org/g/3103480/0000000000/"
        ])
    }

    @Test func viewerPageLinkIsFollowedOnExhentai() async throws {
        let harness = signedInToExhentai()
        let viewerLink = clientURL("https://e-hentai.org/s/abc123/3103480-3")
        harness.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        harness.transport.on(
            .host("exhentai.org") && .path("/s/abc123/3103480-3"),
            reply: .html(#"<div class="sb"><a href="https://exhentai.org/g/3103480/0000000000/">Gallery</a></div>"#)
        )
        harness.transport.on(
            .host("exhentai.org") && .path("/g/3103480/0000000000/"), reply: .fixture(ClientFixture.detail)
        )

        let gallery = try await harness.client.gallery(from: viewerLink)

        #expect(gallery.galleryURL == Self.exhentaiURL)
        #expect(harness.requests.map(line) == [
            "GET https://e-hentai.org/s/abc123/3103480-3",
            "GET https://exhentai.org/s/abc123/3103480-3",
            "GET https://exhentai.org/g/3103480/0000000000/"
        ])
    }

    @Test func linkRefusedOnBothIsNotOnEhentai() async {
        let harness = signedInToExhentai()
        harness.transport.on(.host("e-hentai.org"), reply: .html(SitePages.removalNotice, status: 404))
        harness.transport.on(.host("exhentai.org"), reply: .status(200))

        let error = await thrownError { try await harness.client.gallery(from: Self.ehentaiURL) }

        #expect(error as? AppError == .notOnEhentai)
        #expect(harness.requests.count == 2)
    }

    @Test func linkWithoutAnExhentaiLoginIsNotOnEhentai() async {
        let harness = ClientHarness()
        harness.logIn(host: .ehentai)
        harness.transport.on(.any, reply: .html(SitePages.removalNotice, status: 404))

        let error = await thrownError { try await harness.client.gallery(from: Self.ehentaiURL) }

        #expect(error as? AppError == .notOnEhentai)
        #expect(harness.requests.count == 1)
    }

    @Test func linkUnderACopyrightClaimIsNeverRetried() async {
        let harness = signedInToExhentai()
        harness.transport.on(.any, reply: .html(SitePages.copyrightNotice, status: 404))

        let error = await thrownError { try await harness.client.gallery(from: Self.ehentaiURL) }

        #expect(error as? AppError == .copyrightClaim("Owner Inc"))
        #expect(harness.requests.count == 1)
    }

    /// Signed in on both sites, with a usable `igneous` on ExHentai.
    private func signedInToExhentai() -> ClientHarness {
        let harness = ClientHarness()
        harness.logIn(host: .ehentai)
        harness.logIn(host: .exhentai)
        harness.cookies.setOrEditCookie(for: GalleryHost.exhentai.url, name: CookieName.igneous, value: "ig")
        return harness
    }
}
