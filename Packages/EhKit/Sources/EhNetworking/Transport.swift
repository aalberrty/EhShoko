import Foundation
import os
import Synchronization

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

public struct HTTPResponse: Sendable {
    public let data: Data
    public let response: HTTPURLResponse
    public init(data: Data, response: HTTPURLResponse) { self.data = data; self.response = response }
    public var statusCode: Int { response.statusCode }
}

enum NetworkLog {
    static let logger = Logger(subsystem: "app.ehshoko", category: "network")
}

extension URLError {
    static func normalized(_ error: any Error) -> URLError {
        if let urlError = error as? URLError { return urlError }
        if error is CancellationError || Task.isCancelled { return URLError(.cancelled) }
        return URLError(.unknown, userInfo: [NSUnderlyingErrorKey: error])
    }
}

// MARK: Retry

public struct RetryPolicy: Sendable {
    public var maxAttempts: Int
    public var baseDelay: Duration
    public var jitterFraction: Double
    public var maxTimeoutAttempts: Int

    public init(
        maxAttempts: Int = 3, baseDelay: Duration = .milliseconds(500),
        jitterFraction: Double = 0.25, maxTimeoutAttempts: Int = 2
    ) {
        self.maxAttempts = maxAttempts
        self.baseDelay = baseDelay
        self.jitterFraction = jitterFraction
        self.maxTimeoutAttempts = maxTimeoutAttempts
    }

    public static let `default` = RetryPolicy()

    public static let undeliveredErrors: Set<URLError.Code> = [
        .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet, .secureConnectionFailed
    ]

    public static let transientErrors: Set<URLError.Code> = undeliveredErrors.union([
        .timedOut, .networkConnectionLost, .badServerResponse, .unknown
    ])

    public func shouldRetry(method: String?, error: URLError) -> Bool {
        switch (method ?? "GET").uppercased() {
        case "GET", "HEAD": Self.transientErrors.contains(error.code)
        default: Self.undeliveredErrors.contains(error.code)
        }
    }

    public func shouldRetry(method: String?, error: URLError, attempt: Int, timeouts: Int) -> Bool {
        guard attempt < maxAttempts, error.code != .cancelled else { return false }
        if error.code == .timedOut, timeouts >= maxTimeoutAttempts { return false }
        return shouldRetry(method: method, error: error)
    }

    public func delay(afterAttempt attempt: Int, random: Double) -> Duration {
        let exponential = baseDelay * (1 << max(0, attempt - 1))
        return exponential + exponential * (jitterFraction * random)
    }
}

public struct RetryingTransport: HTTPTransport {
    public typealias Sleep = @Sendable (Duration) async throws -> Void
    private let base: any HTTPTransport
    private let policy: RetryPolicy
    private let sleep: Sleep
    private let random: @Sendable () -> Double

    public init(
        _ base: any HTTPTransport,
        policy: RetryPolicy = .default,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) },
        random: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }
    ) {
        self.base = base; self.policy = policy; self.sleep = sleep; self.random = random
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        var attempt = 1
        var timeouts = 0
        while true {
            do {
                return try await base.send(request)
            } catch {
                let urlError = URLError.normalized(error)
                if urlError.code == .timedOut { timeouts += 1 }
                guard !Task.isCancelled,
                      policy.shouldRetry(
                          method: request.httpMethod, error: urlError, attempt: attempt, timeouts: timeouts
                      ) else { throw urlError }
                do {
                    try await sleep(policy.delay(afterAttempt: attempt, random: random()))
                } catch {
                    throw URLError.normalized(error)
                }
                if Task.isCancelled { throw URLError(.cancelled) }
                attempt += 1
            }
        }
    }
}

// MARK: URLSessionTransport

/// Live `HTTPTransport` with lazy domain-fronted session construction, tuned URLCache,
/// and HTTP/3 opt-in on Cloudflare-backed hosts when direct.
public final class URLSessionTransport: HTTPTransport {
    private struct FrontedConfig: @unchecked Sendable { let configuration: URLSessionConfiguration }
    private struct State { var frontingEnabled: Bool; var frontedSession: URLSession? }

    private let directSession: URLSession
    private let frontedConfig: FrontedConfig
    private let state: Mutex<State>

