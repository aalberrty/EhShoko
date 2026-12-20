import Foundation
import os
import Security
import Synchronization

// MARK: Resolver & trust

/// Sticky fixed-IP resolver for fronted domains, rotating only on transport failures so
/// pooled TLS / HTTP/2 connections are reused across requests.
enum DomainResolver {
    private static let selected = Mutex<[ResolvableDomain: Int]>([:])

    static func isKnown(domain: String) -> Bool { ResolvableDomain(rawValue: domain) != nil }

    static func resolve(domain: String) -> String? {
        guard let known = ResolvableDomain(rawValue: domain) else { return nil }
        let pool = known.ipPool
        guard !pool.isEmpty else { return nil }
        let index = selected.withLock { map in
            if let existing = map[known] { return existing }
            let picked = Int.random(in: 0..<pool.count)
            map[known] = picked
            return picked
        }
        return pool[index % pool.count]
    }

    static func rotate(domain: String, failedAddress: String) {
        guard let known = ResolvableDomain(rawValue: domain) else { return }
        let pool = known.ipPool
        guard pool.count > 1 else { return }
        // Compare-and-swap on the failed IP so concurrent failures on the same address rotate once
        // instead of stepping through every backup IP and wrapping back onto the bad one.
        selected.withLock { map in
            let current = map[known] ?? 0
            guard pool[current % pool.count] == failedAddress else { return }
            map[known] = (current + 1) % pool.count
        }
    }
}

enum ResolvableDomain: String, CaseIterable {
    case ehgt = "ehgt.org", ehgt0 = "gt0.ehgt.org", ehgt1 = "gt1.ehgt.org"
    case ehgt2 = "gt2.ehgt.org", ehgt3 = "gt3.ehgt.org", ehgtul = "ul.ehgt.org"
    case ehentai = "e-hentai.org", exhentai = "exhentai.org"
    case repo = "repo.e-hentai.org", forums = "forums.e-hentai.org", github = "raw.githubusercontent.com"

    var ipPool: [String] {
        switch self {
        case .ehgt, .ehgt0, .ehgt1, .ehgt2, .ehgt3: ["37.48.89.44", "81.171.10.48", "178.162.139.24", "178.162.140.212"]
        case .ehgtul: ["94.100.24.82", "94.100.24.72"]
        case .ehentai: ["104.20.134.21", "104.20.135.21", "172.67.0.127"]
        case .exhentai:
            ["178.175.128.252", "178.175.129.252", "178.175.129.254",
             "178.175.128.254", "178.175.132.20", "178.175.132.22"]
        case .repo: ["94.100.28.57", "94.100.29.73"]
        case .forums: ["94.100.18.243"]
        case .github: ["151.101.0.133", "151.101.64.133", "151.101.128.133", "151.101.192.133"]
        }
    }
}

enum DFTrust {
    static func evaluate(_ trust: SecTrust, host: String) -> Bool {
        guard SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString)) == errSecSuccess else {
            return false
        }
        var error: CFError?
        guard SecTrustEvaluateWithError(trust, &error) else {
            let reason = error.map { CFErrorCopyDescription($0) as String } ?? "unknown"
            NetworkLog.logger.error("Domain fronting cert invalid for \(host, privacy: .public): \(reason)")
            return false
        }
        return true
    }
}

// MARK: Request & response rewriting

extension URL {
    func replacingHost(with newHost: String?) -> URL? {
        guard var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else { return nil }
        components.host = newHost
        return components.url
    }
}

extension URLRequest {
    var hasHostField: Bool { hostKey?.isEmpty == false }
    var hostKey: String? { allHTTPHeaderFields?.keys.first { $0.lowercased() == "host" } }
    var domain: String? { hostKey.flatMap { allHTTPHeaderFields?[$0] } ?? url?.host }
    var domainURL: URL? { url?.replacingHost(with: domain) }

    func fronted(resolve: (String) -> String?, cookieStorage: HTTPCookieStorage) -> URLRequest? {
        frontedParts(resolve: resolve, cookieStorage: cookieStorage)?.request
    }

    func frontedParts(
        resolve: (String) -> String?, cookieStorage: HTTPCookieStorage
    ) -> (domain: String, address: String, domainURL: URL, request: URLRequest)? {
        let key = hostKey
        let headerHost = key.flatMap { allHTTPHeaderFields?[$0] }
        guard let url, let domain = headerHost ?? url.host, let address = resolve(domain),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return nil }

