@testable import EhFeatures
import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// The site in use: ExHentai whenever the account can get in, E-Hentai otherwise, chosen by
/// the app (`AccountSession+Site`).
@MainActor @Suite struct AccountSiteTests {
    private static let exSettingsPage = StubTransport.Matcher.settingsPage && .host("exhentai.org")
    private static let ehSettingsPage = StubTransport.Matcher.settingsPage && .host("e-hentai.org")

    // MARK: Launch

    @Test func launchChoosesExhentaiWhenTheCookiesLetTheAccountIn() async throws {
        let harness = try await AccountHarness()
        harness.setLogin(on: .ehentai)
        harness.setLogin(on: .exhentai, igneous: "ig")

        harness.session.chooseSite()

        #expect(harness.settings.galleryHost == .exhentai)
        #expect(harness.settings.galleryHostProvider.current == .exhentai)
        // Decided from the cookies alone.
        #expect(harness.transport.requests.isEmpty)
    }

    @Test(arguments: [nil, CookieValueConstant.mystery])
    func launchChoosesEhentaiWithoutAUsableIgneous(igneous: String?) async throws {
        let harness = try await AccountHarness()
        // Stored from the last run.
        harness.settings.galleryHost = .exhentai
        harness.setLogin(on: .ehentai)
        harness.setLogin(on: .exhentai, igneous: igneous)

        harness.session.chooseSite()

        #expect(harness.settings.galleryHost == .ehentai)
        #expect(harness.transport.requests.isEmpty)
    }

    @Test func launchChoosesEhentaiWithAnExpiredIgneous() async throws {
        let harness = try await AccountHarness()
        harness.settings.galleryHost = .exhentai
        harness.setLogin(on: .exhentai)
        harness.setExpiredCookie(CookieName.igneous, on: .exhentai)

        harness.session.chooseSite()

        #expect(harness.settings.galleryHost == .ehentai)
    }

    @Test func launchChoosesEhentaiWhenSignedOut() async throws {
        let harness = try await AccountHarness()
        harness.settings.galleryHost = .exhentai

        harness.session.chooseSite()

        #expect(harness.settings.galleryHost == .ehentai)
    }

    @Test func theLaunchUpkeepMovesTheSiteToExhentaiWhenItObtainsIgneous() async throws {
        let harness = try await AccountHarness()
        harness.setLogin(on: .ehentai)
        harness.setLogin(on: .exhentai)
        harness.transport.on(.igneous, reply: AccountFixture.setCookie("igneous=fresh; path=/; domain=.exhentai.org"))
        harness.transport.on(.settingsPage, reply: AccountFixture.settings)
        harness.session.chooseSite()
        #expect(harness.settings.galleryHost == .ehentai)

        await harness.session.refresh()

        #expect(harness.settings.galleryHost == .exhentai)
        // The upkeep's other requests already went to ExHentai.
        let settingsHosts = harness.requests("GET", path: "/uconfig.php").map { $0.url?.host() }
        #expect(settingsHosts == ["exhentai.org", "exhentai.org"])
        #expect(harness.cookie(CookieName.selectedProfile, GalleryHost.exhentai.url) == "2")
    }

    // MARK: Sign-in and sign-out

    @Test func aSignInWithoutExhentaiUsesEhentai() async throws {
        let harness = try await AccountHarness()
        harness.settings.galleryHost = .exhentai
        harness.setLogin(on: .ehentai)
        harness.transport.on(.igneous, reply: .status(200))
        harness.transport.on(.settingsPage, reply: AccountFixture.settings)

        harness.session.loginDidComplete()
        #expect(harness.settings.galleryHost == .ehentai)
        await harness.session.loginUpkeep?.value

        #expect(harness.settings.galleryHost == .ehentai)
    }

    @Test func signOutUsesEhentai() async throws {
        let harness = try await AccountHarness()
        harness.setLogin(on: .ehentai)
        harness.setLogin(on: .exhentai, igneous: "ig")
        harness.session.chooseSite()
        #expect(harness.settings.galleryHost == .exhentai)

        await harness.session.logout()

        #expect(harness.settings.galleryHost == .ehentai)
    }

    // MARK: Refusal while browsing

