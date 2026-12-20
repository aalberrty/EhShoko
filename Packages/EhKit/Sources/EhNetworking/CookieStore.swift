import EhModels
import Foundation

public enum CookieName {
    public static let yay = "yay"
    public static let ignoreOffensive = "nw"
    public static let selectedProfile = "sp"
    public static let skipServer = "skipserver"
    public static let igneous = "igneous"
    public static let ipbMemberId = "ipb_member_id"
    public static let ipbPassHash = "ipb_pass_hash"
    static let credentials = [igneous, ipbMemberId, ipbPassHash]
}

public enum CookieValueConstant {
    public static let mystery = "mystery"
}

public struct CookieValue: Equatable, Sendable {
    public enum Status: Equatable, Sendable { case valid, notFound, expired, mystery }
    public static let empty = CookieValue(rawValue: "", status: .notFound)
    public let rawValue: String
    public let status: Status
}

public struct CookieState: Equatable, Sendable {
    public static let empty = CookieState(key: "", value: .empty)
    public let key: String
    public var value: CookieValue
    public var editingText: String = ""
}

public struct CookiesState: Equatable, Sendable {
    public static func empty(_ host: GalleryHost) -> Self {
        .init(host: host, igneous: .empty, memberID: .empty, passHash: .empty)
    }

    public let host: GalleryHost
    public var igneous: CookieState
    public var memberID: CookieState
    public var passHash: CookieState
}

/// Reads and writes site cookies with single-pass `HTTPCookieStorage` lookups.
public struct CookieStore: Sendable {
    private let storage: HTTPCookieStorage
    public init(storage: HTTPCookieStorage = .shared) { self.storage = storage }

    static let ehentaiURL = GalleryHost.ehentai.url
    static let exhentaiURL = GalleryHost.exhentai.url
    static let sexhentaiURL = URL(string: "https://s.exhentai.org/")!
    static let forumURL = URL(string: "https://forums.e-hentai.org/")!
    public static let ehentaiDomain = ".e-hentai.org"
    public static let exhentaiDomain = ".exhentai.org"
    static let oneYear: TimeInterval = 60 * 60 * 24 * 365

    // MARK: Primitives

    public func cookie(named name: String, for url: URL) -> CookieValue {
        cookieValue(named: name, in: storage.cookies(for: url) ?? [])
    }

    public func setOrEditCookie(for url: URL, name: String, value: String) {
        setOrEditCookie(for: url, name: name, value: value, existing: storage.cookies(for: url) ?? [])
    }

    public func clearAll() {
        storage.cookies?.forEach(storage.deleteCookie)
    }

    func setCookie(
        for url: URL, name: String, value: String, path: String = "/", expiresIn: TimeInterval = oneYear
    ) {
        let properties: [HTTPCookiePropertyKey: Any] = [
            .path: path, .name: name, .value: value,
            .originURL: url, .expires: Date(timeIntervalSinceNow: expiresIn)
        ]
        if let cookie = HTTPCookie(properties: properties) { storage.setCookie(cookie) }
    }

    func removeCookie(named name: String, for url: URL) {
        storage.cookies(for: url)?.filter { $0.name == name }.forEach(storage.deleteCookie)
    }

    private func cookieValue(named name: String, in cookies: [HTTPCookie], now: Date = .now) -> CookieValue {
        // Prioritize `.valid` over `.mystery` over `.expired` so duplicate cookies never shadow
        // a usable credential or disagree with `hasLogin`.
        var value = CookieValue.empty
        for cookie in cookies {
            guard let expiresDate = cookie.expiresDate, cookie.name == name, !cookie.value.isEmpty else { continue }
            if expiresDate <= now {
                if value.status == .notFound { value = CookieValue(rawValue: "", status: .expired) }
            } else if cookie.value == CookieValueConstant.mystery {
                if value.status != .valid { value = CookieValue(rawValue: cookie.value, status: .mystery) }
            } else {
                value = CookieValue(rawValue: cookie.value, status: .valid)
            }
        }
        return value
    }

    private func setOrEditCookie(for url: URL, name: String, value: String, existing cookies: [HTTPCookie]) {
        let now = Date.now
        var replacement: HTTPCookie?
        var found = false
        for cookie in cookies where cookie.name == name {
            found = true
            var properties = cookie.properties ?? [:]
            properties[.value] = value
            // Refresh expired or session-only cookies so edits become persisted and readable.
            if cookie.expiresDate.map({ $0 <= now }) ?? true {
                properties[.expires] = Date(timeIntervalSinceNow: Self.oneYear)
                properties.removeValue(forKey: .discard)
                properties.removeValue(forKey: .maximumAge)
            }
            replacement = HTTPCookie(properties: properties)
            storage.deleteCookie(cookie)
        }
        if !found {
            setCookie(for: url, name: name, value: value)
        } else if let replacement {
            storage.setCookie(replacement)
        }
    }
}

