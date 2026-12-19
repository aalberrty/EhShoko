import EhCore
import EhModels
import Foundation
import Observation
import Synchronization

// MARK: - Observation

/// Calls `body` with `read()` now and after every observed change until cancelled.
@MainActor
func forEachObservedValue<Value: Sendable>(
    of read: @escaping @MainActor @Sendable () -> Value,
    _ body: (Value) -> Void
) async {
    if #available(iOS 26, macOS 26, *) {
        for await value in Observations({ read() }) {
            body(value)
        }
    } else {
        await forEachTrackedValue(of: read, body)
    }
}

/// The iOS 18 `withObservationTracking` loop backing `forEachObservedValue`.
@MainActor
func forEachTrackedValue<Value>(of read: () -> Value, _ body: (Value) -> Void) async {
    while !Task.isCancelled {
        let signal = ChangeSignal()
        let value = withObservationTracking(read) { signal.fire() }
        body(value)
        await signal.wait()
    }
}

nonisolated private final class ChangeSignal: Sendable {
    private enum State {
        case idle
        case fired
        case waiting(CheckedContinuation<Void, Never>)
    }

    private let state = Mutex(State.idle)

    func fire() {
        let waiter: CheckedContinuation<Void, Never>? = state.withLock { state in
            defer { state = .fired }
            if case .waiting(let continuation) = state { return continuation }
            return nil
        }
        waiter?.resume()
    }

    func wait() async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let hasFired = state.withLock { state in
                    if case .fired = state { return true }
                    state = .waiting(continuation)
                    return false
                }
                if hasFired { continuation.resume() }
            }
        } onCancel: {
            fire()
        }
    }
}

// MARK: - Model tasks & outcomes

/// Keyed main-actor task registry cancelled automatically on `deinit`.
nonisolated final class ModelTasks: Sendable {
    private let tasks = Mutex<[String: Task<Void, Never>]>([:])

    init() {}

    deinit {
        tasks.withLock { tasks in
            for task in tasks.values { task.cancel() }
        }
    }

    @discardableResult
    func run(_ key: String, _ operation: @escaping @MainActor @Sendable () async -> Void) -> Task<Void, Never> {
        let task = Task { @MainActor in await operation() }
        tasks.withLock { tasks in
            tasks[key]?.cancel()
            tasks[key] = task
        }
        return task
    }

    func cancel(_ key: String) {
        tasks.withLock { tasks in
            tasks.removeValue(forKey: key)?.cancel()
        }
    }
}

/// Awaited request result folding cancellation and `AppError`.
nonisolated enum Outcome<Value: Sendable>: Sendable {
    case success(Value)
    case failure(AppError)
    case cancelled

    static func of(
        isolation: isolated (any Actor)? = #isolation, _ body: () async throws -> Value
    ) async -> Outcome<Value> {
        do {
            return .success(try await body())
        } catch is CancellationError {
            return .cancelled
        } catch let error as AppError {
            return Task.isCancelled ? .cancelled : .failure(error)
        } catch {
            return Task.isCancelled ? .cancelled : .failure(.unknown)
        }
    }

    func signpostOutcome(_ describe: (Value) -> String = { _ in "done" }) -> String {
        switch self {
        case .success(let value): describe(value)
        case .failure: "failed"
        case .cancelled: "cancelled"
        }
    }
}

/// One-shot haptic event; each emission carries a unique `id`.
public struct OperationFeedback: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case success
        case failure
    }

    public let id: Int
    public let kind: Kind

    public var isSuccess: Bool { kind == .success }
}

struct FeedbackCounter {
    private var count = 0

    mutating func next(_ kind: OperationFeedback.Kind) -> OperationFeedback {
        count += 1
        return OperationFeedback(id: count, kind: kind)
    }
}

nonisolated extension GalleryListSource {
    var signpostName: String {
        switch self {
        case .frontpage: "frontpage"
        case .popular: "popular"
        case .watched: "watched"
        case .favorites: "favorites"
        case .toplists: "toplists"
        case .search: "search"
        }
    }
}