        let targetDomainURL: URL
        if headerHost == nil || url.host == domain {
            targetDomainURL = url
        } else {
            components.host = domain
            guard let rebuilt = components.url else { return nil }
            targetDomainURL = rebuilt
        }
        components.host = address
        guard let addressURL = components.url else { return nil }

        var request = self
        request.url = addressURL
        if key?.isEmpty != false { request.setValue(domain, forHTTPHeaderField: "Host") }
        if let cookies = cookieStorage.cookies(for: targetDomainURL), !cookies.isEmpty {
            for (field, value) in HTTPCookie.requestHeaderFields(with: cookies) {
                request.setValue(value, forHTTPHeaderField: field)
            }
        }
        request.httpShouldHandleCookies = false
        if let body = bodyData() { request.httpBody = body }
        return (domain, address, targetDomainURL, request)
    }

    func bodyData() -> Data? {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        let bufferSize = 32 * 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var body = Data()
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: bufferSize)
            if count > 0 { body.append(buffer, count: count) } else {
                if count < 0, let error = stream.streamError {
                    NetworkLog.logger.error("Domain fronting body read failed: \(error)")
                }
                break
            }
        }
        return body
    }
}

func dfRedirectURL(location: String, relativeTo url: URL) -> URL? {
    URL(string: location, relativeTo: url)?.absoluteURL
}

extension HTTPURLResponse {
    /// Rewrites the fixed-IP response URL back to the fronted domain while keeping `expectedContentLength`
    /// intact — `URLSession` transparently decompresses gzip/deflate bodies but leaves the compressed
    /// `Content-Length` header in `allHeaderFields`, which would otherwise mislead Foundation on rebuild.
    func readdressed(to url: URL) -> HTTPURLResponse {
        var fields: [String: String] = [:]
        fields.reserveCapacity(allHeaderFields.count)
        var hasEncoding = false
        var lengthKey: String?
        for (name, value) in allHeaderFields {
            guard let name = name as? String, let value = value as? String else { continue }
            fields[name] = value
            if name.caseInsensitiveCompare("Content-Encoding") == .orderedSame {
                hasEncoding = true
            } else if name.caseInsensitiveCompare("Content-Length") == .orderedSame {
                lengthKey = name
            }
        }
        if hasEncoding, let key = lengthKey, Int64(fields[key] ?? "") != expectedContentLength {
            fields.removeValue(forKey: key)
            if expectedContentLength >= 0 { fields["Content-Length"] = String(expectedContentLength) }
        }
        let version = "HTTP/1.1"
        guard let copy = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: version, headerFields: fields)
        else { return self }
        guard copy.expectedContentLength != expectedContentLength else { return copy }
        if let key = lengthKey { fields.removeValue(forKey: key) }
        if expectedContentLength >= 0 { fields["Content-Length"] = String(expectedContentLength) }
        return HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: version, headerFields: fields) ?? copy
    }
}

// MARK: Loader, sessions & URLProtocol

enum DFLoadEvent: Sendable {
    case redirected(to: URLRequest, response: HTTPURLResponse)
    case received(HTTPURLResponse)
    case loaded(Data)
    case finished
    case failed(URLError)
}

struct DFLoad: Sendable { let cancel: @Sendable () -> Void }

final class DFLoader: Sendable {
    typealias Resolve = @Sendable (_ domain: String) -> String?
    typealias EvaluateTrust = @Sendable (_ trust: SecTrust, _ host: String) -> Bool
    static let live = DFLoader()

    private let resolve: Resolve
    private let canFront: @Sendable (String) -> Bool
    private let onFailure: @Sendable (String, String) -> Void
    private let cookieStorage: HTTPCookieStorage
    private let evaluateTrust: EvaluateTrust
    private let sessions = Mutex<[String: DFHostSession]>([:])

    init(
        resolve: Resolve? = nil,
        cookieStorage: HTTPCookieStorage = .shared,
        evaluateTrust: @escaping EvaluateTrust = DFTrust.evaluate
    ) {
        if let resolve {
            self.resolve = resolve; canFront = { resolve($0) != nil }; onFailure = { _, _ in }
        } else {
            self.resolve = DomainResolver.resolve(domain:)
            canFront = DomainResolver.isKnown(domain:)
            onFailure = DomainResolver.rotate(domain:failedAddress:)
        }
        self.cookieStorage = cookieStorage
        self.evaluateTrust = evaluateTrust
    }

