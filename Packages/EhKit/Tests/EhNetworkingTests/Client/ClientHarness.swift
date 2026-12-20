import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Synchronization
import Testing

/// A client on a `StubTransport` and an in-memory cookie jar, with a host tests can switch.
struct ClientHarness {
    let transport = StubTransport()
    let storage = InMemoryCookieStorage()
    /// What the client reported to `onFailure`.
    let failures = FailureLog()
    private let selectedHost: HostBox

    /// - Parameter reply: When given, what every request is answered with.
    init(host: GalleryHost = .ehentai, reply: StubTransport.Reply? = nil) {
        selectedHost = HostBox(host)
        if let reply { transport.on(.any, reply: reply) }
    }

    var client: EhClient {
        EhClient(
            transport: transport, cookies: cookies, host: { [selectedHost] in selectedHost.value },
            onFailure: failures.append
        )
    }

    var cookies: CookieStore { CookieStore(storage: storage) }

    var host: GalleryHost {
        get { selectedHost.value }
        nonmutating set { selectedHost.value = newValue }
    }

    var builder: EhRequestBuilder { EhRequestBuilder(host: host) }

    var requests: [URLRequest] { transport.requests }

    /// The one request the operation sent.
    func onlyRequest(sourceLocation: SourceLocation = #_sourceLocation) throws -> URLRequest {
        let requests = transport.requests
        #expect(requests.count == 1, sourceLocation: sourceLocation)
        return try #require(requests.last, sourceLocation: sourceLocation)
    }

    /// Stores a login (member id and pass hash) for `host`.
    func logIn(memberID: String = "12345", host: GalleryHost = .ehentai) {
        cookies.setOrEditCookie(for: host.url, name: "ipb_member_id", value: memberID)
        cookies.setOrEditCookie(for: host.url, name: "ipb_pass_hash", value: "hash")
    }
}

final class FailureLog: Sendable {
    private let entries = Mutex<[EhClientFailure]>([])

    var all: [EhClientFailure] { entries.withLock { $0 } }

    @Sendable func append(_ failure: EhClientFailure) {
        entries.withLock { $0.append(failure) }
    }
}

private final class HostBox: Sendable {
    private let host: Mutex<GalleryHost>

    init(_ host: GalleryHost) {
        self.host = Mutex(host)
    }

    var value: GalleryHost {
        get { host.withLock { $0 } }
        set { host.withLock { $0 = newValue } }
    }
}

/// Fixture paths, relative to `Fixtures/`.
enum ClientFixture {
    static let detail = "Parser/Gallery/GalleryDetail.html"
    static let detailWithGreeting = "Parser/Other/GalleryDetailWithGreeting.html"
    static let imagePage = "Parser/Gallery/GalleryNormalImageURL.html"
    static let mpvKeys = "Parser/Gallery/GalleryMPVKeys.html"
    static let ehSetting = "Parser/Other/EhSetting.html"
    static let ipBanned = "Parser/Other/IPBanned.html"
    /// What e-hentai.org's `bounce_login.php` sends after redirecting a page that needs a login.
    static let loginRequired = "Parser/Other/LoginRequired.html"

    static func list(_ name: String) -> String { "Parser/List/\(name).html" }
}

func clientURL(_ string: String) -> URL {
    guard let url = URL(string: string) else {
        Issue.record("Invalid test URL \(string)")
        return URL(fileURLWithPath: "/")
    }
    return url
}

/// The request's method and absolute URL, e.g. `"GET https://e-hentai.org/"`.
func line(_ request: URLRequest) -> String {
    "\(request.httpMethod ?? "GET") \(request.url?.absoluteString ?? "nil")"
}

func jsonBody(_ request: URLRequest) throws -> [String: Any] {
    let data = try #require(request.httpBody)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

extension StubTransport.Reply {
    /// An answer that ends on another address than the one asked for, as after a redirect.
    static func redirected(to url: String, status: Int, headers: [String: String], body: Data) -> Self {
        .handler { _ in
            let response = try #require(HTTPURLResponse(
                url: clientURL(url), statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
            ))
            return HTTPResponse(data: body, response: response)
        }
    }

    /// The forum's challenge, met on the way to ExHentai.
    static let forumChallenge = redirected(
        to: "https://forums.e-hentai.org/remoteapi.php?ex=abc", status: 403,
        headers: SitePages.challengeHeaders, body: Data(SitePages.challenge.utf8)
    )
}
