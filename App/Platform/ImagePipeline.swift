import EhCore
import EhFeatures
import Foundation
import Synchronization
import UIKit

nonisolated enum ImagePipelineError: Error, Equatable, Sendable {
    case undecodable
    case httpStatus(Int)
}

/// Native image download, disk-cache, memory-cache, cover, sprite, and reader decoding pipeline.
nonisolated final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()
    static let prefetchPriority = URLSessionTask.lowPriority

    /// Compatibility facade for harnesses (`ImagePipeline.cache.*`).
    static let cache = CacheFacade(pipeline: .shared)

    private struct ReaderDecodeKey: Hashable, Sendable { let url: URL; let targetID: String }

    private let coverCache = NSCache<NSURL, UIImage>()
    private let imageCache = NSCache<NSString, UIImage>()
    private let diskCache = DiskImageCache()
    private let session = ImageDownloadSession()
    private let decodeLimiter = ConcurrencyLimiter(limit: 3)
    private let sheetLoads = CoalescedLoads<URL, CGImage>()
    private let readerLoads = CoalescedLoads<ReaderDecodeKey, UIImage>()
    private let backgroundObserver = Mutex(false)
    private let evictionInFlight = Mutex(false)

    private init() {
        applyMemoryLimits(ImageCacheLimits.standard(physicalMemory: ProcessInfo.processInfo.physicalMemory).memoryBytes)
    }

    // MARK: Configuration & Cache Control

    func applyLimits(_ limits: ImageCacheLimits) {
        applyMemoryLimits(limits.memoryBytes)
        diskCache.setSizeLimit(limits.diskBytes)
        installBackgroundEvictionIfNeeded()
    }

    func setDomainFronting(_ enabled: Bool) { session.setDomainFronting(enabled) }

    #if DEBUG || HARNESS
    func installURLProtocol(_ protocolClass: AnyClass) { session.installURLProtocol(protocolClass) }
    static func installURLProtocol(_ protocolClass: AnyClass) { shared.installURLProtocol(protocolClass) }
    #endif

    func clearMemory() { coverCache.removeAllObjects(); imageCache.removeAllObjects() }
    @concurrent func clearDisk() async { await diskCache.clear() }
    @concurrent func clearAll() async { clearMemory(); await diskCache.clear() }
    @concurrent func diskByteCount() async -> Int { await diskCache.byteCount() }

    // MARK: Reader Pages

    func cachedImage(for url: URL, target: ImageDecodeTarget) -> UIImage? {
        imageCache.object(forKey: memoryKey(url, variant: target.identifier))
    }

    @concurrent
    func image(
        for url: URL, target: ImageDecodeTarget, displayScale: CGFloat, keepsInMemory: Bool = true,
        progress: (@MainActor @Sendable (ImageLoadProgress) -> Void)? = nil
    ) async throws -> UIImage {
        if let cached = cachedImage(for: url, target: target) { return cached }
        let loadKey = ReaderDecodeKey(url: url, targetID: target.identifier)
        let image = try await readerLoads.run(for: loadKey, progress: progress) { [self] _, onProgress in
            let decoded = try await decodeWithRetry(
                url: url, priority: URLSessionTask.defaultPriority, progress: onProgress,
                cachedBeforeDecode: { self.cachedImage(for: url, target: target) }
            ) { ImageDecoder.decode($0, target: target, displayScale: displayScale) }
            if keepsInMemory {
                let key = memoryKey(url, variant: target.identifier)
                imageCache.setObject(decoded, forKey: key, cost: decoded.estimatedMemoryCost)
            }
            return decoded
        }
        let memKey = memoryKey(url, variant: target.identifier)
        if keepsInMemory, imageCache.object(forKey: memKey) == nil {
            imageCache.setObject(image, forKey: memKey, cost: image.estimatedMemoryCost)
        }
        return image
    }

    // MARK: Covers & Prefetching

    func cachedCover(for url: URL) -> UIImage? { coverCache.object(forKey: url as NSURL) }

    @concurrent
    func loadCover(for url: URL, priority: Float = URLSessionTask.defaultPriority) async throws -> UIImage {
        if let cached = cachedCover(for: url) { return cached }
        let image = try await decodeWithRetry(
            url: url, priority: priority, progress: nil, cachedBeforeDecode: { self.cachedCover(for: url) }
        ) { DownsampleProcessor.cover.decode($0, displayScale: 1) }
        coverCache.setObject(image, forKey: url as NSURL, cost: image.estimatedMemoryCost)
        return image
    }

    /// Prefetches covers through `CoverLoads` so on-screen views coalesce and promote them in place.
    @discardableResult
    func prefetchCovers(_ urls: [URL]) -> Task<Void, Never> {
        let missing = urls.filter { cachedCover(for: $0) == nil }
        return Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                var iterator = missing.makeIterator()
                for _ in 0..<5 {
                    guard let next = iterator.next() else { break }
                    group.addTask { _ = await CoverLoads.shared.load(next, priority: ImagePipeline.prefetchPriority) }
                }
                while await group.next() != nil {
                    guard !Task.isCancelled, let next = iterator.next() else { break }
                    group.addTask { _ = await CoverLoads.shared.load(next, priority: ImagePipeline.prefetchPriority) }
                }
            }
        }
    }

    func promoteDownload(for url: URL, to priority: Float) { session.promote(url: url, to: priority) }

    // MARK: Downsampled & Sprite Images

    func cachedImage(for url: URL, downsample: DownsampleProcessor) -> UIImage? {
        imageCache.object(forKey: memoryKey(url, variant: downsample.identifier))
    }

    @concurrent
    func image(for url: URL, downsample: DownsampleProcessor, displayScale: CGFloat) async throws -> UIImage {
        if let cached = cachedImage(for: url, downsample: downsample) { return cached }
        let image = try await decodeWithRetry(
            url: url, priority: URLSessionTask.defaultPriority, progress: nil,
            cachedBeforeDecode: { self.cachedImage(for: url, downsample: downsample) }
        ) { downsample.decode($0, displayScale: displayScale) }
        let key = memoryKey(url, variant: downsample.identifier)
        imageCache.setObject(image, forKey: key, cost: image.estimatedMemoryCost)
        return image
    }

    func cachedSprite(sheetURL: URL, rect: CGRect) -> UIImage? {
        guard let cropRect = validSpriteRect(rect) else { return nil }
        return imageCache.object(forKey: spriteKey(sheetURL: sheetURL, rect: cropRect))
    }

    /// Coalesces concurrent tiles of one sheet into one download + decode, stores opaque crops in
    /// `NSCache`, and drops the full sheet immediately (0 MB retained outside `NSCache`).
    @concurrent
    func loadSprite(sheetURL: URL, rect: CGRect, displayScale: CGFloat = 1) async throws -> UIImage {
        guard let cropRect = validSpriteRect(rect) else { throw ImagePipelineError.undecodable }
        let cacheKey = spriteKey(sheetURL: sheetURL, rect: cropRect)
        if let cached = imageCache.object(forKey: cacheKey) { return cached }
        let sheet = try await acquireDecodedSheet(for: sheetURL)
        guard let tile = ImageDecoding.render(sheet, crop: cropRect) else { throw ImagePipelineError.undecodable }
        let image = UIImage(cgImage: tile, scale: displayScale, orientation: .up)
        imageCache.setObject(image, forKey: cacheKey, cost: image.estimatedMemoryCost)
        return image
    }

    // MARK: Prefetch & Originals

    @concurrent
    func prefetch(_ url: URL) async throws -> CGSize? {
        guard !url.isFileURL else { return ImageDecoder.pixelSize(ofFileAt: url) }
        let hash = diskCache.hashedKey(for: url.absoluteString)
        if diskCache.isCached(forHashedKey: hash) {
            await diskCache.waitForStore(forHashedKey: hash)
            return ImageDecoder.pixelSize(ofFileAt: diskCache.fileURL(forHashedKey: hash))
        }
        let data = try await session.download(url, priority: Self.prefetchPriority, progress: nil)
        guard let size = ImageDecoder.pixelSize(of: data) else { return nil }
        diskCache.store(data, forHashedKey: hash)
        await diskCache.waitForStore(forHashedKey: hash)
        return size
    }

    @concurrent
    func originalData(for url: URL) async throws -> Data {
        if url.isFileURL { return try Data(contentsOf: url) }
        let hash = diskCache.hashedKey(for: url.absoluteString)
        if let data = diskCache.read(forHashedKey: hash) { return data }
        let data = try await session.download(url, priority: URLSessionTask.defaultPriority, progress: nil)
        if ImageDecoder.pixelSize(of: data) != nil { diskCache.store(data, forHashedKey: hash) }
        return data
    }

    @concurrent
    func storedOriginalData(for url: URL) async -> Data? {
        if url.isFileURL { return try? Data(contentsOf: url, options: .mappedIfSafe) }
        return diskCache.read(forHashedKey: diskCache.hashedKey(for: url.absoluteString))
    }

    @concurrent func cachedData(for url: URL) async -> Data? { await storedOriginalData(for: url) }

    func storeData(_ data: Data, for url: URL) {
        guard !url.isFileURL else { return }
        diskCache.store(data, forHashedKey: diskCache.hashedKey(for: url.absoluteString))
    }

    // MARK: Static Forwarders

    static func cachedImage(for url: URL, target: ImageDecodeTarget) -> UIImage? {
        shared.cachedImage(for: url, target: target)
    }

    @concurrent
    static func image(
        for url: URL, target: ImageDecodeTarget, displayScale: CGFloat, keepsInMemory: Bool = true,
        progress: (@MainActor @Sendable (ImageLoadProgress) -> Void)? = nil
    ) async throws -> UIImage {
        try await shared.image(
            for: url, target: target, displayScale: displayScale, keepsInMemory: keepsInMemory, progress: progress
        )
    }

    @concurrent static func prefetch(_ url: URL) async throws -> CGSize? { try await shared.prefetch(url) }
    @concurrent static func originalData(for url: URL) async throws -> Data { try await shared.originalData(for: url) }
    @concurrent
    static func storedOriginalData(for url: URL) async -> Data? { await shared.storedOriginalData(for: url) }

    // MARK: Internals

    private func applyMemoryLimits(_ totalBytes: Int) {
        // NSCache treats totalCostLimit == 0 as unlimited; clamp to >= 1 byte and clear when <= 0.
        if totalBytes <= 0 { clearMemory() }
        let clamped = max(totalBytes, 0)
        let coverLimit = max(min(clamped / 4, 64 * 1024 * 1024), 1)
        coverCache.totalCostLimit = coverLimit
        imageCache.totalCostLimit = max(clamped - coverLimit, 1)
    }

    private func installBackgroundEvictionIfNeeded() {
        let shouldInstall = backgroundObserver.withLock { if $0 { return false }; $0 = true; return true }
        guard shouldInstall else { return }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.scheduleBackgroundEviction() }
        }
    }

    @MainActor
    private func scheduleBackgroundEviction() {
        guard evictionInFlight.withLock({ if $0 { return false }; $0 = true; return true }) else { return }
        let taskGuard = BackgroundTaskGuard(name: "ImageDiskEviction")
        Task.detached(priority: .utility) { [self] in
            await self.diskCache.evictIfNeeded()
            self.evictionInFlight.withLock { $0 = false }
            await taskGuard.end()
        }
    }

    private func memoryKey(_ url: URL, variant: String) -> NSString { "\(url.absoluteString)@\(variant)" as NSString }

    private func validSpriteRect(_ rect: CGRect) -> CGRect? {
        guard isFiniteRect(rect), rect.width > 0, rect.height > 0 else { return nil }
        return rect.integral
    }

    private func isFiniteRect(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.minX.isFinite && rect.minY.isFinite
            && rect.width.isFinite && rect.height.isFinite
    }

    private func spriteKey(sheetURL: URL, rect: CGRect) -> NSString {
        guard isFiniteRect(rect) else { return "\(sheetURL.absoluteString)@s(invalid)" as NSString }
        let coords = "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))"
        return "\(sheetURL.absoluteString)@s(\(coords))" as NSString
    }

    @concurrent
    private func decodeWithRetry<T: Sendable>(
        url: URL, priority: Float, progress: (@MainActor @Sendable (ImageLoadProgress) -> Void)?,
        cachedBeforeDecode: (@Sendable () -> T?)? = nil, work: @Sendable (Data) -> T?
    ) async throws -> T {
        let isRemote = !url.isFileURL
        let hash = isRemote ? diskCache.hashedKey(for: url.absoluteString) : ""
        var downloaded: Data?
        if isRemote, !diskCache.isCached(forHashedKey: hash) {
            downloaded = try await session.download(url, priority: priority, progress: progress)
        }
        var outcome = try await decodeSlot(
            data: downloaded, url: url, hashedKey: hash, cachedBeforeDecode: cachedBeforeDecode, work: work
        )
        if outcome == nil, isRemote, downloaded == nil {
            diskCache.remove(forHashedKey: hash)
            let fresh = try await session.download(url, priority: priority, progress: progress)
            downloaded = fresh
            outcome = try await decodeSlot(
                data: fresh, url: url, hashedKey: hash, cachedBeforeDecode: cachedBeforeDecode, work: work
            )
        }
        guard let outcome else {
            if isRemote, downloaded == nil { diskCache.remove(forHashedKey: hash) }
            throw ImagePipelineError.undecodable
        }
        // Only persist downloaded bytes after decode verifies them, preventing corrupt cache entries.
        if outcome.decoded, let downloaded, isRemote { diskCache.store(downloaded, forHashedKey: hash) }
        return outcome.value
    }

    @concurrent
    private func decodeSlot<T: Sendable>(
        data: Data?, url: URL, hashedKey: String,
        cachedBeforeDecode: (@Sendable () -> T?)?, work: @Sendable (Data) -> T?
    ) async throws -> (value: T, decoded: Bool)? {
        try await decodeLimiter.withSlot {
            try Task.checkCancellation()
            if let cached = cachedBeforeDecode?() { return (cached, false) }
            let bytes = data ?? (url.isFileURL
                ? (try? Data(contentsOf: url, options: .mappedIfSafe))
                : diskCache.read(forHashedKey: hashedKey))
            try Task.checkCancellation()
            guard let bytes, let value = work(bytes) else {
                try Task.checkCancellation()
                return nil
            }
            try Task.checkCancellation()
            return (value, true)
        }
    }

    @concurrent
    private func acquireDecodedSheet(for sheetURL: URL) async throws -> CGImage {
        try await sheetLoads.run(for: sheetURL) { [self] _, _ in
            // Decode sheet once via ImageIO; each tile renders its own crop in `loadSprite`.
            try await decodeWithRetry(url: sheetURL, priority: URLSessionTask.defaultPriority, progress: nil) {
                ImageDecoding.source(from: $0).flatMap(ImageDecoding.decodedFullImage(from:))
            }
        }
    }
}

