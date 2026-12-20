import Dependencies
@testable import EhFeatures
import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

@MainActor @Suite struct SignInModelTests {
    static let forum = URL(string: "https://forums.e-hentai.org/remoteapi.php")!
    static let forumLogin = [
        WebCookie(name: CookieName.ipbMemberId, value: "7", domain: ".e-hentai.org"),
        WebCookie(name: CookieName.ipbPassHash, value: "hash", domain: ".e-hentai.org")
    ]

    @Test func itStartsWithTheTwoWaysInAndOpensTheForumsPage() async throws {
        let harness = try await AccountHarness()
        let model = harness.make { SignInModel() }
        #expect(model.step == .start)
        #expect(!model.isOnWebPage)

        model.openWebPage()

        #expect(model.step == .web(EhEndpoints.webLogin))
        #expect(model.isOnWebPage)
        #expect(harness.transport.requests.isEmpty)
    }

    @Test func webSignInAdoptsTheForumCookies() async throws {
        let harness = try await AccountHarness()
        harness.transport.on(.igneous, reply: .status(200))
        harness.transport.on(.settingsPage, reply: AccountFixture.settings)
        let model = harness.make { SignInModel() }
        model.openWebPage()

        model.webSignInDidFinish(cookies: Self.forumLogin + [
            WebCookie(name: "session_id", value: "x", domain: ".e-hentai.org"),
            WebCookie(name: CookieName.ipbMemberId, value: "9", domain: "example.com")
        ])

        #expect(model.step == .done)
        #expect(!model.didFail)
        #expect(harness.session.isLoggedIn)
        #expect(harness.cookie(CookieName.ipbMemberId, GalleryHost.ehentai.url) == "7")
        #expect(harness.cookie(CookieName.ipbMemberId, GalleryHost.exhentai.url) == "7")
        #expect(harness.cookie("session_id", GalleryHost.ehentai.url).isEmpty)
        // The forum receives the login too, where ExHentai asks whether the user is signed in.
        #expect(harness.cookie(CookieName.ipbMemberId, Self.forum) == "7")
        await harness.session.loginUpkeep?.value
        // ExHentai refused (an empty page), so the site is E-Hentai.
        #expect(harness.settings.galleryHost == .ehentai)
    }

    @Test func webSignInWithExhentaisCookieSelectsExhentai() async throws {
        let harness = try await AccountHarness()
        harness.transport.on(.settingsPage, reply: AccountFixture.settings)
        harness.cookies.setOrEditCookie(for: GalleryHost.ehentai.url, name: CookieName.ipbMemberId, value: "old")
        let model = harness.make { SignInModel() }
        model.openWebPage()

        model.webSignInDidFinish(cookies: Self.forumLogin + [
            WebCookie(name: "cf_clearance", value: "x", domain: ".e-hentai.org"),
            WebCookie(name: CookieName.igneous, value: "ig", domain: ".exhentai.org"),
            WebCookie(name: CookieName.ipbMemberId, value: "7", domain: ".exhentai.org"),
            WebCookie(name: CookieName.ipbPassHash, value: "hash", domain: ".exhentai.org")
        ])

        #expect(model.step == .done)
        #expect(harness.cookies.hasExhentaiLogin)
        #expect(harness.settings.galleryHost == .exhentai)
        #expect(harness.cookie(CookieName.ipbMemberId, GalleryHost.ehentai.url) == "7")
        #expect(harness.cookie(CookieName.igneous, URL(string: "https://s.exhentai.org/")!) == "ig")
        #expect(harness.cookie("cf_clearance", Self.forum).isEmpty)
        await harness.session.loginUpkeep?.value
        // ExHentai's cookie came with the sign-in, so the upkeep does not ask for one.
        #expect(harness.requests("GET", path: "/").isEmpty)
    }

    @Test func webSignInNeverTakesIgneousFromEhentai() async throws {
        let cookie = WebCookie(name: CookieName.igneous, value: "ig", domain: ".e-hentai.org")
        #expect(cookie.adoptedDomain == nil)
        #expect(!WebSignIn.hasExhentaiCookie([cookie]))
        #expect(WebSignIn.hasExhentaiCookie([WebCookie(name: CookieName.igneous, value: "ig", domain: "exhentai.org")]))
        #expect(!WebSignIn.hasExhentaiCookie([
            WebCookie(name: CookieName.igneous, value: CookieValueConstant.mystery, domain: ".exhentai.org")
        ]))
    }

    @Test func webSignInStepsFollowTheWebView() {
        #expect(WebSignIn.isForumSignedIn(at: URL(string: "https://forums.e-hentai.org/index.php?act=Login&CODE=01")!))
        #expect(!WebSignIn.isForumSignedIn(at: EhEndpoints.webLogin))
        // A forum page while ExHentai is asked may be a challenge for the user: it goes on.
        #expect(!WebSignIn.endsAfterLoad(at: URL(string: "https://forums.e-hentai.org/remoteapi.php?ex=a")!))
        #expect(WebSignIn.endsAfterLoad(at: URL(string: "https://exhentai.org/")!))
    }

    @Test func webSignInWithoutTheForumsLoginGoesBackAndSaysSo() async throws {
        let harness = try await AccountHarness()
        let model = harness.make { SignInModel() }
        model.openWebPage()

        // The member id without the pass hash is not a login.
        model.webSignInDidFinish(cookies: [Self.forumLogin[0]])

        #expect(model.step == .start)
        #expect(model.didFail)
        #expect(!harness.session.isLoggedIn)
        #expect(harness.session.loginUpkeep == nil)

        // Trying again clears the notice.
        model.openWebPage()
        #expect(!model.didFail)
    }

    @Test func cookiesHandedOverOutsideTheWebStepAreIgnored() async throws {
        let harness = try await AccountHarness()
        let model = harness.make { SignInModel() }

        model.webSignInDidFinish(cookies: Self.forumLogin)

        #expect(model.step == .start)
        #expect(!harness.session.isLoggedIn)
    }

    @Test func theConfirmationStaysForItsTimeAndThenTheSheetCloses() async throws {
        let harness = try await AccountHarness()
        harness.transport.on(.igneous, reply: .status(200))
        harness.transport.on(.settingsPage, reply: AccountFixture.settings)
        let clock = TestClock()
        let model = withDependencies { $0.continuousClock = clock } operation: {
            harness.make { SignInModel() }
        }

        // Nothing to confirm before the sign-in.
        await model.confirm()
        #expect(!model.isFinished)

        model.openWebPage()
        model.webSignInDidFinish(cookies: Self.forumLogin)
        let confirming = Task { await model.confirm() }
        await clock.advance(by: SignInModel.confirmationTime - .milliseconds(1))
        #expect(!model.isFinished)
        await clock.advance(by: .milliseconds(1))
        await confirming.value
        #expect(model.isFinished)
    }

    @Test func aSheetClosedDuringTheConfirmationDoesNotFinishLater() async throws {
        let harness = try await AccountHarness()
        harness.transport.on(.igneous, reply: .status(200))
        harness.transport.on(.settingsPage, reply: AccountFixture.settings)
        let clock = TestClock()
        let model = withDependencies { $0.continuousClock = clock } operation: {
            harness.make { SignInModel() }
        }
        model.openWebPage()
        model.webSignInDidFinish(cookies: Self.forumLogin)

        let confirming = Task { await model.confirm() }
        await clock.advance(by: .milliseconds(100))
        confirming.cancel()
        await confirming.value

        #expect(!model.isFinished)
        #expect(harness.session.isLoggedIn)
    }
}
