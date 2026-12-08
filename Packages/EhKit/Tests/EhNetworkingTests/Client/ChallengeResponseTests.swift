@testable import EhNetworking
import EhModels
import EhTestSupport
import Foundation
import Testing

/// Cloudflare's challenge in front of the forum, and ExHentai's sign-in passing through the
/// forum (`remoteapi.php`, `poni`), as the site answered on 2026-12-07.
struct ChallengeClassifierTests {
    @Test func challengeHeaderIsAChallenge() {
        let response = snapshot(
            "https://forums.e-hentai.org/index.php?act=Login&CODE=01", status: 403,
            headers: SitePages.challengeHeaders, body: SitePages.challenge
        )

        #expect(ResponseClassifier.isChallenge(response))
        #expect(ResponseClassifier.classifyBeforeParsing(response) == .challenged)
        #expect(ResponseClassifier.classifyParseFailure(response) == .challenged)
    }

    @Test func challengeHeaderAloneIsEnough() {
        let response = snapshot("https://e-hentai.org/", status: 403, headers: ["cf-mitigated": "Challenge"], body: "")

        #expect(ResponseClassifier.classifyBeforeParsing(response) == .challenged)
    }

    @Test(arguments: [403, 503])
    func challengePageWithoutTheHeaderIsAChallenge(status: Int) {
        let response = snapshot("https://forums.e-hentai.org/index.php", status: status, body: SitePages.challenge)

        #expect(ResponseClassifier.classifyBeforeParsing(response) == .challenged)
    }

    @Test func challengePageServedAsContentIsNotOne() {
        let response = snapshot("https://e-hentai.org/g/1/a/", status: 200, body: SitePages.challenge)

        #expect(ResponseClassifier.classifyBeforeParsing(response) == nil)
    }

    @Test func titleAloneOnAnErrorIsNotAChallenge() {
        let body = "<html><head><title>Just a moment...</title></head><body>Busy</body></html>"
        let response = snapshot("https://e-hentai.org/", status: 503, body: body)

        #expect(ResponseClassifier.classifyBeforeParsing(response) == nil)
        #expect(ResponseClassifier.classifyParseFailure(response) == .serverError(503))
    }

    @Test func otherMitigationsAreNotChallenges() {
        let response = snapshot("https://e-hentai.org/", status: 403, headers: ["cf-mitigated": "block"], body: "")

        #expect(ResponseClassifier.classifyBeforeParsing(response) == nil)
    }

    // MARK: ExHentai through the forum

    @Test func exhentaiPageThatEndsOnTheForumIsARefusal() {
        let response = snapshot(
            "https://exhentai.org/favorites.php", responseURL: "https://forums.e-hentai.org/remoteapi.php?ex=abc",
            status: 200, body: ""
        )

        #expect(ResponseClassifier.classifyBeforeParsing(response) == .exhentaiAccessDenied)
    }

    @Test func theForumsRemoteAPIIsARefusal() {
        let response = snapshot("https://forums.e-hentai.org/remoteapi.php?ex=abc", status: 302, body: "")

        #expect(ResponseClassifier.classifyBeforeParsing(response) == .exhentaiAccessDenied)
    }

    @Test func exhentaiPageThatEndsOnTheWayBackIsARefusal() {
        let response = snapshot(
            "https://exhentai.org/", responseURL: "https://exhentai.org/?poni=no", status: 200,
            body: "<html><body></body></html>"
        )

        #expect(ResponseClassifier.classifyBeforeParsing(response) == .exhentaiAccessDenied)
    }

    @Test func challengeOnTheWayToExhentaiIsAChallenge() {
        let response = snapshot(
            "https://exhentai.org/", responseURL: "https://forums.e-hentai.org/remoteapi.php?ex=abc",
            status: 403, headers: SitePages.challengeHeaders, body: SitePages.challenge
        )

        #expect(ResponseClassifier.classifyBeforeParsing(response) == .challenged)
    }

    @Test func aForumPageAskedForIsUnaffected() {
        let response = snapshot("https://forums.e-hentai.org/index.php?showuser=1", status: 200, body: "<html></html>")

        #expect(ResponseClassifier.classifyBeforeParsing(response) == nil)
    }

    private func snapshot(
        _ url: String, responseURL: String? = nil, status: Int, headers: [String: String] = [:], body: String
    ) -> ResponseSnapshot {
        let response = HTTPURLResponse(
            url: clientURL(responseURL ?? url), statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
        )
        return ResponseSnapshot(
            request: URLRequest(url: clientURL(url)), response: HTTPResponse(data: Data(body.utf8), response: response!)
        )
    }
}

/// The sign-in form and the `igneous` fetch against those answers.
struct ChallengeClientTests {
    @Test func signInAnsweredByTheChallengeThrowsChallenged() async {
        let harness = ClientHarness()
        harness.transport.on(.any, reply: .html(SitePages.challenge, status: 403, headers: SitePages.challengeHeaders))

        let error = await thrownError { try await harness.client.login(username: "user", password: "pass") }

        #expect(error as? AppError == .challenged)
        #expect(!harness.cookies.didLogin)
        #expect(harness.failures.all.map(\.error) == [.challenged])
    }

    @Test func signInWithoutCookiesIsNotAccepted() async {
        let harness = ClientHarness()
        harness.transport.on(.any, reply: .html("<html>Wrong password</html>"))

        let error = await thrownError { try await harness.client.login(username: "user", password: "wrong") }

        #expect(error as? AppError == .loginNotAccepted)
    }

    @Test func igneousFromTheWayBackIsStored() async throws {
        let harness = ClientHarness()
        harness.logIn(host: .exhentai)
        harness.transport.on(.any, reply: .status(200, headers: ["Set-Cookie": "igneous=fresh; path=/; domain=.exhentai.org"]))

        try await harness.client.fetchIgneous()

        #expect(harness.cookies.hasExhentaiLogin)
    }

    @Test func refusedIgneousFetchRemovesYayAndThrows() async {
        let harness = ClientHarness()
        harness.logIn(host: .exhentai)
        harness.cookies.setOrEditCookie(for: GalleryHost.exhentai.url, name: CookieName.yay, value: "louder")
        harness.transport.on(.any, reply: .status(200))

        let error = await thrownError { try await harness.client.fetchIgneous() }

        #expect(error as? AppError == .exhentaiAccessDenied)
        #expect(harness.cookies.cookie(named: CookieName.yay, for: GalleryHost.exhentai.url).rawValue.isEmpty)
    }

    @Test func mysteryIgneousIsARefusal() async {
        let harness = ClientHarness()
        harness.logIn(host: .exhentai)
        harness.transport.on(.any, reply: .status(200, headers: ["Set-Cookie": "igneous=mystery; path=/"]))

        let error = await thrownError { try await harness.client.fetchIgneous() }

        #expect(error as? AppError == .exhentaiAccessDenied)
        #expect(!harness.cookies.hasExhentaiLogin)
    }

    @Test func challengedIgneousFetchThrowsChallenged() async {
        let harness = ClientHarness()
        harness.logIn(host: .exhentai)
        harness.transport.on(.any, reply: .handler { _ in
            let response = HTTPURLResponse(
                url: URL(string: "https://forums.e-hentai.org/remoteapi.php?ex=abc")!, statusCode: 403,
                httpVersion: "HTTP/1.1", headerFields: SitePages.challengeHeaders
            )
            return HTTPResponse(data: Data(SitePages.challenge.utf8), response: response!)
        })

        let error = await thrownError { try await harness.client.fetchIgneous() }

        #expect(error as? AppError == .challenged)
    }
}
