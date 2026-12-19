import Dependencies
import EhModels
import EhNetworking
import Foundation
import Synchronization

/// Shared live network stack on the system cookie jar.
enum LiveNetwork {
    static let transport = URLSessionTransport(cookieStorage: .shared)
    static let hostProvider = GalleryHostProvider(defaults: .standard)
    static let exhentaiRefusals = ExhentaiRefusals()
}

extension CookieStore: DependencyKey {
    public static let liveValue = CookieStore(storage: .shared)
    public static var testValue: CookieStore { CookieStore(storage: HTTPCookieStorage()) }
}

extension EhClient: DependencyKey {
    public static let liveValue = EhClient(
        transport: HeadStartTransport(RetryingTransport(LiveNetwork.transport)),
        cookies: .liveValue,
        host: LiveNetwork.hostProvider.currentHost,
        onFailure: { failure in
            AppLogger.liveValue.warning(failure.description, category: "Network")
            LiveNetwork.exhentaiRefusals.report(failure)
        }
    )
    public static var testValue: EhClient {
        EhClient(transport: UnimplementedTransport(), cookies: .testValue, host: { .ehentai })
    }
}

struct UnimplementedTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> HTTPResponse {
        reportIssue(
            "Unimplemented: \\.ehClient sent \(request.httpMethod ?? "GET") \(request.url?.absoluteString ?? "nil"). "
                + "Install an EhClient with a StubTransport."
        )
        throw URLError(.unsupportedURL)
    }
}

public struct DomainFrontingClient: Sendable {
    public var isEnabled: @Sendable () -> Bool
    public var setEnabled: @Sendable (Bool) -> Void

    public init(isEnabled: @escaping @Sendable () -> Bool, setEnabled: @escaping @Sendable (Bool) -> Void) {
        self.isEnabled = isEnabled
        self.setEnabled = setEnabled
    }

    public static func transport(_ transport: URLSessionTransport) -> DomainFrontingClient {
        DomainFrontingClient(
            isEnabled: { transport.isDomainFrontingEnabled },
            setEnabled: { transport.isDomainFrontingEnabled = $0 }
        )
    }
}

extension DomainFrontingClient: DependencyKey {
    public static let liveValue = DomainFrontingClient.transport(LiveNetwork.transport)
    public static let testValue = DomainFrontingClient(
        isEnabled: unimplemented("DomainFrontingClient.isEnabled", placeholder: false),
        setEnabled: unimplemented("DomainFrontingClient.setEnabled")
    )
}

/// Relays ExHentai access refusals from any request to the account session listener.
public final class ExhentaiRefusals: Sendable {
    private let listener = Mutex<(@Sendable () -> Void)?>(nil)
    public init() {}
    public func listen(_ body: @escaping @Sendable () -> Void) { listener.withLock { $0 = body } }
    public func report(_ failure: EhClientFailure) {
        guard failure.isExhentaiRefusal else { return }
        listener.withLock { $0 }?()
    }
}

extension ExhentaiRefusals: DependencyKey {
    public static let liveValue = LiveNetwork.exhentaiRefusals
    public static var testValue: ExhentaiRefusals { ExhentaiRefusals() }
}

extension DependencyValues {
    public var cookieStore: CookieStore {
        get { self[CookieStore.self] }
        set { self[CookieStore.self] = newValue }
    }
    public var ehClient: EhClient {
        get { self[EhClient.self] }
        set { self[EhClient.self] = newValue }
    }
    public var domainFronting: DomainFrontingClient {
        get { self[DomainFrontingClient.self] }
        set { self[DomainFrontingClient.self] = newValue }
    }
    public var exhentaiRefusals: ExhentaiRefusals {
        get { self[ExhentaiRefusals.self] }
        set { self[ExhentaiRefusals.self] = newValue }
    }
}
