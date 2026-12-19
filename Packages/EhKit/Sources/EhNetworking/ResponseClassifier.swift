import EhModels
import EhParser
import Foundation
import Synchronization

public enum ResponseArrival {
    @TaskLocal public static var observer: (@Sendable () -> Void)?
}

final class OperationTrace: Sendable {
    @TaskLocal static var current: OperationTrace?
    private struct State { var request: URLRequest?; var response: (request: URLRequest, response: HTTPResponse)? }
    private let state = Mutex(State())

    func willSend(_ request: URLRequest) { state.withLock { $0.request = request } }

    func didReceive(_ response: HTTPResponse, for request: URLRequest) {
        state.withLock { $0.response = (request, response) }
    }

    var lastRequest: RequestSummary? { state.withLock { $0.request }.map(RequestSummary.init) }

    var lastResponse: ResponseSnapshot? {
        state.withLock { $0.response }.map { ResponseSnapshot(request: $0.request, response: $0.response) }
    }
}

public struct EhClientFailure: Sendable, CustomStringConvertible {
    public let operation: String
    public let error: AppError
    let reason: String
    let request: RequestSummary?
    let response: ResponseSnapshot?

    public var isExhentaiRefusal: Bool {
        switch error {
        case .exhentaiAccessDenied: true
        case .challenged: request?.host == ResponseClassifier.exhentaiHost
        default: false
        }
    }

    public var description: String {
        var text = "\(operation) failed: \(error) (\(reason))"
        if let response {
            text += "; " + response.logDescription
        } else if let request {
            text += "; " + request.logDescription
        }
        return text
    }
}

struct RequestSummary: Sendable, Equatable {
    var method: String
    var host: String
    var path: String
    var queryNames: [String]

    init(_ request: URLRequest) {
        method = request.httpMethod ?? "GET"
        host = request.url?.host() ?? ""
        path = request.url?.path(percentEncoded: true) ?? ""
        queryNames = request.url
            .flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems }?.map(\.name) ?? []
    }

    var logDescription: String {
        let query = queryNames.isEmpty ? "" : "?" + queryNames.joined(separator: "&")
        return "\(method) \(host)\(path)\(query)"
    }
}

struct ResponseSnapshot: Sendable, Equatable {
    var request: RequestSummary
    var host: String
    var path: String
    var queryNames: [String]
    var status: Int
    var contentType: String?
    var cloudflareMitigation: String?
    var byteCount: Int
    var prefix: String

    init(request: URLRequest, response: HTTPResponse) {
        self.request = RequestSummary(request)
        let url = response.response.url ?? request.url
        host = url?.host() ?? ""
        path = url?.path(percentEncoded: true) ?? ""
        queryNames = url
            .flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems }?.map(\.name) ?? []
        status = response.statusCode
        contentType = response.response.mimeType?.lowercased()
        cloudflareMitigation = response.response.value(forHTTPHeaderField: "cf-mitigated")?.lowercased()
        byteCount = response.data.count
        prefix = String(decoding: response.data.prefix(ResponseClassifier.prefixLength), as: UTF8.self)
    }

    var logDescription: String {
        var text = request.logDescription
        if host != request.host || path != request.path { text += " → \(host)\(path)" }
        return text + ", status \(status), \(contentType ?? "no content type"), \(byteCount) bytes"
    }
}

/// Classifies non-content server responses. Happy-path checks inspect `HTTPResponse` directly
/// with zero `ResponseSnapshot`, `URLComponents`, or UTF-8 allocations.
enum ResponseClassifier {
    static let prefixLength = 4096
    static let exhentaiHost = "exhentai.org"
    static let ehentaiHost = "e-hentai.org"
    static let forumHost = "forums.e-hentai.org"
    static let challengeTitle = "<title>Just a moment...</title>"
    static let challengeMarkers = ["challenge-error-text", "_cf_chl_opt"]
    static let loginBouncePath = "/bounce_login.php"
    static let remoteAPIPath = "/remoteapi.php"
    static let poniQueryName = "poni"
    static let loginPromptText = "This page requires you to log on."
    static let loginPromptMaxSize = 8 * 1024