// MARK: Accessors & maintenance

extension CookieStore {
    public var didLogin: Bool {
        hasLogin(for: Self.ehentaiURL, requiresIgneous: false)
            || hasLogin(for: Self.exhentaiURL, requiresIgneous: true)
    }

    public var hasExhentaiLogin: Bool { hasLogin(for: Self.exhentaiURL, requiresIgneous: true) }
    public func memberID(for host: GalleryHost) -> String {
        cookie(named: CookieName.ipbMemberId, for: host.url).rawValue
    }

    public func passHash(for host: GalleryHost) -> String {
        cookie(named: CookieName.ipbPassHash, for: host.url).rawValue
    }

    public func igneous(for host: GalleryHost) -> String {
        cookie(named: CookieName.igneous, for: host.url).rawValue
    }

    public var isSameAccount: Bool {
        let ehUID = memberID(for: .ehentai)
        let exUID = memberID(for: .exhentai)
        return !ehUID.isEmpty && !exUID.isEmpty && ehUID == exUID
    }

    public var shouldFetchIgneous: Bool {
        let cookies = storage.cookies(for: Self.exhentaiURL) ?? []
        let now = Date.now
        return !cookieValue(named: CookieName.ipbMemberId, in: cookies, now: now).rawValue.isEmpty
            && !cookieValue(named: CookieName.ipbPassHash, in: cookies, now: now).rawValue.isEmpty
            && cookieValue(named: CookieName.igneous, in: cookies, now: now).rawValue.isEmpty
    }

    public func loadCookiesState(host: GalleryHost) -> CookiesState {
        let cookies = storage.cookies(for: host.url) ?? []
        let now = Date.now
        func state(_ name: String) -> CookieState {
            let value = cookieValue(named: name, in: cookies, now: now)
            return CookieState(key: name, value: value, editingText: value.rawValue)
        }
        return CookiesState(
            host: host, igneous: state(CookieName.igneous),
            memberID: state(CookieName.ipbMemberId), passHash: state(CookieName.ipbPassHash)
        )
    }

    public func cookiesDescription(host: GalleryHost) -> String {
        let cookies = storage.cookies(for: host.url) ?? []
        let now = Date.now
        let pairs = CookieName.credentials.sorted().compactMap { name -> String? in
            let value = cookieValue(named: name, in: cookies, now: now).rawValue
            return value.isEmpty ? nil : "\"\(name)\": \"\(value)\""
        }
        return pairs.isEmpty ? "[:]" : "[" + pairs.joined(separator: ", ") + "]"
    }

    public func removeYay() {
        removeCookie(named: CookieName.yay, for: Self.exhentaiURL)
        removeCookie(named: CookieName.yay, for: Self.sexhentaiURL)
    }

    public func syncExCookies() {
        let exCookies = storage.cookies(for: Self.exhentaiURL) ?? []
        let sexCookies = storage.cookies(for: Self.sexhentaiURL) ?? []
        let now = Date.now
        for name in CookieName.credentials {
            let value = cookieValue(named: name, in: exCookies, now: now).rawValue
            setOrEditCookie(for: Self.sexhentaiURL, name: name, value: value, existing: sexCookies)
        }
    }

    public func ignoreOffensive() {
        setOrEditCookie(for: Self.ehentaiURL, name: CookieName.ignoreOffensive, value: "1")
        setOrEditCookie(for: Self.exhentaiURL, name: CookieName.ignoreOffensive, value: "1")
    }

    public func shareForumCookies() {
        let ehCookies = storage.cookies(for: Self.ehentaiURL) ?? []
        let forumCookies = storage.cookies(for: Self.forumURL) ?? []
        let now = Date.now
        for name in [CookieName.ipbMemberId, CookieName.ipbPassHash] {
            let value = cookieValue(named: name, in: ehCookies, now: now)
            guard value.status == .valid,
                  cookieValue(named: name, in: forumCookies, now: now).rawValue != value.rawValue
            else { continue }
            adoptCookie(name: name, value: value.rawValue, domain: Self.ehentaiDomain)
        }
    }

