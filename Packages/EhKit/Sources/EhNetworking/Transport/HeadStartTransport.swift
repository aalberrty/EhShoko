import Foundation
import Synchronization

/// Sends requests before anyone waits for them. The first equal request that comes through
/// `send` takes the answer under way instead of asking again.
///
/// Only the last `sendAhead` counts: requests of an earlier one that nobody took are cancelled.
/// Its answers are for screens that ask within moments: one a minute old was for a screen that
/// never came, and is not shown as if it were new.
public final class HeadStartTransport: HTTPTransport {
    private struct Ahead {
        var tasks: [URLRequest: Task<HTTPResponse, any Error>] = [:]
        var since = ContinuousClock.now
    }

    private let base: any HTTPTransport
    private let lifetime: Duration
    private let ahead = Mutex(Ahead())

    public init(_ base: any HTTPTransport, lifetime: Duration = .seconds(60)) {
        self.base = base
        self.lifetime = lifetime
    }

    func sendAhead(_ requests: [URLRequest]) {
        var started = Ahead()
        for request in requests {
            started.tasks[request] = Task { [base] in try await base.send(request) }
        }
        let unused = ahead.withLock { ahead in
            defer { ahead = started }
            return ahead.tasks.values
        }
        for task in unused { task.cancel() }
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (task, isNew) = ahead.withLock { ahead in
            (ahead.tasks.removeValue(forKey: request), ahead.since.duration(to: .now) < lifetime)
        }
        guard let task, isNew else {
            task?.cancel()
            return try await base.send(request)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
