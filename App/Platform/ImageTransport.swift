import CryptoKit
import EhNetworking
import Foundation
import Synchronization

// MARK: - ConcurrencyLimiter

/// LIFO concurrency limiter: serves newest waiters first so fast flings decode landed pages first.
actor ConcurrencyLimiter {
    private let limit: Int
    private var running = 0
    private var nextID = 0
    private var waiters: [(id: Int, continuation: CheckedContinuation<Void, any Error>)] = []

    init(limit: Int) { self.limit = max(limit, 1) }

    func acquire() async throws {
        try Task.checkCancellation()
        if running < limit { running += 1; return }
        let id = nextID
        nextID += 1
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()) }
                else { waiters.append((id, continuation)) }
            }
        } onCancel: {
            Task { await self.abandon(id) }
        }
    }

    func release() {
        if let next = waiters.popLast() { next.continuation.resume() } else { running -= 1 }
    }

    private func abandon(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }
}

// MARK: - DiskImageCache

/// Content-addressed disk cache under `Library/Caches/Images/` with SHA-256 hex filenames,
/// `pendingStores` coalescing, mapped reads, and background LRU eviction.
nonisolated final class DiskImageCache: Sendable {
    private struct PendingStore {
        let id: Int
        let data: Data
        let task: Task<Void, Never>
    }

    private struct State {
        var sizeLimit = 2048 * 1024 * 1024
        var directoryReady = false
        var lastID = 0
        var pending: [String: PendingStore] = [:]
    }

    private static let hexDigits = Array("0123456789abcdef".utf8)
    private let directory = URL.cachesDirectory.appending(path: "Images", directoryHint: .isDirectory)
    private let state = Mutex(State())

    func setSizeLimit(_ bytes: Int) { state.withLock { $0.sizeLimit = max(bytes, 0) } }

    func fileURL(forKey key: String) -> URL {
        directory.appending(path: Self.sha256Hex(key), directoryHint: .notDirectory)
    }

    func isCached(forKey key: String) -> Bool {
        if state.withLock({ $0.pending[key] != nil }) { return true }
        return FileManager.default.fileExists(atPath: fileURL(forKey: key).path)
    }

    func read(forKey key: String) -> Data? {
        if let pending = state.withLock({ $0.pending[key]?.data }) { return pending }
        return try? Data(contentsOf: fileURL(forKey: key), options: .mappedIfSafe)
    }

    func waitForStore(forKey key: String) async {
        await state.withLock({ $0.pending[key]?.task })?.value
    }

    func store(_ data: Data, forKey key: String) {
        let dest = fileURL(forKey: key)
        state.withLock { storeState in
            storeState.lastID += 1
            let storeID = storeState.lastID
            let task = Task.detached(priority: .utility) { [self] in
                guard !Task.isCancelled else { return }
                self.ensureDirectory()
                guard !Task.isCancelled else { return }
                try? data.write(to: dest, options: .atomic)
                self.state.withLock { inner in
                    if inner.pending[key]?.id == storeID { inner.pending[key] = nil }
                }
            }
            storeState.pending[key] = PendingStore(id: storeID, data: data, task: task)
        }
    }

    func remove(forKey key: String) {
        state.withLock { $0.pending.removeValue(forKey: key) }?.task.cancel()
        try? FileManager.default.removeItem(at: fileURL(forKey: key))
    }

    @concurrent
    func byteCount() async -> Int {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles
        ) else { return 0 }
        return urls.reduce(0) { sum, url in
            sum + ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    @concurrent
    func clear() async {
        let tasks = state.withLock { storeState -> [Task<Void, Never>] in
            let active = storeState.pending.values.map(\.task)
            storeState.pending.removeAll()
            storeState.directoryReady = false
            return active
        }
        tasks.forEach { $0.cancel() }
        for task in tasks { await task.value }
        try? FileManager.default.removeItem(at: directory)
    }

    @concurrent
    func evictIfNeeded() async {
        let limit = state.withLock { $0.sizeLimit }
        guard limit > 0, let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: .skipsHiddenFiles
        ) else { return }

        var entries: [(url: URL, size: Int, date: Date)] = []
        var total = 0
        for url in urls {
            guard let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = vals.fileSize
            else { continue }
            total += size
            entries.append((url, size, vals.contentModificationDate ?? .distantPast))
        }
        guard total > limit else { return }
        entries.sort { $0.date < $1.date }
        let target = limit / 2
        for entry in entries where total > target {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    private func ensureDirectory() {
        state.withLock { storeState in
            guard !storeState.directoryReady else { return }
            if (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil {
                storeState.directoryReady = true
            }
        }
    }

    private static func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        var bytes = [UInt8]()
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

// MARK: - ImageDownloadSession

/// Coalescing `URLSessionDataDelegate` downloader with lazy session creation (0 ms at launch),
/// in-place priority promotion, HTTP status errors, and 250 ms throttled progress reporting.
nonisolated final class ImageDownloadSession: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    typealias ProgressHandler = @MainActor @Sendable (ImageLoadProgress) -> Void

    private struct Waiter {
        let continuation: CheckedContinuation<Data, any Error>
        let priority: Float
        let progress: ProgressHandler?
        var gate = ImageLoadProgressGate()
    }

    private enum Slot {
        case pending
        case active(url: URL, waiter: Waiter)
    }

    private struct Entry {
        let task: URLSessionDataTask
        var priority: Float
        var buffer = Data()
        var expectedBytes: Int64 = 0
        var waiterIDs: [Int] = []
    }

    private struct State {
        var session: URLSession?
        var domainFronting = false
        var extraProtocols: [AnyClass] = []
        var nextWaiterID = 0
        var slots: [Int: Slot] = [:]
        var inFlight: [URL: Entry] = [:]
    }

    private let state = Mutex(State())
    private let delegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "app.ehshoko.image-download"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()

    func setDomainFronting(_ enabled: Bool) {
        let (old, displaced) = state.withLock { store -> (URLSession?, [Waiter]) in
            guard store.domainFronting != enabled else { return (nil, []) }
            store.domainFronting = enabled
            return detachSession(in: &store)
        }
        old?.invalidateAndCancel()
        displaced.forEach { $0.continuation.resume(throwing: URLError(.cancelled)) }
    }

    func installURLProtocol(_ protocolClass: AnyClass) {
        let (old, displaced) = state.withLock { store -> (URLSession?, [Waiter]) in
            guard !store.extraProtocols.contains(where: { $0 == protocolClass }) else { return (nil, []) }
            store.extraProtocols.insert(protocolClass, at: 0)
            return detachSession(in: &store)
        }
        old?.invalidateAndCancel()
        displaced.forEach { $0.continuation.resume(throwing: URLError(.cancelled)) }
    }

    func currentConfiguration() -> URLSessionConfiguration {
        state.withLock { makeConfiguration(from: $0) }
    }

    func applyConfiguration(_ configuration: URLSessionConfiguration) {
        let (old, displaced) = state.withLock { store -> (URLSession?, [Waiter]) in
            store.domainFronting = configuration.isDomainFrontingEnabled
            let base = Set((URLSessionConfiguration.ephemeral.protocolClasses ?? []).map(ObjectIdentifier.init))
            store.extraProtocols = (configuration.protocolClasses ?? []).filter { cls in
                !base.contains(ObjectIdentifier(cls)) && !String(describing: cls).contains("DFURLProtocol")
            }
            return detachSession(in: &store)
        }
        old?.invalidateAndCancel()
        displaced.forEach { $0.continuation.resume(throwing: URLError(.cancelled)) }
    }

    private func detachSession(in store: inout State) -> (URLSession?, [Waiter]) {
        let prev = store.session
        store.session = nil
        let displaced: [Waiter] = store.inFlight.values.flatMap { entry in
            entry.waiterIDs.compactMap { id in
                guard case .active(_, let waiter) = store.slots.removeValue(forKey: id) else { return nil }
                return waiter
            }
        }
        store.inFlight.removeAll()
        return (prev, displaced)
    }

    func promote(url: URL, to priority: Float) {
        state.withLock { store in
            guard var entry = store.inFlight[url], priority > entry.priority else { return }
            entry.priority = priority
            entry.task.priority = priority
            store.inFlight[url] = entry
        }
    }

    func download(_ url: URL, priority: Float, progress: ProgressHandler?) async throws -> Data {
        let waiterID = state.withLock { store -> Int in
            store.nextWaiterID += 1
            store.slots[store.nextWaiterID] = .pending
            return store.nextWaiterID
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let outcome = registerWaiter(
                    id: waiterID, url: url, priority: priority, progress: progress, continuation: continuation
                )
                switch outcome {
                case .cancel:
                    continuation.resume(throwing: CancellationError())
                case .start(let task):
                    task.resume()
                case .join(let initial):
                    if let progress, let initial { Task { @MainActor in progress(initial) } }
                }
            }
        } onCancel: {
            cancelWaiter(id: waiterID)
        }
    }

    private enum RegisterResult {
        case cancel
        case start(URLSessionDataTask)
        case join(initialProgress: ImageLoadProgress?)
    }

    private func registerWaiter(
        id waiterID: Int, url: URL, priority: Float, progress: ProgressHandler?,
        continuation: CheckedContinuation<Data, any Error>
    ) -> RegisterResult {
        state.withLock { store in
            guard store.slots[waiterID] != nil, !Task.isCancelled else {
                store.slots.removeValue(forKey: waiterID)
                return .cancel
            }
            var waiter = Waiter(continuation: continuation, priority: priority, progress: progress)
            if var entry = store.inFlight[url] {
                var initial: ImageLoadProgress?
                if progress != nil, entry.expectedBytes > 0, !entry.buffer.isEmpty {
                    let current = ImageLoadProgress(
                        receivedBytes: Int64(entry.buffer.count), expectedBytes: entry.expectedBytes
                    )
                    if waiter.gate.admits(current) { initial = current }
                }
                if priority > entry.priority {
                    entry.priority = priority
                    entry.task.priority = priority
                }
                entry.waiterIDs.append(waiterID)
                store.inFlight[url] = entry
                store.slots[waiterID] = .active(url: url, waiter: waiter)
                return .join(initialProgress: initial)
            }
            let session = store.session ?? {
                let config = makeConfiguration(from: store)
                let created = URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)
                store.session = created
                return created
            }()
            let task = session.dataTask(with: url)
            task.priority = priority
            store.inFlight[url] = Entry(task: task, priority: priority, waiterIDs: [waiterID])
            store.slots[waiterID] = .active(url: url, waiter: waiter)
            return .start(task)
        }
    }

    private func cancelWaiter(id waiterID: Int) {
        let pair = state.withLock { store -> (CheckedContinuation<Data, any Error>?, URLSessionDataTask?) in
            guard case .active(let url, let waiter) = store.slots.removeValue(forKey: waiterID) else {
                return (nil, nil)
            }
            var taskToCancel: URLSessionDataTask?
            if var entry = store.inFlight[url] {
                entry.waiterIDs.removeAll { $0 == waiterID }
                if entry.waiterIDs.isEmpty {
                    store.inFlight.removeValue(forKey: url)
                    taskToCancel = entry.task
                } else {
                    store.inFlight[url] = entry
                }
            }
            return (waiter.continuation, taskToCancel)
        }
        pair.0?.resume(throwing: CancellationError())
        pair.1?.cancel()
    }

    private func makeConfiguration(from store: State) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = .shared
        config.httpShouldSetCookies = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpMaximumConnectionsPerHost = 6
        if store.domainFronting { config.setDomainFronting(true) }
        if !store.extraProtocols.isEmpty {
            config.protocolClasses = store.extraProtocols + (config.protocolClasses ?? [])
        }
        return config
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let url = dataTask.originalRequest?.url else { completionHandler(.cancel); return }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let (waiters, _) = popEntry(for: url, matching: dataTask)
            completionHandler(.cancel)
            let error = ImagePipelineError.httpStatus(http.statusCode)
            waiters.forEach { $0.continuation.resume(throwing: error) }
            return
        }
        let expected = max(response.expectedContentLength, 0)
        state.withLock { store in
            guard var entry = store.inFlight[url], entry.task === dataTask else { return }
            entry.expectedBytes = expected
            if expected > 0 { entry.buffer.reserveCapacity(Int(min(expected, 8 * 1024 * 1024))) }
            store.inFlight[url] = entry
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let url = dataTask.originalRequest?.url else { return }
        let updates = state.withLock { store -> [(ProgressHandler, ImageLoadProgress)] in
            guard var entry = store.inFlight[url], entry.task === dataTask else { return [] }
            entry.buffer.append(data)
            store.inFlight[url] = entry
            guard entry.expectedBytes > 0 else { return [] }
            let progress = ImageLoadProgress(
                receivedBytes: Int64(entry.buffer.count), expectedBytes: entry.expectedBytes
            )
            var admitted: [(ProgressHandler, ImageLoadProgress)] = []
            for id in entry.waiterIDs {
                guard case .active(let slotURL, var waiter) = store.slots[id],
                      let handler = waiter.progress, waiter.gate.admits(progress)
                else { continue }
                store.slots[id] = .active(url: slotURL, waiter: waiter)
                admitted.append((handler, progress))
            }
            return admitted
        }
        if !updates.isEmpty {
            Task { @MainActor in updates.forEach { $0.0($0.1) } }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let url = task.originalRequest?.url else { return }
        let (waiters, data) = popEntry(for: url, matching: task)
        if let error {
            waiters.forEach { $0.continuation.resume(throwing: error) }
        } else {
            waiters.forEach { $0.continuation.resume(returning: data) }
        }
    }

    private func popEntry(for url: URL, matching task: URLSessionTask) -> ([Waiter], Data) {
        state.withLock { store in
            guard let entry = store.inFlight[url], entry.task === task else { return ([], Data()) }
            store.inFlight.removeValue(forKey: url)
            let popped: [Waiter] = entry.waiterIDs.compactMap { id in
                guard case .active(_, let waiter) = store.slots.removeValue(forKey: id) else { return nil }
                return waiter
            }
            return (popped, entry.buffer)
        }
    }
}
