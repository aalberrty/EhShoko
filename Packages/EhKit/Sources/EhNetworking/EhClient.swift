import EhModels
import Foundation

/// Typed access to every server operation. Methods throw only `AppError` or `CancellationError`.
public struct EhClient: Sendable {
    let transport: any HTTPTransport
    public let cookies: CookieStore
    let host: @Sendable () -> GalleryHost
    let onFailure: @Sendable (EhClientFailure) -> Void

    public init(
        transport: any HTTPTransport,
        cookies: CookieStore,
        host: @escaping @Sendable () -> GalleryHost,
        onFailure: @escaping @Sendable (EhClientFailure) -> Void = { _ in }
    ) {
        self.transport = transport
        self.cookies = cookies
        self.host = host
        self.onFailure = onFailure
    }

    public func sendAhead(_ requests: (EhRequestBuilder) -> [URLRequest]) {
        (transport as? HeadStartTransport)?.sendAhead(requests(EhRequestBuilder(host: host())))
    }
}

// MARK: Result types

public struct ArchiveInfo: Sendable {
    public var archive: GalleryArchive
    public var funds: GalleryFunds?
}

public struct GalleryFunds: Sendable, Hashable {
    public var galleryPoints: String
    public var credits: String
}

public struct PageImage: Sendable, Hashable {
    public var index: Int
    public var imageURL: URL
    public var originalImageURL: URL?

    public init(index: Int, imageURL: URL, originalImageURL: URL?) {
        self.index = index
        self.imageURL = imageURL
        self.originalImageURL = originalImageURL
    }
}

public struct MPVKeys: Sendable, Hashable {
    public var mpvKey: String
    public var imageKeys: [Int: String]
}

public struct MPVPageImage: Sendable, Hashable {
    public var image: PageImage
    public var skipServerIdentifier: String
}

public struct GalleryListPage: Sendable, Codable {
    public var galleries: [Gallery]
    public var pageNumber: PageNumber
    public var favoriteMarks: [String: FavoriteMark] = [:]
    public var sortOrder: FavoritesSortOrder?
    public var folders: [FavoriteFolder] = []
}

// MARK: Plumbing & error mapping

extension EhClient {
    func perform<T>(
        function: String = #function, siteOf url: URL? = nil, _ body: (EhRequestBuilder) async throws -> T
    ) async throws -> T {
        let builder = EhRequestBuilder(host: url.flatMap(EhURL.galleryHost(of:)) ?? host())
        let trace = OperationTrace()
        do {
            return try await OperationTrace.$current.withValue(trace) { try await body(builder) }
        } catch {
            let resolution = EhClientError.resolve(error, trace: trace)
            if let failure = resolution.failure(operation: function, trace: trace) { onFailure(failure) }
            throw resolution.error
        }
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let trace = OperationTrace.current
        trace?.willSend(request)
        let response = try await transport.send(request)
        ResponseArrival.observer?()
        trace?.didReceive(response, for: request)
        return response
    }

    func body(_ request: URLRequest) async throws -> Data {
        let response = try await send(request)
        if let error = ResponseClassifier.classifyBeforeParsing(request: request, response: response) { throw error }
        return response.data
    }

    func body(_ url: URL) async throws -> Data { try await body(RequestEncoding.get(url)) }
    func fire(_ request: URLRequest) async throws { _ = try await send(request) }
    func memberID(for host: GalleryHost) throws -> Int { try number(cookies.memberID(for: host)) }
}

extension AppError {
    var isAccessRefusal: Bool {
        switch self {
        case .exhentaiAccessDenied, .loginRequired, .challenged: true
        default: false
        }
    }
}

func number(_ string: String) throws -> Int {
    guard let value = Int(string) else { throw AppError.unknown }
    return value
}

enum EhClientError {
    struct Resolution {
        var error: any Error
        var reason: String?

        func failure(operation: String, trace: OperationTrace) -> EhClientFailure? {
            guard let reason, let appError = error as? AppError else { return nil }
            return EhClientFailure(
                operation: operation, error: appError, reason: reason,
                request: trace.lastRequest, response: trace.lastResponse
            )
        }
    }

    static func resolve(_ error: any Error, trace: OperationTrace?) -> Resolution {
        if error is CancellationError || Task.isCancelled { return Resolution(error: CancellationError()) }
        switch error {
        case let urlError as URLError:
            return switch urlError.code {
            case .cancelled: Resolution(error: CancellationError())
            case .httpTooManyRedirects where trace?.lastRequest?.host == ResponseClassifier.exhentaiHost:
                Resolution(error: AppError.exhentaiAccessDenied, reason: "redirect loop")
            default: Resolution(error: AppError.networkingFailed)
            }
        case AppError.parseFailed, is DecodingError:
            guard let response = trace?.lastResponse else {
                return Resolution(error: AppError.parseFailed, reason: "parse failure without a response")
            }
            if let classified = ResponseClassifier.classifyParseFailure(response) {
                return Resolution(error: classified, reason: "classified from a parse failure")
            }
            return Resolution(error: AppError.parseFailed, reason: "unrecognised response")
        case AppError.expunged where trace?.lastResponse?.host == ResponseClassifier.ehentaiHost:
            return Resolution(error: AppError.notOnEhentai, reason: "removal notice from e-hentai.org")
        case let appError as AppError:
            let reason: String? = switch appError {
            case .exhentaiAccessDenied, .loginRequired, .challenged: "recognised before parsing"
            case .ipBanned: "ban page"
            default: nil
            }
            return Resolution(error: appError, reason: reason)
        default:
            return Resolution(error: AppError.unknown)
        }
    }
}
