import Foundation
import Synchronization

/// Sends requests before anyone waits for them. The first equal request that comes through
/// `send` takes the answer under way instead of asking again.
///
/// Only the last `sendAhead` counts: requests of an earlier one that nobody took are cancelled.
public final class HeadStartTransport: HTTPTransport {
    private let base: any HTTPTransport
    private let ahead = Mutex<[URLRequest: Task<HTTPResponse, any Error>]>([:])

    public init(_ base: any HTTPTransport) {
        self.base = base
    }

    func sendAhead(_ requests: [URLRequest]) {
        var started: [URLRequest: Task<HTTPResponse, any Error>] = [:]
        for request in requests {
            started[request] = Task { [base] in try await base.send(request) }
        }
        let unused = ahead.withLock { ahead in
            defer { ahead = started }
            return ahead.values
        }
        for task in unused { task.cancel() }
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        guard let task = ahead.withLock({ $0.removeValue(forKey: request) }) else {
            return try await base.send(request)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
