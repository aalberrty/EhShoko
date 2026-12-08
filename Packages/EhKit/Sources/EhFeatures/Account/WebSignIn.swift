import EhModels
import EhNetworking
import Foundation

/// The steps of the web sign-in, decided from where its web view is and what it holds.
///
/// 1. The forum's sign-in page, which the user fills in (and where a browser passes the
///    forum's Cloudflare challenge on its own).
/// 2. Once the forum shows its signed-in page, the same web view loads exhentai.org. ExHentai
///    asks the forum about the user (`remoteapi.php`) and comes back with `igneous`, which
///    only a browser carrying the forum's cookies receives now. The app covers the page.
/// 3. It ends when `igneous` is in the web view's store, or when a load ends anywhere but on
///    the forum (an account without ExHentai ends on ExHentai's empty page), or when the user
///    closes the sheet; the cookies are then handed to `LoginModel.webLoginDidFinish`.
nonisolated public enum WebSignIn {
    /// Loaded once the forum has signed in.
    public static let exhentaiURL = EhEndpoints.exhentai

    /// The forum's page after a successful sign-in.
    public static func isForumSignedIn(at url: URL) -> Bool {
        EhURL.isLoginCompletionURL(url)
    }

    /// The cookies hold a usable `igneous` of ExHentai.
    public static func hasExhentaiCookie(_ cookies: [WebCookie]) -> Bool {
        cookies.contains { cookie in
            cookie.name == CookieName.igneous && cookie.host == .exhentai
                && !cookie.value.isEmpty && cookie.value != CookieValueConstant.mystery
        }
    }

    /// Whether a load that ended at `url` while ExHentai was being asked ends the sign-in.
    /// A page of the forum does not: it may be a challenge for the user to answer.
    public static func endsAfterLoad(at url: URL) -> Bool {
        !isForum(url)
    }

    /// Whether the page is the forum's, which the user may have to answer.
    public static func isForum(_ url: URL) -> Bool {
        url.host()?.lowercased() == forumHost
    }

    private static let forumHost = "forums.e-hentai.org"
}

/// A cookie read from the web view's store.
nonisolated public struct WebCookie: Sendable, Hashable {
    public var name: String
    public var value: String
    public var domain: String

    public init(name: String, value: String, domain: String) {
        self.name = name
        self.value = value
        self.domain = domain
    }

    /// The site the cookie belongs to; forum cookies (`.e-hentai.org`) count as E-Hentai.
    var host: GalleryHost? {
        let domain = domain.lowercased()
        if domain == "exhentai.org" || domain.hasSuffix(".exhentai.org") { return .exhentai }
        if domain == "e-hentai.org" || domain.hasSuffix(".e-hentai.org") { return .ehentai }
        return nil
    }

    /// The domain the app keeps the cookie on, or `nil` for a cookie it does not keep: only
    /// the sign-in cookies, on their site's whole domain, and `igneous` only from ExHentai.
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
    /// The three cookies that make up a login.
    static var loginNames: Set<String> { [igneous, ipbMemberId, ipbPassHash] }
}
