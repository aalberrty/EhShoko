#if DEBUG || HARNESS
import Dependencies
import EhCore
import EhDatabase
import EhFeatures
import EhModels
import EhNetworking
import Foundation
import Synchronization
import UIKit

/// Isolated account, cookie jar, and recording transport for `-Harness part`.
nonisolated struct PartHarnessAccount: Sendable {
    enum SignInAnswer: String { case challenge, rejected }

    var isSignedIn = false
    var loadsLists = false
    var showsGalleryNotice = false
    var hasProfile = false
    var signInAfter: Double?
    var latency = 0.3
    var signInAnswer: SignInAnswer?

    static let atLaunch: PartHarnessAccount = {
        let defaults = UserDefaults.standard
        let after = defaults.double(forKey: "HarnessSignInAfter")
        return PartHarnessAccount(
            isSignedIn: defaults.bool(forKey: "HarnessSignedIn"),
            loadsLists: defaults.bool(forKey: "HarnessNetwork") || defaults.bool(forKey: "HarnessLibraryNetwork"),
            showsGalleryNotice: defaults.bool(forKey: "HarnessGalleryNotice"),
            hasProfile: defaults.bool(forKey: "HarnessProfile"),
            signInAfter: after > 0 ? after : nil,
            latency: defaults.object(forKey: "HarnessLatency") != nil
                ? max(defaults.double(forKey: "HarnessLatency"), 0) : 0.3,
            signInAnswer: defaults.string(forKey: "HarnessSignInAnswer").flatMap(SignInAnswer.init)
        )
    }()

    var startsSignedIn: Bool { (isSignedIn || loadsLists) && signInAfter == nil }
    static let cookies = CookieStore(storage: PartHarnessCookieJar())

    /// Named folders for `-HarnessSignedIn YES`; `"To Read"` (index 0) is opened by `UITests/Walks/Screens.swift`.
    static let folders: [FavoriteFolder] = [
        ("To Read", 42), ("Top Shelf", 118), ("Artists I Follow", 203), ("Full Colour", 76),
        ("Long Series", 31), ("Translated · 中文", 655), ("Art & CG Sets", 97), ("Favorites 7", 22),
        ("Favorites 8", 40), ("Favorites 9", 0)
    ].enumerated().map { FavoriteFolder(index: $0.offset, name: $0.element.0, count: $0.element.1) }

    private static let userSuite = "app.ehshoko.part-harness.user"

    func install(in values: inout DependencyValues) {
        if startsSignedIn { Self.signIn() }
        values.cookieStore = Self.cookies
        let defaults = UserDefaults(suiteName: Self.userSuite) ?? .standard
        defaults.removePersistentDomain(forName: Self.userSuite)
        values.userStore = UserStore(defaults: defaults)
        values.accountPictures = AccountPictureStore(
            directory: URL.temporaryDirectory.appending(path: "PartHarnessAccount", directoryHint: .isDirectory)
        )
        PartHarnessRequestLog.reset()
        values.ehClient = EhClient(
            transport: PartHarnessTransport(account: self, cookies: Self.cookies, database: values.database),
            cookies: Self.cookies, host: { .ehentai }
        )
    }

    @MainActor
    func prepare() {
        @Dependency(\.userStore) var userStore
        @Dependency(\.accountSession) var session
        if isSignedIn { userStore.updateFavoriteFolders(Self.folders) }
        if isSignedIn, hasProfile { Task { await Self.saveProfile() } }
        session.cookiesDidChange()
    }

    @MainActor
    private static func saveProfile() async {
        @Dependency(\.userStore) var userStore
        @Dependency(\.accountPictures) var pictures
        let size = CGSize(width: 160, height: 160)
        let png = UIGraphicsImageRenderer(size: size).pngData { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let file = try? await pictures.save(png, contentType: "image/png")
        userStore.updateForumProfile(ForumProfile(displayName: "Sample Reader"), pictureFile: file)
    }

    @MainActor
    func signInLater() async {
        guard let signInAfter else { return }
        do { try await Task.sleep(for: .seconds(signInAfter)) } catch { return }
        Self.signIn()
        @Dependency(\.accountSession) var session
        session.cookiesDidChange()
    }

    private static func signIn() {
        let url = GalleryHost.ehentai.url
        cookies.setOrEditCookie(for: url, name: CookieName.ipbMemberId, value: "1234567")
        cookies.setOrEditCookie(for: url, name: CookieName.ipbPassHash, value: "0123456789abcdef0123456789abcdef")
    }
}

nonisolated final class PartHarnessCookieJar: HTTPCookieStorage, @unchecked Sendable {
    private let storage = Mutex<[HTTPCookie]>([])
    override init() { super.init() }
    override var cookies: [HTTPCookie]? { storage.withLock { $0 } }

    override func setCookie(_ cookie: HTTPCookie) {
        storage.withLock { list in
            list.removeAll { Self.isSame($0, cookie) }
            list.append(cookie)
        }
    }

    override func deleteCookie(_ cookie: HTTPCookie) { storage.withLock { $0.removeAll { Self.isSame($0, cookie) } } }
    override func removeCookies(since date: Date) { storage.withLock { $0.removeAll() } }
    override func setCookies(_ cookies: [HTTPCookie], for url: URL?, mainDocumentURL: URL?) {
        cookies.forEach(setCookie)
    }

    override func cookies(for url: URL) -> [HTTPCookie]? {
        guard let host = url.host?.lowercased() else { return nil }
        let path = url.path.isEmpty ? "/" : url.path
        return storage.withLock { list in
            list.filter { cookie in
                let domain = cookie.domain.lowercased()
                let bare = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
                return (host == bare || (domain.hasPrefix(".") && host.hasSuffix(domain)))
                    && path.hasPrefix(cookie.path)
            }
        }
    }

    private static func isSame(_ lhs: HTTPCookie, _ rhs: HTTPCookie) -> Bool {
        lhs.name == rhs.name && lhs.domain.lowercased() == rhs.domain.lowercased() && lhs.path == rhs.path
    }
}

/// On-device HTTP transport recording every request to `Documents/harness-requests.txt`.
nonisolated struct PartHarnessTransport: HTTPTransport {
    let account: PartHarnessAccount
    let cookies: CookieStore
    let database: AppDatabase
    private static let site = PartHarnessSite()

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let url = request.url ?? GalleryHost.ehentai.url
        let method = request.httpMethod ?? "GET"
        if cookies.didLogin, let change = Self.favoriteChange(in: request, url: url) {
            await Self.site.setFavorite(gid: change.gid, folder: change.folder)
        }
        let answer = await answer(to: url, method: method)
        PartHarnessRequestLog.append(method: method, url: url, outcome: answer.outcome)
        if account.latency > 0 { try await Task.sleep(for: .seconds(account.latency)) }
        guard let body = answer.body else { throw URLError(.notConnectedToInternet) }
        let headers = ["Content-Type": "text/html; charset=UTF-8"].merging(answer.headers) { $1 }
        let response = HTTPURLResponse(
            url: answer.respondingURL ?? url, statusCode: answer.status, httpVersion: "HTTP/1.1", headerFields: headers
        ) ?? HTTPURLResponse()
        return HTTPResponse(data: Data(body.utf8), response: response)
    }

    private struct Answer {
        let body: String?
        let outcome: String
        var status = 200
        var headers: [String: String] = [:]
        var respondingURL: URL?
    }

    private func answer(to url: URL, method: String) async -> Answer {
        if method == "POST", url.host == PartHarnessSiteNotices.forumHost, let sample = account.signInAnswer {
            return sample == .challenge
                ? Answer(
                    body: PartHarnessSiteNotices.challenge, outcome: "challenge", status: 403,
                    headers: ["cf-mitigated": "challenge"]
                )
                : Answer(body: "<html><body></body></html>", outcome: "rejected")
        }
        if url.path == "/gallerypopups.php", cookies.didLogin {
            return Answer(body: "<html></html>", outcome: "accepted")
        }
        if url.path == "/uconfig.php", cookies.didLogin,
           let file = UserDefaults.standard.string(forKey: "HarnessSettingsPage"),
           let body = try? String(contentsOfFile: file, encoding: .utf8) {
            return Answer(body: body, outcome: "served settings")
        }
        guard let page = PartHarnessSite.Page(url: url) else { return Answer(body: nil, outcome: "offline") }
        return await answer(page: page, url: url, isSignedIn: cookies.didLogin)
    }

    private func answer(page: PartHarnessSite.Page, url: URL, isSignedIn: Bool) async -> Answer {
        switch page {
        case .favorites:
            guard account.loadsLists || isSignedIn else { return Answer(body: nil, outcome: "offline") }
            guard isSignedIn else { return Answer(body: PartHarnessSite.loginPrompt, outcome: "login") }
            if let file = Self.fixtureFile(for: url), let body = try? String(contentsOfFile: file, encoding: .utf8) {
                return Answer(body: body, outcome: "served \((file as NSString).lastPathComponent)")
            }
        case .watched:
            guard account.loadsLists else { return Answer(body: nil, outcome: "offline") }
            guard isSignedIn else { return Answer(body: PartHarnessSite.loginPrompt, outcome: "login") }
        case .list:
            guard account.loadsLists else { return Answer(body: nil, outcome: "offline") }
        case .gallery(let gid):
            return await galleryAnswer(gid: gid, url: url, isSignedIn: isSignedIn)
        }
        return Answer(body: await Self.site.body(of: page, url: url), outcome: "served")
    }

    private func galleryAnswer(gid: String, url: URL, isSignedIn: Bool) async -> Answer {
        if account.showsGalleryNotice {
            var ehentai = URLComponents(url: url, resolvingAgainstBaseURL: false)
            ehentai?.host = GalleryHost.ehentai.url.host()
            return Answer(
                body: PartHarnessSiteNotices.removal, outcome: "notice", status: 404, respondingURL: ehentai?.url
            )
        }
        guard isSignedIn, let folder = await Self.site.favoriteChange(gid: gid),
              let stored = await storedPage(gid: gid, folder: folder)
        else { return Answer(body: nil, outcome: "offline") }
        return Answer(body: PartHarnessGalleryPage.html(stored), outcome: "served gallery")
    }

    private func storedPage(gid: String, folder: Int?) async -> PartHarnessGalleryPage.Stored? {
        guard let detail = try? await database.detail(gid: gid) else { return nil }
        let state = try? await database.state(gid: gid)
        var previews: [Int: URL] = [:]
        for page in (try? await database.pages(gid: gid)) ?? [] { previews[page.index] = page.previewURL }
        let folderName = folder.map { idx in
            PartHarnessAccount.folders.first { $0.index == idx }?.name ?? "Favorites \(idx)"
        }
        return PartHarnessGalleryPage.Stored(
            detail: detail, tags: state?.tags ?? [], comments: state?.comments ?? [],
            previewURLs: previews, favoriteFolder: folderName
        )
    }

    private static func favoriteChange(in request: URLRequest, url: URL) -> (gid: String, folder: Int?)? {
        guard request.httpMethod == "POST", let body = request.httpBody.flatMap({ String(data: $0, encoding: .utf8) })
        else { return nil }
        var form = URLComponents()
        form.percentEncodedQuery = body.replacingOccurrences(of: "+", with: "%20")
        let fields = form.queryItems ?? []
        func field(_ name: String) -> String? { fields.first { $0.name == name }?.value }
        switch url.path {
        case "/gallerypopups.php":
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard let gid = query.first(where: { $0.name == "gid" })?.value,
                  let folder = field("favcat").flatMap(Int.init) else { return nil }
            return (gid, folder)
        case "/favorites.php":
            guard field("ddact") == "delete", let gid = field("modifygids[]") else { return nil }
            return (gid, nil)
        default: return nil
        }
    }

    private static func fixtureFile(for url: URL) -> String? {
        let folder = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "favcat" }?.value ?? ""
        let defaults = UserDefaults.standard
        return defaults.string(forKey: "HarnessFixturePath\(folder)") ?? defaults.string(forKey: "HarnessFixturePath")
    }
}

nonisolated enum PartHarnessSiteNotices {
    static let forumHost = "forums.e-hentai.org"
    static let challenge = "<!DOCTYPE html><html lang=\"en-US\"><head><title>Just a moment...</title></head><body>"
        + "<noscript><span id=\"challenge-error-text\">Enable JavaScript and cookies to continue</span></noscript>"
        + "<script>window._cf_chl_opt = {};</script></body></html>"
    static let removal = "<html><head><title>Gallery Not Available</title></head><body>"
        + "<div class=\"d\"><p>This gallery has been removed or is unavailable.</p></div></body></html>"
}

nonisolated enum PartHarnessRequestLog {
    private static let lock = Mutex(())
    static var fileURL: URL { URL.documentsDirectory.appending(path: "harness-requests.txt") }
    static func reset() { lock.withLock { _ in HarnessFile.write(Data(), to: fileURL) } }

    static func append(method: String, url: URL, outcome: String) {
        let stamp = String(format: "%.3f", Date().timeIntervalSince1970)
        let line = "\(stamp) \(method) \(url.absoluteString) \(outcome)\n"
        lock.withLock { _ in HarnessFile.append(Data(line.utf8), to: fileURL) }
    }
}
#endif