    public func fulfillAnotherHostField() {
        let ehCookies = storage.cookies(for: Self.ehentaiURL) ?? []
        let exCookies = storage.cookies(for: Self.exhentaiURL) ?? []
        let now = Date.now
        let ehMemberID = cookieValue(named: CookieName.ipbMemberId, in: ehCookies, now: now).rawValue
        let ehPassHash = cookieValue(named: CookieName.ipbPassHash, in: ehCookies, now: now).rawValue
        let exMemberID = cookieValue(named: CookieName.ipbMemberId, in: exCookies, now: now).rawValue
        let exPassHash = cookieValue(named: CookieName.ipbPassHash, in: exCookies, now: now).rawValue

        if !ehMemberID.isEmpty, !ehPassHash.isEmpty, exMemberID.isEmpty || exPassHash.isEmpty {
            setOrEditCookie(for: Self.exhentaiURL, name: CookieName.ipbMemberId, value: ehMemberID, existing: exCookies)
            setOrEditCookie(for: Self.exhentaiURL, name: CookieName.ipbPassHash, value: ehPassHash, existing: exCookies)
        } else if !exMemberID.isEmpty, !exPassHash.isEmpty, ehMemberID.isEmpty || ehPassHash.isEmpty {
            setOrEditCookie(for: Self.ehentaiURL, name: CookieName.ipbMemberId, value: exMemberID, existing: ehCookies)
            setOrEditCookie(for: Self.ehentaiURL, name: CookieName.ipbPassHash, value: exPassHash, existing: ehCookies)
        }
    }

    public func adoptCookie(name: String, value: String, domain: String) {
        let host = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        guard !host.isEmpty, let url = URL(string: "https://\(host)/") else { return }
        removeCookie(named: name, for: url)
        let properties: [HTTPCookiePropertyKey: Any] = [
            .domain: domain, .path: "/", .name: name, .value: value,
            .expires: Date(timeIntervalSinceNow: Self.oneYear)
        ]
        if let cookie = HTTPCookie(properties: properties) { storage.setCookie(cookie) }
    }

    public func setCredentials(response: HTTPURLResponse) {
        for pair in setCookieFields(of: response) {
            for name in CookieName.credentials {
                guard let value = cookiePairValue(in: pair, named: name) else { continue }
                if name != CookieName.igneous { setCookie(for: Self.ehentaiURL, name: name, value: value) }
                setCookie(for: Self.exhentaiURL, name: name, value: value)
            }
        }
    }

    public func setSkipServer(response: HTTPURLResponse, host: GalleryHost) {
        let name = CookieName.skipServer
        for pair in setCookieFields(of: response) {
            if let value = cookiePairValue(in: pair, named: name) {
                setCookie(for: host.url, name: name, value: value, path: "/s/")
            }
        }
    }

    private func cookiePairValue(in pair: String, named name: String) -> String? {
        let prefix = "\(name)="
        guard pair.hasPrefix(prefix) else { return nil }
        let value = String(pair.dropFirst(prefix.count))
        guard !value.isEmpty, value.caseInsensitiveCompare("deleted") != .orderedSame else { return nil }
        return value
    }

    private func hasLogin(for url: URL, requiresIgneous: Bool) -> Bool {
        let now = Date.now
        var igneous, memberID, passHash: String?
        for cookie in storage.cookies(for: url) ?? [] {
            guard let expiresDate = cookie.expiresDate, expiresDate > now, !cookie.value.isEmpty else { continue }
            switch cookie.name {
            case CookieName.igneous where cookie.value != CookieValueConstant.mystery: igneous = cookie.value
            case CookieName.ipbMemberId: memberID = cookie.value
            case CookieName.ipbPassHash: passHash = cookie.value
            default: break
            }
        }
        return (!requiresIgneous || igneous != nil) && memberID != nil && passHash != nil
    }

    /// Extracts live `name=value` pairs from a folded `Set-Cookie` header, ignoring `Max-Age<=0` deletions.
    private func setCookieFields(of response: HTTPURLResponse) -> [String] {
        guard let header = response.value(forHTTPHeaderField: "Set-Cookie") else { return [] }
        return splitSetCookieHeader(header).compactMap { entry -> String? in
            let parts = entry.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let first = parts.first, !first.isEmpty else { return nil }
            let isExpired = parts.dropFirst().contains { attr in
                guard attr.count >= 8, attr.prefix(8).caseInsensitiveCompare("max-age=") == .orderedSame else {
                    return false
                }
                return (Int(attr.dropFirst(8).trimmingCharacters(in: .whitespaces)) ?? 1) <= 0
            }
            return isExpired ? nil : first
        }
    }

    /// Splits a comma-joined `Set-Cookie` header without breaking on commas inside `expires=Day, ...`.
    private func splitSetCookieHeader(_ header: String) -> [String] {
        var entries = [String]()
        var start = header.startIndex
        var cursor = start
        while cursor < header.endIndex {
            if header[cursor] == "," {
                let afterComma = header.index(after: cursor)
                let nextSep = header[afterComma...].firstIndex(where: { $0 == ";" || $0 == "," }) ?? header.endIndex
                if header[afterComma..<nextSep].contains("=") {
                    entries.append(String(header[start..<cursor]))
                    start = afterComma
                }
            }
            cursor = header.index(after: cursor)
        }
        entries.append(String(header[start..<header.endIndex]))
        return entries
    }
}
