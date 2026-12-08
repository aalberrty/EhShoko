import Dependencies
import EhCore
import EhModels
import EhNetworking
import EhParser
import Foundation

/// What the profile step asks of the sign-in's web view. Both run in the page, on the forum's
/// own origin, which has passed the forum's challenge; a plain request would not.
public struct WebSignInPage {
    /// Loads `url` in the web view and returns the page's HTML once it has loaded.
    public var openPage: @MainActor (URL) async throws -> String
    /// Fetches `url` from inside the page: its type and bytes, or `nil` when the answer is not
    /// an image or is larger than `AccountPictureStore.maximumByteCount`.
    public var fetchImage: @MainActor (URL) async throws -> WebImage?

    public init(
        openPage: @escaping @MainActor (URL) async throws -> String,
        fetchImage: @escaping @MainActor (URL) async throws -> WebImage?
    ) {
        self.openPage = openPage
        self.fetchImage = fetchImage
    }
}

/// An image a page fetched, as the page hands it over.
nonisolated public struct WebImage: Sendable, Equatable {
    public var contentType: String
    public var base64: String

    public init(contentType: String, base64: String) {
        self.contentType = contentType
        self.base64 = base64
    }
}

/// The web sign-in's profile step: once the forum has accepted the sign-in, its web view reads
/// the user's name and picture from the forum's profile page (legacy `fetchUserInfo`, which
/// asked with a plain request the forum now challenges).
///
/// It is bounded by `timeLimit` and never fails the sign-in: a page that does not load, a
/// challenge, a page without the name or a picture that cannot be had leaves what it could
/// not get unknown, and Settings shows "Signed in" and the default picture for it.
public enum WebSignInProfile {
    /// How long the step may hold "Finishing sign-in…" before the sign-in goes on without it.
    public static let timeLimit = Duration.seconds(4)

    /// The profile page of the member the forum's cookies name.
    public static func profileURL(in cookies: [WebCookie]) -> URL? {
        let memberID = cookies.first {
            $0.name == CookieName.ipbMemberId && $0.host == .ehentai
        }?.value
        guard let memberID, !memberID.isEmpty, memberID.allSatisfy(\.isASCIIDigit) else { return nil }
        return EhEndpoints.forum.appending(queryItems: [URLQueryItem(name: "showuser", value: memberID)])
    }

    /// Reads the profile in `page` and stores what it found. Returns within `timeLimit`
    /// (plus the time to save a small file), or at once when cancelled.
    public static func read(cookies: [WebCookie], page: WebSignInPage) async {
        guard let url = profileURL(in: cookies), !Task.isCancelled else { return }
        @Dependency(\.continuousClock) var clock
        @Dependency(\.userStore) var userStore
        @Dependency(\.accountPictures) var pictures

        let race = ProfileRace()
        guard let found = await race.run(limit: timeLimit, clock: clock, work: { progress in
            await fetch(url, page: page, progress: progress)
        }), !Task.isCancelled else { return }

        var pictureFile: String?
        if let picture = found.picture {
            pictureFile = try? await pictures.save(picture.data, contentType: picture.contentType)
        }
        if pictureFile == nil {
            await pictures.removeAll()
        }
        userStore.updateForumProfile(found.profile, pictureFile: pictureFile)
    }

    /// What the step found: the name always, the picture when it could be had.
    nonisolated struct Found: Sendable {
        var profile: ForumProfile
        var picture: Picture?
    }

    nonisolated struct Picture: Sendable {
        var contentType: String
        var data: Data
    }

    private static func fetch(_ url: URL, page: WebSignInPage, progress: ProfileRace) async {
        guard let html = try? await page.openPage(url), let profile = await parse(html) else { return }
        progress.found = Found(profile: profile)
        guard let avatar = profile.avatarURL,
              let image = try? await page.fetchImage(avatar),
              let picture = await decode(image)
        else { return }
        progress.found = Found(profile: profile, picture: picture)
    }

    @concurrent nonisolated private static func parse(_ html: String) async -> ForumProfile? {
        guard let doc = try? Parser.htmlDocument(data: Data(html.utf8)) else { return nil }
        return try? Parser.parseForumProfile(doc: doc)
    }

    @concurrent nonisolated private static func decode(_ image: WebImage) async -> Picture? {
        guard let data = Data(base64Encoded: image.base64) else { return nil }
        return Picture(contentType: image.contentType, data: data)
    }
}

/// Runs the step's work against its time limit. The work records what it has found so far in
/// `found`; the race ends when the work does (with everything) or when the time is up or the
/// caller is cancelled (with what was found by then, the name without the picture, say).
/// The work is cancelled when the race ends; the web view's next page stops what it left.
final class ProfileRace {
    var found: WebSignInProfile.Found?
    private var continuation: CheckedContinuation<Void, Never>?
    private var tasks: [Task<Void, Never>] = []
    private var isCancelled = false

    func run(
        limit: Duration, clock: any Clock<Duration>, work: @escaping (ProfileRace) async -> Void
    ) async -> WebSignInProfile.Found? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                tasks = [
                    Task { await work(self); self.finish() },
                    Task {
                        try? await clock.sleep(for: limit)
                        self.finish()
                    }
                ]
            }
        } onCancel: {
            Task { @MainActor in self.cancel() }
        }
        tasks.forEach { $0.cancel() }
        return isCancelled ? nil : found
    }

    private func cancel() {
        isCancelled = true
        finish()
    }

    private func finish() {
        continuation?.resume()
        continuation = nil
    }
}

private extension Character {
    var isASCIIDigit: Bool { isASCII && isNumber }
}