    public convenience init(cookieStorage: HTTPCookieStorage = .shared, isDomainFrontingEnabled: Bool = false) {
        self.init(
            configuration: Self.makeConfiguration(cookieStorage: cookieStorage),
            isDomainFrontingEnabled: isDomainFrontingEnabled
        )
    }

    init(configuration: URLSessionConfiguration, isDomainFrontingEnabled: Bool) {
        let direct = configuration.copy() as? URLSessionConfiguration ?? configuration
        let fronted = configuration.copy() as? URLSessionConfiguration ?? configuration
        fronted.setDomainFronting(true)
        directSession = URLSession(configuration: direct)
        frontedConfig = FrontedConfig(configuration: fronted)
        let initialFronted: URLSession? = isDomainFrontingEnabled ? URLSession(configuration: fronted) : nil
        state = Mutex(State(frontingEnabled: isDomainFrontingEnabled, frontedSession: initialFronted))
    }

    deinit {
        directSession.finishTasksAndInvalidate()
        state.withLock { $0.frontedSession }?.finishTasksAndInvalidate()
    }

    public var isDomainFrontingEnabled: Bool {
        get { state.withLock { $0.frontingEnabled } }
        set { state.withLock { $0.frontingEnabled = newValue } }
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        if Task.isCancelled { throw URLError(.cancelled) }
        let (session, isFronted) = sessionForCurrentMode()
        var outgoing = request
        if !isFronted, let host = outgoing.url?.host()?.lowercased(),
           host == "e-hentai.org" || host == "ehgt.org" {
            outgoing.assumesHTTP3Capable = true
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: outgoing)
        } catch {
            throw URLError.normalized(error)
        }
        guard let httpResponse = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return HTTPResponse(data: data, response: httpResponse)
    }

    var currentSession: URLSession { sessionForCurrentMode().session }

    private func sessionForCurrentMode() -> (session: URLSession, isFronted: Bool) {
        state.withLock { state in
            guard state.frontingEnabled else { return (directSession, false) }
            if let existing = state.frontedSession { return (existing, true) }
            let session = URLSession(configuration: frontedConfig.configuration)
            state.frontedSession = session
            return (session, true)
        }
    }

    static func makeConfiguration(cookieStorage: HTTPCookieStorage) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = cookieStorage
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        configuration.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 32_000_000)
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 120
        configuration.httpMaximumConnectionsPerHost = 8
        return configuration
    }
}

// MARK: HeadStartTransport

/// Prefetches head-start requests (preserving matching in-flight head-starts) and coalesces
/// concurrent identical `GET` requests with per-caller cancellation isolation.
public final class HeadStartTransport: HTTPTransport {
    private typealias Waiter = CheckedContinuation<HTTPResponse, any Error>
    private struct Ahead { var task: Task<HTTPResponse, any Error>; var since: ContinuousClock.Instant }
    private struct Flight {
        let id: UInt64
        var task: Task<Void, Never>?
        var joined: Set<UInt64>
        var waiters: [UInt64: Waiter] = [:]
    }
    private struct State {
        var ahead: [URLRequest: Ahead] = [:]
        var inFlight: [URLRequest: Flight] = [:]
        var early: [UInt64: Result<HTTPResponse, any Error>] = [:]
        var nextID: UInt64 = 0
        mutating func token() -> UInt64 { nextID &+= 1; return nextID }
    }
    private enum Action {
        case join(flightID: UInt64, token: UInt64)
        case launch(flightID: UInt64, token: UInt64, adopted: Task<HTTPResponse, any Error>?)
        case direct(adopted: Task<HTTPResponse, any Error>?)
    }

    private let base: any HTTPTransport
    private let lifetime: Duration
    private let state = Mutex(State())

    public init(_ base: any HTTPTransport, lifetime: Duration = .seconds(60)) {
        self.base = base; self.lifetime = lifetime
    }

