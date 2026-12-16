import EhModels
import EhParser
import Foundation

extension EhClient {
    /// Signs in and stores the session cookies. Throws when the server did not accept the
    /// credentials.
    ///
    /// The forum answers with a page either way, so success is decided by whether the cookie
    /// jar holds a complete login afterwards (`didLogin`), after storing the response's
    /// credentials (responses served through domain fronting skip the session's own cookie
    /// handling). Throws `AppError.challenged` when Cloudflare's challenge answered
    /// instead of the forum, which no form sent from here can pass, and
    /// `AppError.loginNotAccepted` when the forum answered without signing in.
    public func login(username: String, password: String) async throws {
        try await perform { builder in
            let request = builder.login(username: username, password: password)
            let response = try await send(request)
            if ResponseClassifier.isChallenge(ResponseSnapshot(request: request, response: response)) {
                throw AppError.challenged
            }
            cookies.setCredentials(response: response.response)
            guard cookies.didLogin else { throw AppError.loginNotAccepted }
        }
    }

    /// Requests exhentai.org once so that the server issues the `igneous` cookie, and stores
    /// it.
    ///
    /// ExHentai sends a request without `igneous` through the forum (`remoteapi.php`), which
    /// sends it back with `igneous` when the forum's cookies sign it in; the session stores the
    /// cookies set on the way. When no usable `igneous` came back, the `yay` cookie the way
    /// back set is removed (it blanks ExHentai for half a day) and this throws
    /// `AppError.challenged` if the forum challenged the request, else
    /// `AppError.exhentaiAccessDenied` (no forum sign-in, or an account without ExHentai).
    public func fetchIgneous() async throws {
        try await perform { _ in
            // With e-hentai.org's cookies, ExHentai's front page makes the site issue `igneous`.
            let request = RequestEncoding.get(EhEndpoints.exhentai)
            let response = try await send(request)
            cookies.setCredentials(response: response.response)
            guard !cookies.hasExhentaiLogin else { return }
            cookies.removeYay()
            let snapshot = ResponseSnapshot(request: request, response: response)
            throw ResponseClassifier.isChallenge(snapshot) ? AppError.challenged : AppError.exhentaiAccessDenied
        }
    }

    /// Whether the account has the app's own settings profile, and its index.
    public func verifyEhProfile() async throws -> VerifyEhProfileResponse {
        try await perform { builder in
            let data = try await body(builder.uConfigURL)
            let document = try Parser.htmlDocument(data: data)
            return try Parser.parseProfileIndex(doc: document)
        }
    }

    /// Performs a profile action (create, delete, rename, make default, select) and returns
    /// the resulting settings.
    public func ehProfile(
        action: EhProfileAction?, name: String? = nil, set: Int? = nil
    ) async throws -> EhSetting {
        try await perform { builder in
            try await ehSetting(builder.ehProfile(action: action, name: name, set: set))
        }
    }

    public func ehSetting() async throws -> EhSetting {
        try await perform { builder in
            try await ehSetting(RequestEncoding.get(builder.uConfigURL))
        }
    }

    public func submitEhSetting(_ ehSetting: EhSetting) async throws -> EhSetting {
        try await perform { builder in
            try await self.ehSetting(builder.submitEhSettingChanges(ehSetting))
        }
    }

    /// Names of the account's ten favorites categories, by index.
    public func favoriteCategories() async throws -> [Int: String] {
        try await perform { builder in
            let data = try await body(builder.uConfigURL)
            let document = try Parser.htmlDocument(data: data)
            return try Parser.parseFavoriteCategories(doc: document)
        }
    }

    /// The daily "New Dawn" greeting from e-hentai.org's news page, the only place that shows it.
    public func greeting() async throws -> Greeting {
        try await perform { _ in
            let data = try await body(EhEndpoints.news)
            let document = try Parser.htmlDocument(data: data)
            return try Parser.parseGreeting(doc: document)
        }
    }
}

private extension EhClient {
    /// The settings page that `uconfig.php` answers every GET and POST with.
    func ehSetting(_ request: URLRequest) async throws -> EhSetting {
        let data = try await body(request)
        let document = try Parser.htmlDocument(data: data)
        return try Parser.parseEhSetting(doc: document)
    }
}
