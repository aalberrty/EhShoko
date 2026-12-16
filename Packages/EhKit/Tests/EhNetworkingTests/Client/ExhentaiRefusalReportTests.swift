@testable import EhNetworking
import EhModels
import EhTestSupport
import Foundation
import Testing

/// Which reported failures say that ExHentai would not let the session in
/// (`EhClientFailure.isExhentaiRefusal`), the signal that moves the app back to E-Hentai.
struct ExhentaiRefusalReportTests {
    @Test func exhentaisEmptyPageIsARefusal() async {
        let harness = ClientHarness(host: .exhentai, reply: .status(200))

        _ = try? await harness.client.favoriteCategories()

        #expect(harness.failures.all.map(\.isExhentaiRefusal) == [true])
    }

    @Test func theForumsChallengeOnTheWayToExhentaiIsARefusal() async {
        let harness = ClientHarness(host: .exhentai, reply: .forumChallenge)

        _ = try? await harness.client.favoriteCategories()

        #expect(harness.failures.all.map(\.error) == [.challenged])
        #expect(harness.failures.all.map(\.isExhentaiRefusal) == [true])
    }

    @Test func theSignInFormsChallengeIsNotOne() async {
        let harness = ClientHarness(
            reply: .html(SitePages.challenge, status: 403, headers: SitePages.challengeHeaders)
        )

        _ = try? await harness.client.login(username: "user", password: "pass")

        #expect(harness.failures.all.map(\.isExhentaiRefusal) == [false])
    }

    @Test func anUnreadablePageOnExhentaiIsNotOne() async {
        let harness = ClientHarness(host: .exhentai, reply: .html("<html><body>Something else</body></html>"))

        _ = try? await harness.client.favoriteCategories()

        #expect(harness.failures.all.map(\.error) == [.parseFailed])
        #expect(harness.failures.all.map(\.isExhentaiRefusal) == [false])
    }

    @Test func eHentaisLoginPromptIsNotOne() async {
        let harness = ClientHarness(
            reply: .html("<html><body>This page requires you to log on.</body></html>")
        )

        _ = try? await harness.client.favoriteCategories()

        #expect(harness.failures.all.map(\.error) == [.loginRequired])
        #expect(harness.failures.all.map(\.isExhentaiRefusal) == [false])
    }
}
