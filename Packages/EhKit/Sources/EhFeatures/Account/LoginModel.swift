import Dependencies
import EhCore
import EhModels
import EhNetworking
import EhParser
import Foundation
import Observation

/// Credentials and web sign-in screen model.
@Observable public final class LoginModel {
    nonisolated public enum Field: Hashable, Sendable {
        case username
        case password
    }

    public var username = ""
    public var password = ""
    public var focusedField: Field?
    public private(set) var loginState: LoadingState = .idle
    public private(set) var attemptCount = 0
    public private(set) var didLogin = false
    public var webLoginURL: URL?

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.cookieStore) private var cookies
    @ObservationIgnored @Dependency(\.accountSession) private var session
    @ObservationIgnored @Dependency(\.settings) private var settings

    public init() {}

    public var isLoginDisabled: Bool { username.isEmpty || password.isEmpty }
    public var isWebLoginAvailable: Bool { !settings.bypassesSNIFiltering }

    public func submit() async {
        if focusedField == .username {
            focusedField = .password
        } else {
            await login()
        }
    }

    public func login() async {
        guard !isLoginDisabled, !loginState.isLoading else { return }
        focusedField = nil
        loginState = .loading
        attemptCount += 1
        do {
            try await client.login(username: username, password: password)
            succeed()
        } catch is CancellationError {
            loginState = .idle
        } catch {
            loginState = .failed(error as? AppError ?? .unknown)
            session.cookiesDidChange()
        }
    }

    public func presentWebLogin() {
        guard isWebLoginAvailable else { return }
        webLoginURL = EhEndpoints.webLogin
    }

    public func webLoginDidFinish(cookies webCookies: [WebCookie]) {
        webLoginURL = nil
        for cookie in webCookies {
            guard let domain = cookie.adoptedDomain, !cookie.value.isEmpty else { continue }
            cookies.adoptCookie(name: cookie.name, value: cookie.value, domain: domain)
        }
        if cookies.didLogin {
            succeed()
        } else {
            loginState = .failed(.unknown)
            session.cookiesDidChange()
        }
    }

    private func succeed() {
        loginState = .idle
        session.loginDidComplete()
        didLogin = true
    }
}

// MARK: - Web sign-in rules & cookies

nonisolated public enum WebSignIn {
    public static let exhentaiURL = EhEndpoints.exhentai

    public static func isForumSignedIn(at url: URL) -> Bool {
        EhURL.isLoginCompletionURL(url)
    }

    public static func hasExhentaiCookie(_ cookies: [WebCookie]) -> Bool {
        cookies.contains { cookie in
            cookie.name == CookieName.igneous && cookie.host == .exhentai
                && !cookie.value.isEmpty && cookie.value != CookieValueConstant.mystery
        }
    }

    public static func endsAfterLoad(at url: URL) -> Bool {
        !isForum(url)
    }

    public static func isForum(_ url: URL) -> Bool {
        url.host()?.lowercased() == forumHost
    }

    private static let forumHost = "forums.e-hentai.org"
}

nonisolated public struct WebCookie: Sendable, Hashable {
    public var name: String
    public var value: String
    public var domain: String

    public init(name: String, value: String, domain: String) {
        self.name = name
        self.value = value
        self.domain = domain
    }

    var host: GalleryHost? {
        let domain = domain.lowercased()
        if domain == "exhentai.org" || domain.hasSuffix(".exhentai.org") { return .exhentai }
        if domain == "e-hentai.org" || domain.hasSuffix(".e-hentai.org") { return .ehentai }
        return nil
    }

    var adoptedDomain: String? {
        guard CookieName.loginNames.contains(name) else { return nil }
        switch host {
        case .exhentai: return CookieStore.exhentaiDomain
        case .ehentai where name != CookieName.igneous: return CookieStore.ehentaiDomain
        default: return nil
        }
    }
}

nonisolated extension CookieName {
    static var loginNames: Set<String> { [igneous, ipbMemberId, ipbPassHash] }
}

// MARK: - Web sign-in forum profile

public struct WebSignInPage {
    public var openPage: @MainActor (URL) async throws -> String
    public var fetchImage: @MainActor (URL) async throws -> WebImage?

    public init(
        openPage: @escaping @MainActor (URL) async throws -> String,
        fetchImage: @escaping @MainActor (URL) async throws -> WebImage?
    ) {
        self.openPage = openPage
        self.fetchImage = fetchImage
    }
}

nonisolated public struct WebImage: Sendable, Equatable {
    public var contentType: String
    public var base64: String

    public init(contentType: String, base64: String) {
        self.contentType = contentType
        self.base64 = base64
    }
}

/// Reads the signed-in user's forum display name and avatar within `timeLimit`.
public enum WebSignInProfile {
    public static let timeLimit = Duration.seconds(4)

    public static func profileURL(in cookies: [WebCookie]) -> URL? {
        let memberID = cookies.first {
            $0.name == CookieName.ipbMemberId && $0.host == .ehentai
        }?.value
        guard let memberID, !memberID.isEmpty, memberID.allSatisfy(\.isASCIIDigit) else { return nil }
        return EhEndpoints.forum.appending(queryItems: [URLQueryItem(name: "showuser", value: memberID)])
    }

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