    @Test func aRefusalWhileBrowsingMovesTheSiteBackOnce() async throws {
        let harness = try await AccountHarness()
        try signInWithExhentai(harness)
        // ExHentai answers with its empty page: the pass expired.
        harness.transport.on(Self.exSettingsPage, reply: .status(200))
        harness.transport.on(Self.ehSettingsPage, reply: AccountFixture.settings)

        await #expect(throws: AppError.exhentaiAccessDenied) { try await harness.client.favoriteCategories() }
        await eventually { harness.settings.galleryHost == .ehentai }

        #expect(harness.settings.galleryHost == .ehentai)
        #expect(harness.session.isExhentaiRefused)
        // The next request goes to E-Hentai, and works.
        #expect(try await harness.client.favoriteCategories().count == 10)
    }

    @Test func afterARefusalNothingMovesTheSiteBackUntilTheNextSignIn() async throws {
        let harness = try await AccountHarness()
        try signInWithExhentai(harness)
        harness.session.exhentaiDidRefuse()
        #expect(harness.settings.galleryHost == .ehentai)

        // Launch's choice, a fresh igneous from the upkeep, a second refusal: still E-Hentai.
        harness.session.chooseSite()
        harness.cookies.setOrEditCookie(for: GalleryHost.exhentai.url, name: CookieName.igneous, value: "")
        harness.transport.on(.igneous, reply: AccountFixture.setCookie("igneous=again; path=/; domain=.exhentai.org"))
        harness.transport.on(.settingsPage, reply: AccountFixture.settings)
        await harness.session.refresh()
        harness.session.exhentaiDidRefuse()
        #expect(harness.cookies.hasExhentaiLogin)
        #expect(harness.settings.galleryHost == .ehentai)
        #expect(!harness.transport.requests.contains { $0.url?.path() == "/uconfig.php" && $0.url?.host() == "exhentai.org" })

        // A sign-in tries ExHentai again.
        harness.session.loginDidComplete()
        #expect(!harness.session.isExhentaiRefused)
        #expect(harness.settings.galleryHost == .exhentai)
    }

    @Test func aRefusalOnTheWayThroughTheForumCounts() async throws {
        let harness = try await AccountHarness()
        try signInWithExhentai(harness)
        harness.transport.on(Self.exSettingsPage, reply: .status(
            403, headers: ["cf-mitigated": "challenge", "Content-Type": "text/html"]
        ))

        await #expect(throws: AppError.challenged) { try await harness.client.favoriteCategories() }
        await eventually { harness.settings.galleryHost == .ehentai }

        #expect(harness.session.isExhentaiRefused)
    }

    @Test func otherFailuresLeaveTheSite() async throws {
        let harness = try await AccountHarness()
        try signInWithExhentai(harness)
        harness.transport.on(Self.exSettingsPage, reply: .html("<html><body>Something else</body></html>"))

        await #expect(throws: AppError.parseFailed) { try await harness.client.favoriteCategories() }
        // Time enough for a refusal to arrive.
        try await Task.sleep(for: .milliseconds(500))

        #expect(harness.settings.galleryHost == .exhentai)
        #expect(!harness.session.isExhentaiRefused)
    }

    // MARK: What follows the site

    @Test func linksMoveToTheSiteInUse() async throws {
        let harness = try await AccountHarness()
        harness.settings.redirectsLinksToSelectedHost = true
        let link = try #require(URL(string: "https://e-hentai.org/g/1/abc/"))
        try signInWithExhentai(harness)
        #expect(LinkRedirection(settings: harness.settings).redirect(link).host() == "exhentai.org")

        harness.session.exhentaiDidRefuse()

        #expect(LinkRedirection(settings: harness.settings).redirect(link) == link)
    }

    @Test func theSiteAccountSettingsShowTheSiteInUse() async throws {
        let harness = try await AccountHarness()
        try signInWithExhentai(harness)
        harness.transport.on(.settingsPage, reply: AccountFixture.settings)
        let model = harness.make { EhSettingModel() }
        #expect(model.galleryHost == .exhentai)

        await model.load()
        harness.session.exhentaiDidRefuse()
        await model.load()

        #expect(model.galleryHost == .ehentai)
        let hosts = harness.requests("GET", path: "/uconfig.php").map { $0.url?.host() }
        #expect(hosts == ["exhentai.org", "e-hentai.org"])
    }

    private func signInWithExhentai(_ harness: AccountHarness) throws {
        harness.setLogin(on: .ehentai)
        harness.setLogin(on: .exhentai, igneous: "ig")
        harness.session.chooseSite()
        try #require(harness.settings.galleryHost == .exhentai)
    }
}