    func fronts(_ request: URLRequest) -> Bool { request.domain.map(canFront) ?? false }

    func load(_ request: URLRequest, onEvent: @escaping @Sendable (DFLoadEvent) -> Void) -> DFLoad {
        guard let parts = request.frontedParts(resolve: resolve, cookieStorage: cookieStorage) else {
            onEvent(.failed(URLError(.unsupportedURL)))
            return DFLoad {}
        }
        let domain = parts.domain, failedAddress = parts.address, notifyFailure = onFailure
        return session(for: domain).start(parts.request, for: parts.domainURL) { event in
            if case .failed(let error) = event,
               error.code != .cancelled, error.code != .notConnectedToInternet
            {
                notifyFailure(domain, failedAddress)
            }
            onEvent(event)
        }
    }

    private func session(for domain: String) -> DFHostSession {
        sessions.withLock { map in
            if let existing = map[domain] { return existing }
            let created = DFHostSession(host: domain, cookieStorage: cookieStorage, evaluateTrust: evaluateTrust)
            map[domain] = created
            return created
        }
    }
}

final class DFHostSession: Sendable {
    private let delegate: DFSessionDelegate
    private let session: URLSession

    init(host: String, cookieStorage: HTTPCookieStorage, evaluateTrust: @escaping DFLoader.EvaluateTrust) {
        delegate = DFSessionDelegate(host: host, cookieStorage: cookieStorage, evaluateTrust: evaluateTrust)
        session = URLSession(configuration: Self.makeConfiguration(), delegate: delegate, delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func start(_ request: URLRequest, for url: URL, onEvent: @escaping @Sendable (DFLoadEvent) -> Void) -> DFLoad {
        let task = session.dataTask(with: request)
        delegate.track(task, url: url, onEvent: onEvent)
        task.resume()
        return DFLoad { [self] in delegate.forget(task); task.cancel() }
    }

    static func makeConfiguration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 120
        config.httpMaximumConnectionsPerHost = 8
        return config
    }
}

private final class DFSessionDelegate: NSObject, URLSessionDataDelegate, Sendable {
    struct Tracked { let url: URL; let onEvent: @Sendable (DFLoadEvent) -> Void; var failedTrust = false }
    private let host: String
    private let cookieStorage: HTTPCookieStorage
    private let evaluateTrust: DFLoader.EvaluateTrust
    private let loads = Mutex<[Int: Tracked]>([:])

    init(host: String, cookieStorage: HTTPCookieStorage, evaluateTrust: @escaping DFLoader.EvaluateTrust) {
        self.host = host; self.cookieStorage = cookieStorage; self.evaluateTrust = evaluateTrust
    }

    func track(_ task: URLSessionTask, url: URL, onEvent: @escaping @Sendable (DFLoadEvent) -> Void) {
        loads.withLock { $0[task.taskIdentifier] = Tracked(url: url, onEvent: onEvent) }
    }

    @discardableResult
    func forget(_ task: URLSessionTask) -> Tracked? { loads.withLock { $0.removeValue(forKey: task.taskIdentifier) } }

    private func storeCookies(from response: HTTPURLResponse, for url: URL) {
        guard let fields = response.allHeaderFields as? [String: String] else { return }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        if !cookies.isEmpty { cookieStorage.setCookies(cookies, for: url, mainDocumentURL: nil) }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust else {
            completionHandler(.performDefaultHandling, nil); return
        }
        if let trust = challenge.protectionSpace.serverTrust, evaluateTrust(trust, host) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            loads.withLock { $0[task.taskIdentifier]?.failedTrust = true }
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
        guard let load = loads.withLock({ $0[task.taskIdentifier] }) else { return }
        storeCookies(from: response, for: load.url)
        guard let location = response.value(forHTTPHeaderField: "Location"),
              let target = dfRedirectURL(location: location, relativeTo: load.url),
              forget(task) != nil
        else { return }
        task.cancel()
        let redirect = Self.buildRedirectRequest(
            from: task.originalRequest, origin: load.url, target: target, statusCode: response.statusCode
        )
        load.onEvent(.redirected(to: redirect, response: response.readdressed(to: load.url)))
    }