// MARK: - Facades, CoalescedLoads & CoverLoads

nonisolated extension ImagePipeline {
    nonisolated struct CacheFacade: Sendable {
        let pipeline: ImagePipeline
        func clearMemoryCache() { pipeline.clearMemory() }
        func clearCache() {
            pipeline.clearMemory()
            Task.detached(priority: .utility) { await pipeline.clearDisk() }
        }
        func clearCache() async { await pipeline.clearAll() }
        func clearDiskCache(completion: (@Sendable () -> Void)? = nil) {
            Task.detached(priority: .utility) { await pipeline.clearDisk(); completion?() }
        }
    }
}

@MainActor
private final class BackgroundTaskGuard {
    private var id = UIBackgroundTaskIdentifier.invalid
    init(name: String) { id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in self?.end() } }
    func end() { guard id != .invalid else { return }; UIApplication.shared.endBackgroundTask(id); id = .invalid }
}

/// Per-waiter coalescing map backed by `Mutex`: cancelling one waiter immediately resumes that waiter,
/// cancels the shared task only when the last waiter leaves, and supports priority promotion.
private nonisolated final class CoalescedLoads<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    typealias ProgressHandler = @MainActor @Sendable (ImageLoadProgress) -> Void
    private typealias Continuation = CheckedContinuation<Value, any Error>

    private struct Waiter { let continuation: Continuation; let progress: ProgressHandler? }
    private enum Slot { case pending, active(key: Key, waiter: Waiter) }
    private enum Registration { case cancelled, joined(progress: ImageLoadProgress?, promoted: Float?), started }

    private final class Load: @unchecked Sendable {
        var task: Task<Void, Never>?, priority: Float, waiterIDs: [Int], lastProgress: ImageLoadProgress?
        init(priority: Float, waiterIDs: [Int]) { self.priority = priority; self.waiterIDs = waiterIDs }
    }

    private struct State { var nextWaiterID = 0, slots: [Int: Slot] = [:], loads: [Key: Load] = [:] }
    private let state = Mutex(State())

    func run(
        for key: Key, priority: Float = URLSessionTask.defaultPriority, progress: ProgressHandler? = nil,
        onPromote: (@Sendable (Float) -> Void)? = nil,
        work: @escaping @Sendable (@Sendable () -> Float, @escaping ProgressHandler) async throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        let waiterID = state.withLock { store -> Int in
            store.nextWaiterID += 1; store.slots[store.nextWaiterID] = .pending; return store.nextWaiterID
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let reg = state.withLock { store -> Registration in
                    guard store.slots[waiterID] != nil, !Task.isCancelled else {
                        store.slots.removeValue(forKey: waiterID); return .cancelled
                    }
                    let waiter = Waiter(continuation: continuation, progress: progress)
                    if let existing = store.loads[key] {
                        existing.waiterIDs.append(waiterID)
                        store.slots[waiterID] = .active(key: key, waiter: waiter)
                        let promoted = priority > existing.priority ? priority : nil
                        if let promoted { existing.priority = promoted }
                        return .joined(progress: existing.lastProgress, promoted: promoted)
                    }
                    let load = Load(priority: priority, waiterIDs: [waiterID])
                    store.loads[key] = load
                    store.slots[waiterID] = .active(key: key, waiter: waiter)
                    load.task = Task.detached { [self] in
                        let outcome: Result<Value, any Error>
                        do {
                            let getPriority: @Sendable () -> Float = { self.state.withLock { _ in load.priority } }
                            let onProg: ProgressHandler = { @MainActor prog in self.report(prog, key: key, load: load) }
                            outcome = .success(try await work(getPriority, onProg))
                        } catch { outcome = .failure(error) }
                        self.finish(key: key, load: load, result: outcome)
                    }
                    return .started
                }
                switch reg {
                case .cancelled: continuation.resume(throwing: CancellationError())
                case .joined(let latest, let promoted):
                    if let promoted { onPromote?(promoted) }
                    if let progress, let latest { Task { @MainActor in progress(latest) } }
                case .started: break
                }
            }
        } onCancel: { cancelWaiter(id: waiterID) }
    }

    @MainActor
    private func report(_ progress: ImageLoadProgress, key: Key, load: Load) {
        let handlers = state.withLock { store -> [ProgressHandler] in
            guard store.loads[key] === load else { return [] }
            load.lastProgress = progress
            return load.waiterIDs.compactMap { id in
                guard case .active(_, let waiter) = store.slots[id] else { return nil }
                return waiter.progress
            }
        }
        handlers.forEach { $0(progress) }
    }

    private func finish(key: Key, load: Load, result: Result<Value, any Error>) {
        let waiters = state.withLock { store -> [Continuation] in
            guard store.loads[key] === load else { return [] }
            store.loads.removeValue(forKey: key)
            return load.waiterIDs.compactMap { id in
                guard case .active(_, let waiter) = store.slots.removeValue(forKey: id) else { return nil }
                return waiter.continuation
            }
        }
        waiters.forEach { $0.resume(with: result) }
    }

    private func cancelWaiter(id waiterID: Int) {
        let (continuation, task) = state.withLock { store -> (Continuation?, Task<Void, Never>?) in
            guard case .active(let key, let waiter) = store.slots.removeValue(forKey: waiterID) else {
                return (nil, nil)
            }
            var cancelTask: Task<Void, Never>?
            if let load = store.loads[key] {
                load.waiterIDs.removeAll { $0 == waiterID }
                if load.waiterIDs.isEmpty { store.loads.removeValue(forKey: key); cancelTask = load.task }
            }
            return (waiter.continuation, cancelTask)
        }
        continuation?.resume(throwing: CancellationError())
        task?.cancel()
    }
}

/// Coalesces concurrent cover loads off `@MainActor` and shares in-flight tasks with `prefetchCovers(_:)`.
nonisolated final class CoverLoads: Sendable {
    enum Outcome: Sendable { case image(UIImage), failed, cancelled }

    static let shared = CoverLoads()
    private let loads = CoalescedLoads<URL, UIImage>()

    private init() {}

    nonisolated static func memoryImage(for url: URL?) -> UIImage? {
        url.flatMap(ImagePipeline.shared.cachedCover(for:))
    }

    func load(_ url: URL, priority: Float = URLSessionTask.defaultPriority) async -> Outcome {
        if Task.isCancelled { return .cancelled }
        if let cached = ImagePipeline.shared.cachedCover(for: url) { return .image(cached) }
        do {
            return .image(try await loads.run(
                for: url, priority: priority,
                onPromote: { ImagePipeline.shared.promoteDownload(for: url, to: $0) }
            ) { currentPriority, _ in
                try await ImagePipeline.shared.loadCover(for: url, priority: currentPriority())
            })
        } catch is CancellationError { return .cancelled }
        catch { return .failed }
    }
}
