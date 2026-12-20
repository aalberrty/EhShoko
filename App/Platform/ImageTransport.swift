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
        } onCancel: { Task { await self.abandon(id) } }
    }

    func release() {
        if let next = waiters.popLast() { next.continuation.resume() } else { running = max(running - 1, 0) }
    }

    /// Runs `operation` on the caller's executor while holding one limiter slot, guaranteeing release.
    nonisolated func withSlot<T>(_ operation: () async throws -> T) async throws -> T {
        try await acquire()
        do { let value = try await operation(); await release(); return value }
        catch { await release(); throw error }
    }

    private func abandon(_ id: Int) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }
}

// MARK: - DiskImageCache

/// Content-addressed disk cache under `Library/Caches/Images/` with SHA-256 hex filenames,
/// serial FIFO disk I/O (never holding `Mutex` across syscalls), throttled LRU mtime updates,
/// and automatic directory recovery if iOS purges the cache directory.
nonisolated final class DiskImageCache: Sendable {
    private typealias Waiter = CheckedContinuation<Void, Never>

    private struct PendingWrite { let generation: Int; let data: Data; var waiters: [Waiter] = [] }

    private struct State {
        var sizeLimit = 2048 * 1024 * 1024, nextGeneration = 0, clearingCount = 0
        var pending: [String: PendingWrite] = [:]
        var removing: [String: Int] = [:]
        var touchedAt: [String: ContinuousClock.Instant] = [:]
    }

    /// Mutable flag owned exclusively by `ioQueue` (never accessed under `state`).
    private final class DirectoryFlag: @unchecked Sendable { var ready = false }

    private static let hexDigits = Array("0123456789abcdef".utf8)
    private static let touchAgeSeconds: TimeInterval = 86_400
    private static let maxTouchedEntries = 4096
    private let directory = URL.cachesDirectory.appending(path: "Images", directoryHint: .isDirectory)
    private let state = Mutex(State())
    private let directoryFlag = DirectoryFlag()
    private let ioQueue = DispatchQueue(label: "app.ehshoko.disk-cache", qos: .utility)

    func hashedKey(for key: String) -> String { Self.sha256Hex(key) }
    func setSizeLimit(_ bytes: Int) { state.withLock { $0.sizeLimit = max(bytes, 0) } }
    func fileURL(forHashedKey hash: String) -> URL { directory.appending(path: hash, directoryHint: .notDirectory) }

    func isCached(forHashedKey hash: String) -> Bool {
        let fast: Bool? = state.withLock { store in
            if store.pending[hash] != nil { return true }
            if store.removing[hash] != nil || store.clearingCount > 0 { return false }
            return nil
        }
        return fast ?? FileManager.default.fileExists(atPath: fileURL(forHashedKey: hash).path)
    }

    func read(forHashedKey hash: String) -> Data? {
        let now = ContinuousClock.now
        let check = state.withLock { store -> (pending: Data?, skipDisk: Bool, needsTouch: Bool) in
            if let pending = store.pending[hash] { return (pending.data, true, false) }
            if store.removing[hash] != nil || store.clearingCount > 0 { return (nil, true, false) }
            let isHot = store.touchedAt[hash].map { now - $0 < .seconds(Self.touchAgeSeconds) } ?? false
            return (nil, false, !isHot)
        }
        if check.skipDisk { return check.pending }
        let url = fileURL(forHashedKey: hash)
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        if check.needsTouch { scheduleTouchIfNeeded(hash: hash, url: url, now: now) }
        return data
    }

    func waitForStore(forHashedKey hash: String) async {
        await withCheckedContinuation { cont in
            let ready = state.withLock { store -> Bool in
                guard store.pending[hash] != nil else { return true }
                store.pending[hash]?.waiters.append(cont)
                return false
            }
            if ready { cont.resume() }
        }
    }

    func store(_ data: Data, forHashedKey hash: String) {
        let (gen, cancelled) = state.withLock { store -> (Int?, [Waiter]) in
            guard store.sizeLimit > 0 else { return (nil, store.pending.removeValue(forKey: hash)?.waiters ?? []) }
            store.nextGeneration += 1
            let gen = store.nextGeneration
            let waiters = store.pending[hash]?.waiters ?? []
            store.pending[hash] = PendingWrite(generation: gen, data: data, waiters: waiters)
            store.removing.removeValue(forKey: hash)
            return (gen, [])
        }
        cancelled.forEach { $0.resume() }
        guard let gen else { return }
        let dest = fileURL(forHashedKey: hash)
        // Serial FIFO queue orders writes/removes/clears; superseded writes bail before touching disk.
        ioQueue.async { [self] in
            guard state.withLock({ $0.pending[hash]?.generation == gen }) else { return }
            writeToDisk(data, to: dest)
            let waiters = state.withLock { store -> [Waiter] in
                guard store.pending[hash]?.generation == gen else { return [] }
                recordTouch(hash, at: .now, in: &store)
                return store.pending.removeValue(forKey: hash)?.waiters ?? []
            }
            waiters.forEach { $0.resume() }
        }
    }

    func remove(forHashedKey hash: String) {
        let (gen, waiters) = state.withLock { store -> (Int, [Waiter]) in
            store.nextGeneration += 1
            let waiters = store.pending.removeValue(forKey: hash)?.waiters ?? []
            store.removing[hash] = store.nextGeneration
            store.touchedAt.removeValue(forKey: hash)
            return (store.nextGeneration, waiters)
        }
        waiters.forEach { $0.resume() }
        let dest = fileURL(forHashedKey: hash)
        ioQueue.async { [self] in
            try? FileManager.default.removeItem(at: dest)
            state.withLock { if $0.removing[hash] == gen { $0.removing.removeValue(forKey: hash) } }
        }
    }

    @concurrent
    func byteCount() async -> Int {
        await onIO { [self] in
            listFiles(keys: [.fileSizeKey]).reduce(0) { sum, url in
                sum + ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
    }

    @concurrent
    func clear() async {
        let waiters = state.withLock { store -> [Waiter] in
            let all = store.pending.values.flatMap(\.waiters)
            store.pending.removeAll(); store.removing.removeAll(); store.touchedAt.removeAll()
            store.clearingCount += 1
            return all
        }
        waiters.forEach { $0.resume() }
        await onIO { [self] in
            directoryFlag.ready = false
            try? FileManager.default.removeItem(at: directory)
            state.withLock { $0.clearingCount -= 1 }
        }
    }

    @concurrent
    func evictIfNeeded() async {
        let limit = state.withLock { $0.sizeLimit }
        await onIO { [self] in
            let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
            var entries: [(url: URL, size: Int, date: Date)] = []
            var total = 0
            for url in listFiles(keys: Array(keys)) {
                guard let vals = try? url.resourceValues(forKeys: keys), let size = vals.fileSize else { continue }
                total += size
                entries.append((url, size, vals.contentModificationDate ?? .distantPast))
            }
            guard total > limit else { return }
            entries.sort { $0.date < $1.date }
            let target = limit / 2
            var evicted: [String] = []
            for entry in entries where total > target {
                try? FileManager.default.removeItem(at: entry.url)
                evicted.append(entry.url.lastPathComponent)
                total -= entry.size
            }
            if !evicted.isEmpty {
                state.withLock { store in evicted.forEach { store.touchedAt.removeValue(forKey: $0) } }
            }
        }
    }

    private func listFiles(keys: [URLResourceKey]) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: .skipsHiddenFiles
        )) ?? []
    }

    private func onIO<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { cont in ioQueue.async { cont.resume(returning: work()) } }
    }

    private func scheduleTouchIfNeeded(hash: String, url: URL, now: ContinuousClock.Instant) {
        let shouldTouch = state.withLock { store -> Bool in
            if let last = store.touchedAt[hash], now - last < .seconds(Self.touchAgeSeconds) { return false }
            recordTouch(hash, at: now, in: &store)
            return true
        }
        guard shouldTouch else { return }
        ioQueue.async {
            let nowDate = Date()
            let mtime = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            guard mtime.map({ nowDate.timeIntervalSince($0) > Self.touchAgeSeconds }) ?? true else { return }
            var target = url
            var values = URLResourceValues()
            values.contentModificationDate = nowDate
            try? target.setResourceValues(values)
        }
    }

    private func recordTouch(_ hash: String, at now: ContinuousClock.Instant, in store: inout State) {
        if store.touchedAt.count >= Self.maxTouchedEntries { store.touchedAt.removeAll(keepingCapacity: true) }
        store.touchedAt[hash] = now
    }

    private func ensureDirectoryOnIO() {
        guard !directoryFlag.ready else { return }
        let ok = (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil
        if ok { directoryFlag.ready = true }
    }

    private func writeToDisk(_ data: Data, to dest: URL) {
        ensureDirectoryOnIO()
        do { try data.write(to: dest, options: .atomic) } catch {
            // iOS may purge Library/Caches/Images/ while alive; recreate directory and retry once.
            directoryFlag.ready = false; ensureDirectoryOnIO()
            try? data.write(to: dest, options: .atomic)
        }
    }

    private static func sha256Hex(_ input: String) -> String {
        var bytes = [UInt8]()
        bytes.reserveCapacity(64)
        for byte in SHA256.hash(data: Data(input.utf8)) {
            bytes.append(hexDigits[Int(byte >> 4)]); bytes.append(hexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

// MARK: - ImageDownloadSession

/// Coalescing `URLSessionDataDelegate` downloader with lazy session creation (0 ms at launch),
/// in-place priority promotion, HTTP status errors, and 250 ms throttled progress reporting.
nonisolated final class ImageDownloadSession: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    typealias ProgressHandler = @MainActor @Sendable (ImageLoadProgress) -> Void
    private typealias DataContinuation = CheckedContinuation<Data, any Error>

    private static let maxPayloadBytes = 128 * 1024 * 1024

    private struct Waiter {
        let continuation: DataContinuation, priority: Float, progress: ProgressHandler?
        var gate = ImageLoadProgressGate()
    }

    private enum Slot { case pending, active(url: URL, waiter: Waiter) }
    private enum RegisterResult { case cancel, start(URLSessionDataTask), join(initialProgress: ImageLoadProgress?) }

    /// Class (not struct) so `buffer.append` and `waiterIDs` mutate in-place under `Mutex` without CoW copies.
    private final class Entry {
        let task: URLSessionDataTask
        var priority: Float, buffer = Data(), expectedBytes: Int64 = 0, waiterIDs: [Int]
        init(task: URLSessionDataTask, priority: Float, waiterIDs: [Int]) {
            self.task = task; self.priority = priority; self.waiterIDs = waiterIDs
        }
    }

    private struct State {
        var session: URLSession?, domainFronting = false, extraProtocols: [AnyClass] = []
        var nextWaiterID = 0, slots: [Int: Slot] = [:], inFlight: [URL: Entry] = [:]
    }
    private let state = Mutex(State())
    private let delegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "app.ehshoko.image-download"; queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()

    func setDomainFronting(_ enabled: Bool) {
        reconfigure {
            guard $0.domainFronting != enabled else { return false }
            $0.domainFronting = enabled; return true
        }
    }

    func installURLProtocol(_ protocolClass: AnyClass) {
        reconfigure {
            guard !$0.extraProtocols.contains(where: { $0 == protocolClass }) else { return false }
            $0.extraProtocols.insert(protocolClass, at: 0); return true
        }
    }

    func promote(url: URL, to priority: Float) {
        state.withLock { store in
            guard let entry = store.inFlight[url], priority > entry.priority else { return }
            entry.priority = priority; entry.task.priority = priority
        }
    }

    func download(_ url: URL, priority: Float, progress: ProgressHandler?) async throws -> Data {
        let waiterID = state.withLock { store -> Int in
            store.nextWaiterID += 1; store.slots[store.nextWaiterID] = .pending; return store.nextWaiterID
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                switch registerWaiter(
                    id: waiterID, url: url, priority: priority, progress: progress, continuation: continuation
                ) {
                case .cancel: continuation.resume(throwing: CancellationError())
                case .start(let task): task.resume()
                case .join(let initial):
                    if let progress, let initial { Task { @MainActor in progress(initial) } }
                }
            }
        } onCancel: { cancelWaiter(id: waiterID) }
    }

    private func reconfigure(_ update: (inout State) -> Bool) {
        let (old, displaced) = state.withLock { store -> (URLSession?, [Waiter]) in
            guard update(&store) else { return (nil, []) }
            let prev = store.session
            store.session = nil
            let displaced = store.inFlight.values.flatMap { popWaiters(for: $0, in: &store) }
            store.inFlight.removeAll()
            return (prev, displaced)
        }
        old?.invalidateAndCancel()
        displaced.forEach { $0.continuation.resume(throwing: URLError(.cancelled)) }
    }

    private func registerWaiter(
        id waiterID: Int, url: URL, priority: Float, progress: ProgressHandler?, continuation: DataContinuation
    ) -> RegisterResult {
        state.withLock { store in
            guard store.slots[waiterID] != nil, !Task.isCancelled else {
                store.slots.removeValue(forKey: waiterID); return .cancel
            }
            var waiter = Waiter(continuation: continuation, priority: priority, progress: progress)
            if let entry = store.inFlight[url] {
                var initial: ImageLoadProgress?
                if progress != nil, entry.expectedBytes > 0, !entry.buffer.isEmpty {
                    let cur = ImageLoadProgress(
                        receivedBytes: Int64(entry.buffer.count), expectedBytes: entry.expectedBytes
                    )
                    if waiter.gate.admits(cur) { initial = cur }
                }
                if priority > entry.priority { entry.priority = priority; entry.task.priority = priority }
                entry.waiterIDs.append(waiterID)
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
        let (continuation, task) = state.withLock { store -> (DataContinuation?, URLSessionDataTask?) in
            guard case .active(let url, let waiter) = store.slots.removeValue(forKey: waiterID) else {
                return (nil, nil)
            }
            var taskToCancel: URLSessionDataTask?
            if let entry = store.inFlight[url] {
                entry.waiterIDs.removeAll { $0 == waiterID }
                if entry.waiterIDs.isEmpty { store.inFlight.removeValue(forKey: url); taskToCancel = entry.task }
            }
            return (waiter.continuation, taskToCancel)
        }
        continuation?.resume(throwing: CancellationError())
        task?.cancel()
    }

    private func makeConfiguration(from store: State) -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = .shared; config.httpShouldSetCookies = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData; config.urlCache = nil
        config.timeoutIntervalForRequest = 15; config.timeoutIntervalForResource = 120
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
        let expected = max(response.expectedContentLength, 0)
        var rejection: (any Error)?
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            rejection = ImagePipelineError.httpStatus(http.statusCode)
        } else if expected > Int64(Self.maxPayloadBytes) {
            rejection = URLError(.dataLengthExceedsMaximum)
        }
        if let rejection {
            let (waiters, _) = popEntry(for: url, matching: dataTask)
            completionHandler(.cancel)
            waiters.forEach { $0.continuation.resume(throwing: rejection) }
            return
        }
        state.withLock { store in
            guard let entry = store.inFlight[url], entry.task === dataTask else { return }
            entry.expectedBytes = expected
            if expected > 0 { entry.buffer.reserveCapacity(Int(min(expected, 8 * 1024 * 1024))) }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let url = dataTask.originalRequest?.url else { return }
        let (updates, overflow) = state.withLock { store -> ([(ProgressHandler, ImageLoadProgress)], [Waiter]) in
            guard let entry = store.inFlight[url], entry.task === dataTask else { return ([], []) }
            if entry.buffer.count + data.count > Self.maxPayloadBytes {
                store.inFlight.removeValue(forKey: url)
                return ([], popWaiters(for: entry, in: &store))
            }
            entry.buffer.append(data)
            guard entry.expectedBytes > 0 else { return ([], []) }
            let prog = ImageLoadProgress(receivedBytes: Int64(entry.buffer.count), expectedBytes: entry.expectedBytes)
            var admitted: [(ProgressHandler, ImageLoadProgress)] = []
            for id in entry.waiterIDs {
                guard case .active(let slotURL, var waiter) = store.slots[id],
                      let handler = waiter.progress, waiter.gate.admits(prog) else { continue }
                store.slots[id] = .active(url: slotURL, waiter: waiter)
                admitted.append((handler, prog))
            }
            return (admitted, [])
        }
        if !overflow.isEmpty {
            dataTask.cancel()
            overflow.forEach { $0.continuation.resume(throwing: URLError(.dataLengthExceedsMaximum)) }
        } else if !updates.isEmpty {
            Task { @MainActor in updates.forEach { $0.0($0.1) } }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let url = task.originalRequest?.url else { return }
        let (waiters, data) = popEntry(for: url, matching: task)
        let result: Result<Data, any Error> = error.map(Result.failure) ?? .success(data)
        waiters.forEach { $0.continuation.resume(with: result) }
    }

    private func popEntry(for url: URL, matching task: URLSessionTask) -> ([Waiter], Data) {
        state.withLock { store in
            guard let entry = store.inFlight[url], entry.task === task else { return ([], Data()) }
            store.inFlight.removeValue(forKey: url)
            return (popWaiters(for: entry, in: &store), entry.buffer)
        }
    }

    private func popWaiters(for entry: Entry, in store: inout State) -> [Waiter] {
        entry.waiterIDs.compactMap { id in
            guard case .active(_, let waiter) = store.slots.removeValue(forKey: id) else { return nil }
            return waiter
        }
    }
}
