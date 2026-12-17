import EhModels
import Foundation

/// Builds every request the app sends to the site, for one selected `GalleryHost`.
///
/// Pure: it reads no globals, cookies or user defaults. Anything an operation needs
/// beyond the host (api key, member id, gallery id and token, cursors, …) is a parameter.
/// A few endpoints only exist on one site and ignore the host; see `EhEndpoints`. A page that is
/// only a GET of one address has no method here: `EhClient` asks for the address.
public struct EhRequestBuilder: Sendable, Hashable {
    public let host: GalleryHost

    public init(host: GalleryHost) {
        self.host = host
    }
}

// MARK: Host-relative endpoints

extension EhRequestBuilder {
    /// `https://e-hentai.org/` or `https://exhentai.org/`; the front page.
    public var hostURL: URL { host.url }
    /// The tag watching / hiding page, shown in a web view.
    public var myTagsURL: URL { hostURL.appendingPathComponent("mytags") }
    /// The torrents page of a gallery; also shown to the user as a copyable link.
    public func galleryTorrentsURL(gid: String, token: String) -> URL {
        galleryTorrentsPage.appendingQueryItems([
            RequestEncoding.item(.gid, gid),
            RequestEncoding.item(.token, token)
        ])
    }

    var apiURL: URL { hostURL.appendingPathComponent("api.php") }
    /// The account's settings, with its profiles and the names of its favorites categories.
    var uConfigURL: URL { hostURL.appendingPathComponent("uconfig.php") }
    var galleryPopupsURL: URL { hostURL.appendingPathComponent("gallerypopups.php") }
    var popularURL: URL { hostURL.appendingPathComponent("popular") }
    var watchedURL: URL { hostURL.appendingPathComponent("watched") }
    var favoritesURL: URL { hostURL.appendingPathComponent("favorites.php") }
    private var galleryTorrentsPage: URL { hostURL.appendingPathComponent("gallerytorrents.php") }
}

/// Endpoints that do not follow the selected host.
public enum EhEndpoints {
    public static let ehentai = GalleryHost.ehentai.url
    public static let exhentai = GalleryHost.exhentai.url

    // Static URLs that are valid by construction.
    public static let forum = URL(string: "https://forums.e-hentai.org/index.php")!
    /// The forum login form; the site answers a successful login with cookies.
    public static let login = forum.appendingQueryItems([
        RequestEncoding.item(.act, RequestQueryValue.loginAct),
        RequestEncoding.item(.code, RequestQueryValue.zeroOne)
    ])
    /// The forum login page opened in a web view.
    public static let webLogin = forum.appendingQueryItems([RequestEncoding.item(.act, RequestQueryValue.loginAct)])
    /// News page: only e-hentai.org shows the daily greeting.
    public static let news = ehentai.appendingPathComponent("news.php")
    /// Toplists exist only on e-hentai.org.
    public static let toplist = ehentai.appendingPathComponent("toplist.php")

    private static let github = URL(string: "https://github.com/")!
    private static let githubAPI = URL(string: "https://api.github.com/repos/")!

    /// GitHub's latest-release API for the language's tag translation database; its
    /// `published_at` tells whether the local copy is out of date.
    static func tagTranslatorRelease(language: TranslatableLanguage) -> URL {
        githubAPI.appendingPathComponent("\(language.repoName)/releases/latest")
    }

    /// The database asset of the language's latest release.
    static func tagTranslatorDownload(language: TranslatableLanguage) -> URL {
        github.appendingPathComponent("\(language.repoName)/releases/latest/download/\(language.remoteFilename)")
    }
}
