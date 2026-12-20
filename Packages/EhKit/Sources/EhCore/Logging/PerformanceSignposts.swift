import EhNetworking
import Foundation
import os

/// `os_signpost` intervals under `app.ehshoko` / `Performance` for launch and runtime budgets.
public enum PerformanceSignposts {
    public static let subsystem = AppLogger.subsystem
    public static let category = "Performance"
    static let signposter = OSSignposter(subsystem: subsystem, category: category)
    static let launch = LaunchSignposts(signposter: signposter)

    public struct Name: Sendable {
        let text: StaticString
        public static let launch = Name(text: "Launch")
        public static let firstContent = Name(text: "FirstContent")
        public static let galleryOpen = Name(text: "GalleryOpen")
        public static let readerOpen = Name(text: "ReaderOpen")
        public static let listPage = Name(text: "ListPage")
        public static let pageTranslate = Name(text: "PageTranslate")
        public static let pageTranslateLoad = Name(text: "PageTranslateLoad")
        public static let compareDrag = Name(text: "CompareDrag")
    }

    public static func begin(_ name: Name, _ detail: String = "") -> PerformanceInterval {
        PerformanceInterval(name: name, detail: detail, signposter: signposter)
    }

    public static func appStarted() { launch.start() }
    public static func rootAppeared() { launch.rootAppeared() }
    public static func launchReady() { launch.ready() }
    public static func contentShown(_ detail: String) { launch.contentShown(detail) }
}

/// Active signpost interval; ending more than once is a no-op and deinit ends open intervals as `"abandoned"`.
public final class PerformanceInterval: Sendable {
    public static let responseEvent = "Response"

    private let name: PerformanceSignposts.Name
    private let detail: String
    private let signposter: OSSignposter
    private let state: OSAllocatedUnfairLock<OSSignpostIntervalState?>

    init(name: PerformanceSignposts.Name, detail: String, signposter: OSSignposter) {
        self.name = name
        self.detail = detail
        self.signposter = signposter
        let begun = signposter.beginInterval(name.text, id: signposter.makeSignpostID(), "\(detail, privacy: .public)")
        state = OSAllocatedUnfairLock(uncheckedState: begun)
    }

    public var isEnded: Bool { state.withLockUnchecked { $0 == nil } }

    public func event(_ message: String) {
        guard !isEnded else { return }
        signposter.emitEvent(name.text, "\(message, privacy: .public)")
    }

    public func markingResponses<Value: Sendable>(
        _ operation: @Sendable () async throws -> Value
    ) async rethrows -> Value {
        try await ResponseArrival.$observer.withValue({ [self] in
            event(detail.isEmpty ? Self.responseEvent : "\(Self.responseEvent) \(detail)")
        }, operation: operation)
    }

    public func end(_ outcome: String = "done") {
        let begun = state.withLockUnchecked { current -> OSSignpostIntervalState? in
            defer { current = nil }
            return current
        }
        guard let begun else { return }
        signposter.endInterval(name.text, begun, "\(outcome, privacy: .public)")
    }

    deinit { end("abandoned") }
}

final class LaunchSignposts: Sendable {
    private struct Intervals {
        var hasStarted = false
        var launch: PerformanceInterval?
        var firstContent: PerformanceInterval?
    }

    private let signposter: OSSignposter
    private let intervals = OSAllocatedUnfairLock(initialState: Intervals())

    init(signposter: OSSignposter) { self.signposter = signposter }

    func start() {
        intervals.withLock { state in
            guard !state.hasStarted else { return }
            state.hasStarted = true
            state.launch = PerformanceInterval(name: .launch, detail: "", signposter: signposter)
            state.firstContent = PerformanceInterval(name: .firstContent, detail: "", signposter: signposter)
        }
    }

    @discardableResult
    func rootAppeared() -> Bool {
        guard let launch = take(\.launch) else { return false }
        launch.end(ProcessStart.millisecondsSinceStart().map { "\($0) ms since process start" } ?? "done")
        return true
    }

    func ready() { intervals.withLock { $0.firstContent }?.event("LaunchReady") }

    @discardableResult
    func contentShown(_ detail: String) -> Bool {
        guard let firstContent = take(\.firstContent) else { return false }
        firstContent.end(detail)
        return true
    }

    private func take(_ keyPath: WritableKeyPath<Intervals, PerformanceInterval?> & Sendable) -> PerformanceInterval? {
        intervals.withLock { state in defer { state[keyPath: keyPath] = nil }; return state[keyPath: keyPath] }
    }
}

enum ProcessStart {
    static func millisecondsSinceStart(now: Date = Date()) -> Int? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        let started = Date(timeIntervalSince1970: TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000)
        return Int((now.timeIntervalSince(started) * 1_000).rounded())
    }
}