    private static func buildRedirectRequest(
        from original: URLRequest?, origin: URL, target: URL, statusCode: Int
    ) -> URLRequest {
        let preserveBody = statusCode == 307 || statusCode == 308
        let sameOrigin = isSameOrigin(origin, target)
        var redirect = URLRequest(url: target)
        redirect.httpMethod = preserveBody ? (original?.httpMethod ?? "GET") : "GET"
        if preserveBody { redirect.httpBody = original?.httpBody }
        for (field, value) in original?.allHTTPHeaderFields ?? [:] {
            let lower = field.lowercased()
            // Always drop Host and Cookie so the next hop computes them for `target`.
            if lower == "host" || lower == "cookie" { continue }
            if !sameOrigin && (lower == "authorization" || lower == "proxy-authorization") { continue }
            if !preserveBody && (lower == "content-type" || lower == "content-length") { continue }
            redirect.setValue(value, forHTTPHeaderField: field)
        }
        return redirect
    }

    private static func isSameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        let lhsScheme = lhs.scheme?.lowercased(), rhsScheme = rhs.scheme?.lowercased()
        let lhsPort = lhs.port ?? (lhsScheme == "https" ? 443 : 80)
        let rhsPort = rhs.port ?? (rhsScheme == "https" ? 443 : 80)
        return lhsScheme == rhsScheme && lhs.host?.lowercased() == rhs.host?.lowercased() && lhsPort == rhsPort
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let load = loads.withLock({ $0[dataTask.taskIdentifier] }) else {
            completionHandler(.cancel); return
        }
        guard let http = response as? HTTPURLResponse else {
            forget(dataTask); completionHandler(.cancel)
            load.onEvent(.failed(URLError(.badServerResponse, userInfo: [NSURLErrorFailingURLErrorKey: load.url])))
            return
        }
        storeCookies(from: http, for: load.url)
        load.onEvent(.received(http.readdressed(to: load.url)))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        loads.withLock { $0[dataTask.taskIdentifier] }?.onEvent(.loaded(data))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let load = forget(task) else { return }
        guard let error else { load.onEvent(.finished); return }
        var info: [String: Any] = [NSURLErrorFailingURLErrorKey: load.url]
        if load.failedTrust {
            load.onEvent(.failed(URLError(.serverCertificateUntrusted, userInfo: info)))
        } else {
            info[NSUnderlyingErrorKey] = error
            info[NSLocalizedDescriptionKey] = error.localizedDescription
            load.onEvent(.failed(URLError((error as? URLError)?.code ?? .unknown, userInfo: info)))
        }
    }
}

public class DFURLProtocol: URLProtocol, @unchecked Sendable {
    private let current = Mutex<DFLoad?>(nil)
    class var loader: DFLoader { .live }

    override public class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override public class func canInit(with request: URLRequest) -> Bool {
        guard let scheme = request.url?.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return false }
        return loader.fronts(request)
    }

    override public func startLoading() {
        let runLoop = ClientRunLoop(runLoop: CFRunLoopGetCurrent())
        let load = Self.loader.load(request) { [weak self] event in
            guard let self else { return }
            runLoop.perform { self.report(event) }
        }
        current.withLock { $0 = load }
    }

    override public func stopLoading() { current.withLock { $0.take() }?.cancel() }

    private func report(_ event: DFLoadEvent) {
        guard current.withLock({ $0 != nil }) else { return }
        switch event {
        case .redirected(let req, let res): client?.urlProtocol(self, wasRedirectedTo: req, redirectResponse: res)
        case .received(let res): client?.urlProtocol(self, didReceive: res, cacheStoragePolicy: .notAllowed)
        case .loaded(let data): client?.urlProtocol(self, didLoad: data)
        case .finished: client?.urlProtocolDidFinishLoading(self)
        case .failed(let error): client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

private struct ClientRunLoop: @unchecked Sendable {
    let runLoop: CFRunLoop?
    func perform(_ block: @escaping @Sendable () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue, block)
        CFRunLoopWakeUp(runLoop)
    }
}

extension URLSessionConfiguration {
    public func setDomainFronting(_ enabled: Bool) {
        var classes = (protocolClasses ?? []).filter { $0 != DFURLProtocol.self }
        if enabled { classes.insert(DFURLProtocol.self, at: 0) }
        protocolClasses = classes
    }

    public var isDomainFrontingEnabled: Bool { protocolClasses?.contains { $0 == DFURLProtocol.self } ?? false }
}