    static func classifyBeforeParsing(request: URLRequest, response: HTTPResponse) -> AppError? {
        var cachedPrefix: String?
        func prefix() -> String {
            if let cachedPrefix { return cachedPrefix }
            let decoded = String(decoding: response.data.prefix(prefixLength), as: UTF8.self)
            cachedPrefix = decoded
            return decoded
        }

        if isChallenge(response, prefix: prefix) { return .challenged }
        let url = response.response.url ?? request.url
        let host = url?.host() ?? ""
        if isExhentaiRefusal(request: request, response: response, url: url, host: host) {
            return .exhentaiAccessDenied
        }
        if host.hasSuffix("e-hentai.org"), url?.path(percentEncoded: true) == loginBouncePath {
            return .loginRequired
        }
        if response.data.count <= loginPromptMaxSize, prefix().contains(loginPromptText) {
            return .loginRequired
        }
        return nil
    }

    static func classifyBeforeParsing(_ response: ResponseSnapshot) -> AppError? {
        if isChallenge(response) { return .challenged }
        if isExhentaiRefusal(response) { return .exhentaiAccessDenied }
        if isLoginPrompt(response) { return .loginRequired }
        return nil
    }

    static func classifyParseFailure(_ response: ResponseSnapshot) -> AppError? {
        if let error = classifyBeforeParsing(response) { return error }
        if let interval = banInterval(response) { return .ipBanned(interval) }
        return (400..<600).contains(response.status) ? .serverError(response.status) : nil
    }

    static func isChallenge(_ response: HTTPResponse) -> Bool {
        isChallenge(response) { String(decoding: response.data.prefix(prefixLength), as: UTF8.self) }
    }

    static func isChallenge(_ response: ResponseSnapshot) -> Bool {
        isChallenge(
            status: response.status,
            isMitigated: response.cloudflareMitigation == "challenge",
            prefix: { response.prefix }
        )
    }

    private static func isChallenge(_ response: HTTPResponse, prefix: () -> String) -> Bool {
        let mitigated = response.response.value(forHTTPHeaderField: "cf-mitigated")
            .map { $0.caseInsensitiveCompare("challenge") == .orderedSame } ?? false
        return isChallenge(status: response.statusCode, isMitigated: mitigated, prefix: prefix)
    }

    private static func isChallenge(status: Int, isMitigated: Bool, prefix: () -> String) -> Bool {
        if isMitigated { return true }
        guard status == 403 || status == 503 else { return false }
        let text = prefix()
        return text.contains(challengeTitle) && challengeMarkers.contains { text.contains($0) }
    }

    private static func isExhentaiRefusal(
        request: URLRequest, response: HTTPResponse, url: URL?, host: String
    ) -> Bool {
        if host == forumHost
            && (request.url?.host() == exhentaiHost || url?.path(percentEncoded: true) == remoteAPIPath) {
            return true
        }
        guard host == exhentaiHost, (200..<300).contains(response.statusCode) else { return false }
        if response.data.isEmpty { return true }
        if let mime = response.response.mimeType,
           mime.range(of: "image/", options: [.anchored, .caseInsensitive]) != nil {
            return true
        }
        guard let url, url.query?.contains(poniQueryName) == true else { return false }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.contains { $0.name == poniQueryName } ?? false
    }

    private static func isExhentaiRefusal(_ response: ResponseSnapshot) -> Bool {
        if response.host == forumHost
            && (response.request.host == exhentaiHost || response.path == remoteAPIPath) {
            return true
        }
        guard response.host == exhentaiHost, (200..<300).contains(response.status) else { return false }
        return response.byteCount == 0
            || response.contentType?.hasPrefix("image/") == true
            || response.queryNames.contains(poniQueryName)
    }

    private static func isLoginPrompt(_ response: ResponseSnapshot) -> Bool {
        if response.path == loginBouncePath, response.host.hasSuffix("e-hentai.org") { return true }
        return response.byteCount <= loginPromptMaxSize && response.prefix.contains(loginPromptText)
    }

    private static func banInterval(_ response: ResponseSnapshot) -> BanInterval? {
        guard let start = response.prefix.range(of: "The ban expires in ")?.lowerBound else { return nil }
        let sentence = response.prefix[start...].prefix { $0 != "<" }
        return Parser.parseBanInterval(text: sentence.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
