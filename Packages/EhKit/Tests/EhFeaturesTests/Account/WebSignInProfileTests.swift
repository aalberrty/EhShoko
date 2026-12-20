import Dependencies
@testable import EhCore
@testable import EhFeatures
import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Testing

/// The web sign-in's profile step over a scripted page. Names and pictures are invented.
@MainActor @Suite struct WebSignInProfileTests {
    private let clock = TestClock()
    private let avatar = URL(string: "https://forums.e-hentai.org/uploads/av-1.png")!
    private let forumCookies = [
        WebCookie(name: CookieName.ipbMemberId, value: "4242", domain: ".e-hentai.org"),
        WebCookie(name: CookieName.ipbPassHash, value: "hash", domain: ".e-hentai.org")
    ]

    private static func profilePage(name: String = "Example Reader", picture: String? = nil) -> String {
        let image = picture.map { #"<img src="\#($0)">"# } ?? ""
        return #"<html><body><table class="ipbtable"><tr><td><div id="profilename">\#(name)</div>\#(image)</td></tr></table></body></html>"#
    }

    private var plainPicture: WebImage {
        WebImage(contentType: "image/png", base64: TestImages.plainPNG().base64EncodedString())
    }

    private func read(_ harness: AccountHarness, page: WebSignInPage, cookies: [WebCookie]? = nil) async {
        await withDependencies {
            $0.userStore = harness.user
            $0.accountPictures = harness.pictures
            $0.continuousClock = clock
        } operation: {
            await WebSignInProfile.read(cookies: cookies ?? forumCookies, page: page)
        }
    }

    private func pictureFiles(_ harness: AccountHarness) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: harness.pictures.directory.path(percentEncoded: false))) ?? []
    }

    // MARK: The address

    @Test func profileAddressComesFromTheForumsMemberID() {
        #expect(
            WebSignInProfile.profileURL(in: forumCookies)
                == URL(string: "https://forums.e-hentai.org/index.php?showuser=4242")
        )
        let exhentaiOnly = [WebCookie(name: CookieName.ipbMemberId, value: "4242", domain: ".exhentai.org")]
        #expect(WebSignInProfile.profileURL(in: exhentaiOnly) == nil)
        let odd = [WebCookie(name: CookieName.ipbMemberId, value: "42&x=1", domain: ".e-hentai.org")]
        #expect(WebSignInProfile.profileURL(in: odd) == nil)
        #expect(WebSignInProfile.profileURL(in: []) == nil)
    }

    // MARK: Found

    @Test func nameAndPictureAreStored() async throws {
        let harness = try await AccountHarness()
        let opened = Calls()
        let fetched = Calls()
        let picture = plainPicture
        let page = WebSignInPage(
            openPage: { [avatar] url in
                opened.urls.append(url)
                return Self.profilePage(picture: avatar.absoluteString)
            },
            fetchImage: { url in
                fetched.urls.append(url)
                return picture
            }
        )

        await read(harness, page: page)

        #expect(opened.urls == [URL(string: "https://forums.e-hentai.org/index.php?showuser=4242")!])
        #expect(fetched.urls == [avatar])
        #expect(harness.user.displayName == "Example Reader")
        #expect(harness.user.avatarURL == avatar)
        let file = try #require(harness.user.pictureFile)
        let url = try #require(harness.pictures.fileURL(named: file))
        #expect(try Data(contentsOf: url) == TestImages.plainPNG())
    }

    @Test func aProfileWithoutPictureStoresTheNameAndRemovesAnEarlierPicture() async throws {
        let harness = try await AccountHarness()
        _ = try await harness.pictures.save(TestImages.plainPNG(), contentType: "image/png")
        let fetched = Calls()
        let page = WebSignInPage(
            openPage: { _ in Self.profilePage() },
            fetchImage: { fetched.urls.append($0); return nil }
        )

        await read(harness, page: page)

        #expect(fetched.urls.isEmpty)
        #expect(harness.user.displayName == "Example Reader")
        #expect(harness.user.pictureFile == nil)
        #expect(pictureFiles(harness).isEmpty)
    }

    @Test(arguments: [
        WebImage?.none,
        WebImage(contentType: "text/html", base64: Data("<html>".utf8).base64EncodedString()),
        WebImage(contentType: "image/png", base64: Data("not an image".utf8).base64EncodedString()),
        WebImage(contentType: "image/png", base64: "%%%")
    ])
    func aPictureThatCannotBeHadLeavesTheNameOnly(answer: WebImage?) async throws {
        let harness = try await AccountHarness()
        let page = WebSignInPage(
            openPage: { [avatar] _ in Self.profilePage(picture: avatar.absoluteString) },
            fetchImage: { _ in answer }
        )

        await read(harness, page: page)

        #expect(harness.user.displayName == "Example Reader")
        #expect(harness.user.pictureFile == nil)
        #expect(pictureFiles(harness).isEmpty)
    }

    @Test func aFailedPictureFetchLeavesTheNameOnly() async throws {
        let harness = try await AccountHarness()
        let page = WebSignInPage(
            openPage: { [avatar] _ in Self.profilePage(picture: avatar.absoluteString) },
            fetchImage: { _ in throw URLError(.cancelled) }
        )
        await read(harness, page: page)
        #expect(harness.user.displayName == "Example Reader")
        #expect(harness.user.pictureFile == nil)
    }

    // MARK: Skipped

    @Test func aPageThatDoesNotLoadIsSkipped() async throws {
        let harness = try await AccountHarness()
        harness.user.apply(User(credits: "10"))
        let page = WebSignInPage(openPage: { _ in throw URLError(.timedOut) }, fetchImage: { _ in nil })

        await read(harness, page: page)

        #expect(harness.user.user == User(credits: "10"))
    }

    @Test func aChallengeOrAPageWithoutTheNameIsSkipped() async throws {
        let harness = try await AccountHarness()
        let fetched = Calls()
        for html in [
            #"<html><head><title>Just a moment...</title></head><body><div class="main-content"></div></body></html>"#,
            #"<html><body><table class="ipbtable"><tr><td>Board message</td></tr></table></body></html>"#
        ] {
            let page = WebSignInPage(openPage: { _ in html }, fetchImage: { fetched.urls.append($0); return nil })
            await read(harness, page: page)
        }
        #expect(fetched.urls.isEmpty)
        #expect(harness.user.user == User())
    }

    @Test func withoutTheForumsMemberIDNothingIsOpened() async throws {
        let harness = try await AccountHarness()
        let opened = Calls()
        let page = WebSignInPage(openPage: { opened.urls.append($0); return "" }, fetchImage: { _ in nil })
        await read(harness, page: page, cookies: [])
        #expect(opened.urls.isEmpty)
    }

    // MARK: Time limit

    @Test func aPageStillLoadingAtTheTimeLimitIsSkipped() async throws {
        let harness = try await AccountHarness()
        let page = WebSignInPage(
            openPage: { [clock] _ in
                await clock.advance(by: WebSignInProfile.timeLimit)
                try await Task.sleep(for: .seconds(3600))
                return Self.profilePage()
            },
            fetchImage: { _ in nil }
        )

        await read(harness, page: page)

        #expect(harness.user.displayName == nil)
    }

    @Test func aPictureStillLoadingAtTheTimeLimitLeavesTheNameOnly() async throws {
        let harness = try await AccountHarness()
        let page = WebSignInPage(
            openPage: { [avatar] _ in Self.profilePage(picture: avatar.absoluteString) },
            fetchImage: { [clock] _ in
                await clock.advance(by: WebSignInProfile.timeLimit)
                try await Task.sleep(for: .seconds(3600))
                return nil
            }
        )

        await read(harness, page: page)

        #expect(harness.user.displayName == "Example Reader")
        #expect(harness.user.pictureFile == nil)
    }

    @Test func justBeforeTheTimeLimitTheStepStillFinishes() async throws {
        let harness = try await AccountHarness()
        let page = WebSignInPage(
            openPage: { [clock] _ in
                await clock.advance(by: WebSignInProfile.timeLimit - .milliseconds(1))
                return Self.profilePage()
            },
            fetchImage: { _ in nil }
        )
        await read(harness, page: page)
        #expect(harness.user.displayName == "Example Reader")
    }

    @Test func closingTheSheetStopsTheStep() async throws {
        let harness = try await AccountHarness()
        let started = AsyncStream<Void>.makeStream()
        let page = WebSignInPage(
            openPage: { _ in
                started.continuation.yield()
                try await Task.sleep(for: .seconds(3600))
                return Self.profilePage()
            },
            fetchImage: { _ in nil }
        )
        let step = Task { await read(harness, page: page) }
        for await _ in started.stream { break }

        step.cancel()
        await step.value

        #expect(harness.user.displayName == nil)
    }

    // MARK: Sign-out

    @Test func signOutForgetsTheNameAndRemovesThePicture() async throws {
        let harness = try await AccountHarness()
        harness.setLogin(on: .ehentai)
        harness.session.cookiesDidChange()
        let file = try await harness.pictures.save(TestImages.plainPNG(), contentType: "image/png")
        harness.user.updateForumProfile(ForumProfile(displayName: "Example Reader", avatarURL: avatar), pictureFile: file)
        let model = harness.make { AccountSettingModel() }

        await model.logout()

        #expect(harness.user.displayName == nil && harness.user.avatarURL == nil && harness.user.pictureFile == nil)
        #expect(pictureFiles(harness).isEmpty)
    }
}

/// The addresses a scripted page was asked for.
private final class Calls {
    var urls: [URL] = []
}