    func sendAhead(_ requests: [URLRequest]) {
        let now = ContinuousClock.now
        let dropped = state.withLock { state -> [Task<HTTPResponse, any Error>] in
            var next: [URLRequest: Ahead] = [:]
            for request in requests where next[request] == nil {
                if let existing = state.ahead.removeValue(forKey: request),
                   existing.since.duration(to: now) < lifetime {
                    next[request] = existing
                } else {
                    next[request] = Ahead(task: Task { [base] in try await base.send(request) }, since: now)
                }
            }
            let unused = Array(state.ahead.values.map(\.task))
            state.ahead = next
            return unused
        }
        for task in dropped { task.cancel() }
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        if Task.isCancelled {
            state.withLock { $0.ahead.removeValue(forKey: request)?.task }?.cancel()
            throw URLError(.cancelled)
        }
        let isGET = (request.httpMethod ?? "GET").uppercased() == "GET"
        let (action, expired) = resolveAction(for: request, isGET: isGET)
        expired?.cancel()

        switch action {
        case .direct(let adopted):
            guard let adopted else { return try await base.send(request) }
            return try await withTaskCancellationHandler { try await adopted.value } onCancel: { adopted.cancel() }
        case .join(let flightID, let token):
            return try await awaitFlight(request: request, flightID: flightID, token: token)
        case .launch(let flightID, let token, let adopted):
            startDriver(for: request, flightID: flightID, adopted: adopted)
            return try await awaitFlight(request: request, flightID: flightID, token: token)
        }
    }

    private func resolveAction(for request: URLRequest, isGET: Bool) -> (Action, Task<HTTPResponse, any Error>?) {
        let now = ContinuousClock.now
        return state.withLock { state in
            if isGET, var existing = state.inFlight[request] {
                let token = state.token()
                existing.joined.insert(token)
                state.inFlight[request] = existing
                return (.join(flightID: existing.id, token: token), nil)
            }
            var adopted, expired: Task<HTTPResponse, any Error>?
            if let entry = state.ahead.removeValue(forKey: request) {
                if entry.since.duration(to: now) < lifetime { adopted = entry.task } else { expired = entry.task }
            }
            guard isGET else { return (.direct(adopted: adopted), expired) }
            let flightID = state.token(), token = state.token()
            state.inFlight[request] = Flight(id: flightID, joined: [token])
            return (.launch(flightID: flightID, token: token, adopted: adopted), expired)
        }
    }

    private func startDriver(for request: URLRequest, flightID: UInt64, adopted: Task<HTTPResponse, any Error>?) {
        let driver = Task { [self, base] in
            let outcome: Result<HTTPResponse, any Error>
            do {
                let response: HTTPResponse
                if let adopted {
                    response = try await withTaskCancellationHandler {
                        try await adopted.value
                    } onCancel: {
                        adopted.cancel()
                    }
                } else {
                    response = try await base.send(request)
                }
                outcome = .success(response)
            } catch {
                outcome = .failure(error)
            }
            let waiters = state.withLock { state -> [Waiter] in
                guard state.inFlight[request]?.id == flightID,
                      let flight = state.inFlight.removeValue(forKey: request)
                else { return [] }
                for token in flight.joined where flight.waiters[token] == nil { state.early[token] = outcome }
                return Array(flight.waiters.values)
            }
            for waiter in waiters { waiter.resume(with: outcome) }
        }
        let cancelledEarly = state.withLock { state -> Bool in
            guard state.inFlight[request]?.id == flightID else { return true }
            state.inFlight[request]?.task = driver
            return false
        }
        if cancelledEarly { driver.cancel() }
    }

    private func awaitFlight(request: URLRequest, flightID: UInt64, token: UInt64) async throws -> HTTPResponse {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let immediate: Result<HTTPResponse, any Error>? = state.withLock { state in
                    if let result = state.early.removeValue(forKey: token) { return result }
                    guard state.inFlight[request]?.id == flightID else { return .failure(URLError(.cancelled)) }
                    state.inFlight[request]?.waiters[token] = continuation
                    return nil
                }
                if let immediate { continuation.resume(with: immediate) }
            }
        } onCancel: {
            let (waiter, cancelledTask) = state.withLock { state -> (Waiter?, Task<Void, Never>?) in
                if state.early[token] != nil {
                    state.early[token] = .failure(URLError(.cancelled))
                    return (nil, nil)
                }
                guard var flight = state.inFlight[request], flight.id == flightID else { return (nil, nil) }
                let existing = flight.waiters.removeValue(forKey: token)
                if existing == nil, flight.joined.contains(token) {
                    state.early[token] = .failure(URLError(.cancelled))
                }
                flight.joined.remove(token)
                if flight.joined.isEmpty {
                    state.inFlight.removeValue(forKey: request)
                    return (existing, flight.task)
                }
                state.inFlight[request] = flight
                return (existing, nil)
            }
            waiter?.resume(throwing: URLError(.cancelled))
            cancelledTask?.cancel()
        }
    }
}
