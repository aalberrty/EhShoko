import Dependencies
import EhCore
import EhModels
import EhNetworking
import Foundation
import Observation

/// The login screen: username / password login and the web login.
@Observable public final class LoginModel {
    nonisolated public enum Field: Hashable, Sendable {
        case username
        case password
    }

    public var username = ""
    public var password = ""
    public var focusedField: Field?
    public private(set) var loginState: LoadingState = .idle
    /// Bumped when a login attempt starts, for the start haptic.
    public private(set) var attemptCount = 0
    /// Set once a login succeeded; the screen then closes.
    public private(set) var didLogin = false
    /// The forum login page shown in a web view, when presented. Presented again from a
    /// failed sign-in, whose screen offers it.
    public var webLoginURL: URL?

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.cookieStore) private var cookies
    @ObservationIgnored @Dependency(\.accountSession) private var session
    @ObservationIgnored @Dependency(\.settings) private var settings

    public init() {}

    public var isLoginDisabled: Bool {
        username.isEmpty || password.isEmpty
    }

    /// The web login opens a page directly, which domain fronting cannot route.
    public var isWebLoginAvailable: Bool {
        !settings.bypassesSNIFiltering
    }

    /// Return on the username field moves to the password; return on the password logs in.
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

    /// The web sign-in has finished (`WebSignIn`): adopts the sign-in cookies its web view
    /// holds, each on its site's domain, so that the forum's reach forums.e-hentai.org (where
    /// ExHentai now asks about the user) and ExHentai's `igneous` reaches its image host.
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
