import EhModels

/// The value of one cookie as the account settings screen shows it.
public struct CookieValue: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        /// A live cookie with a usable value.
        case valid
        /// No unexpired cookie with a non-empty value exists.
        case notFound
        /// The cookie exists but has expired; `rawValue` is empty.
        case expired
        /// The cookie holds `CookieValueConstant.mystery`, which grants no access.
        case mystery
    }

    public static let empty = CookieValue(rawValue: "", status: .notFound)

    public let rawValue: String
    public let status: Status
}

/// One editable cookie row.
public struct CookieState: Equatable, Sendable {
    public static let empty = CookieState(key: "", value: .empty)

    public let key: String
    public var value: CookieValue
    public var editingText: String = ""
}

/// The login cookies of one host.
public struct CookiesState: Equatable, Sendable {
    public static func empty(_ host: GalleryHost) -> Self {
        .init(host: host, igneous: .empty, memberID: .empty, passHash: .empty)
    }

    public let host: GalleryHost
    public var igneous: CookieState
    public var memberID: CookieState
    public var passHash: CookieState
}
