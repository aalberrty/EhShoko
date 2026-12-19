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

    /// Compatibility facades for harnesses (`ImagePipeline.cache.*`, `ImagePipeline.downloader.*`).
    static let cache = CacheFacade(pipeline: .shared)
    static let downloader = DownloaderFacade(pipeline: .shared)

    private final class SheetLoad: @unchecked Sendable {
        var task: Task<CGImage, any Error>?
        var waiters = 0
        var finished = 0
        var cancelled = 0
    }

    private let coverCache = NSCache<NSURL, UIImage>()
    private let imageCache = NSCache<NSString, UIImage>()
    private let diskCache = DiskImageCache()
    private let session = ImageDownloadSession()
    private let decodeLimiter = ConcurrencyLimiter(limit: 3)
    private let sheetLoads = Mutex<[URL: SheetLoad]>([:])
    private let backgroundObserver = Mutex(false)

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

    func clearMemory() {
        coverCache.removeAllObjects()
        imageCache.removeAllObjects()
    }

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
        let image = try await decodeWithRetry(url: url, priority: URLSessionTask.defaultPriority, progress: progress) {
            ImageDecoder.decode($0, target: target, displayScale: displayScale)
        }
        if keepsInMemory {
            let key = memoryKey(url, variant: target.identifier)
            imageCache.setObject(image, forKey: key, cost: image.estimatedMemoryCost)
        }
        return image
    }

    // MARK: Covers & Prefetching

    func cachedCover(for url: URL) -> UIImage? { coverCache.object(forKey: url as NSURL) }

    @concurrent
    func loadCover(for url: URL, priority: Float = URLSessionTask.defaultPriority) async throws -> UIImage {
        if let cached = cachedCover(for: url) { return cached }
        let image = try await decodeWithRetry(url: url, priority: priority, progress: nil) {
            DownsampleProcessor.cover.decode($0, displayScale: 1)
        }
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
        let image = try await decodeWithRetry(url: url, priority: URLSessionTask.defaultPriority, progress: nil) {
            downsample.decode($0, displayScale: displayScale)
        }
        let key = memoryKey(url, variant: downsample.identifier)
        imageCache.setObject(image, forKey: key, cost: image.estimatedMemoryCost)
        return image
    }

    func cachedSprite(sheetURL: URL, rect: CGRect) -> UIImage? {
        imageCache.object(forKey: spriteKey(sheetURL: sheetURL, rect: rect.integral))
    }

    /// Coalesces concurrent tiles of one sheet into one download + decode, stores opaque crops in
    /// `NSCache`, and drops the full sheet immediately (0 MB retained outside `NSCache`).
    @concurrent
    func loadSprite(sheetURL: URL, rect: CGRect, displayScale: CGFloat = 1) async throws -> UIImage {
        let cropRect = rect.integral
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
        let key = url.absoluteString
        if diskCache.isCached(forKey: key) {
            await diskCache.waitForStore(forKey: key)
            return ImageDecoder.pixelSize(ofFileAt: diskCache.fileURL(forKey: key))
        }
        let data = try await downloadAndStore(url, priority: Self.prefetchPriority, progress: nil)
        await diskCache.waitForStore(forKey: key)
        return ImageDecoder.pixelSize(of: data)
    }

    @concurrent
    func originalData(for url: URL) async throws -> Data {
        if url.isFileURL { return try Data(contentsOf: url) }
        if let data = await storedOriginalData(for: url) { return data }
        return try await downloadAndStore(url, priority: URLSessionTask.defaultPriority, progress: nil)
    }

    @concurrent
    func storedOriginalData(for url: URL) async -> Data? {
        if url.isFileURL { return try? Data(contentsOf: url, options: .mappedIfSafe) }
        return diskCache.read(forKey: url.absoluteString)
    }

    @concurrent func cachedData(for url: URL) async -> Data? { await storedOriginalData(for: url) }

    func storeData(_ data: Data, for url: URL) {
        guard !url.isFileURL else { return }
        diskCache.store(data, forKey: url.absoluteString)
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
    static func storedOriginalData(for url: URL) async -> Data? {
        await shared.storedOriginalData(for: url)
    }

    // MARK: Internals

    fileprivate func currentSessionConfiguration() -> URLSessionConfiguration { session.currentConfiguration() }
    fileprivate func applySessionConfiguration(_ config: URLSessionConfiguration) { session.applyConfiguration(config) }

    private func applyMemoryLimits(_ totalBytes: Int) {
        let clamped = max(totalBytes, 0)
        let coverLimit = min(clamped / 4, 64 * 1024 * 1024)
        coverCache.totalCostLimit = coverLimit
        imageCache.totalCostLimit = max(clamped - coverLimit, 0)
    }

    private func installBackgroundEvictionIfNeeded() {
        let shouldInstall = backgroundObserver.withLock { installed -> Bool in
            guard !installed else { return false }
            installed = true
            return true
        }
        guard shouldInstall else { return }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            Task.detached(priority: .utility) { await self.diskCache.evictIfNeeded() }
        }
    }

    private func memoryKey(_ url: URL, variant: String) -> NSString { "\(url.absoluteString)@\(variant)" as NSString }

    private func spriteKey(sheetURL: URL, rect: CGRect) -> NSString {
        "\(sheetURL.absoluteString)@s(\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height)))"
            as NSString
    }

    @concurrent
    private func downloadAndStore(
        _ url: URL, priority: Float, progress: (@MainActor @Sendable (ImageLoadProgress) -> Void)?
    ) async throws -> Data {
        let data = try await session.download(url, priority: priority, progress: progress)
        diskCache.store(data, forKey: url.absoluteString)
        return data
    }

    @concurrent
    private func decodeWithRetry<T: Sendable>(
        url: URL, priority: Float, progress: (@MainActor @Sendable (ImageLoadProgress) -> Void)?,
        work: @Sendable (Data) -> T?
    ) async throws -> T {
        let key = url.absoluteString
        let isRemote = !url.isFileURL
        var downloaded: Data?
        if isRemote, !diskCache.isCached(forKey: key) {
            downloaded = try await downloadAndStore(url, priority: priority, progress: progress)
        }
        var result = try await decodeSlot(data: downloaded, url: url, work: work)
        if result == nil, isRemote, downloaded == nil {
            diskCache.remove(forKey: key)
            let fresh = try await downloadAndStore(url, priority: priority, progress: progress)
            result = try await decodeSlot(data: fresh, url: url, work: work)
        }
        guard let value = result else {
            if isRemote { diskCache.remove(forKey: key) }
            throw ImagePipelineError.undecodable
        }
        return value
    }

    @concurrent
    private func decodeSlot<T: Sendable>(data: Data?, url: URL, work: @Sendable (Data) -> T?) async throws -> T? {
        try await decodeLimiter.acquire()
        var output: T?
        let bytes = data ?? (url.isFileURL
            ? (try? Data(contentsOf: url, options: .mappedIfSafe))
            : diskCache.read(forKey: url.absoluteString))
        if !Task.isCancelled, let bytes { output = work(bytes) }
        await decodeLimiter.release()
        try Task.checkCancellation()
        return output
    }

    @concurrent
    private func acquireDecodedSheet(for sheetURL: URL) async throws -> CGImage {
        let load = sheetLoads.withLock { map -> SheetLoad in
            if let existing = map[sheetURL] { existing.waiters += 1; return existing }
            let created = SheetLoad()
            created.waiters = 1
            created.task = Task { [self] in
                try await self.decodeWithRetry(url: sheetURL, priority: URLSessionTask.defaultPriority, progress: nil) {
                    ImageDecoding.source(from: $0)
                        .flatMap(ImageDecoding.fullImage(from:))
                        .flatMap { ImageDecoding.render($0) }
                }
            }
            map[sheetURL] = created
            return created
        }
        defer {
            sheetLoads.withLock { map in
                load.finished += 1
                if map[sheetURL] === load, load.finished >= load.waiters { map[sheetURL] = nil }
            }
        }
        guard let task = load.task else { throw ImagePipelineError.undecodable }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            let taskToCancel = sheetLoads.withLock { map -> Task<CGImage, any Error>? in
                guard map[sheetURL] === load else { return nil }
                load.cancelled += 1
                guard load.cancelled >= load.waiters else { return nil }
                map[sheetURL] = nil
                return load.task
            }
            taskToCancel?.cancel()
        }
    }
}

// MARK: - Facades & CoverLoads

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
            Task.detached(priority: .utility) {
                await pipeline.clearDisk()
                completion?()
            }
        }
    }

    nonisolated final class DownloaderFacade: Sendable {
        let pipeline: ImagePipeline
        init(pipeline: ImagePipeline) { self.pipeline = pipeline }
        var sessionConfiguration: URLSessionConfiguration {
            get { pipeline.currentSessionConfiguration() }
            set { pipeline.applySessionConfiguration(newValue) }
        }
    }
}

/// Coalesces concurrent cover loads and shares exact in-flight tasks with `prefetchCovers(_:)`.
@MainActor
final class CoverLoads {
    enum Outcome {
        case image(UIImage)
        case failed
        case cancelled
    }

    static let shared = CoverLoads()

    private final class Load {
        var task: Task<UIImage?, Never>?
        var waiters = 0
        var cancelled = 0
    }

    private var loads: [URL: Load] = [:]

    private init() {}

    nonisolated static func memoryImage(for url: URL?) -> UIImage? {
        url.flatMap(ImagePipeline.shared.cachedCover(for:))
    }

    func load(_ url: URL, priority: Float = URLSessionTask.defaultPriority) async -> Outcome {
        if let cached = ImagePipeline.shared.cachedCover(for: url) { return .image(cached) }
        let load: Load
        if let existing = loads[url] {
            load = existing
            if priority > ImagePipeline.prefetchPriority {
                ImagePipeline.shared.promoteDownload(for: url, to: priority)
            }
        } else {
            load = start(url, priority: priority)
        }
        load.waiters += 1
        let image = await withTaskCancellationHandler {
            await load.task?.value
        } onCancel: {
            Task { @MainActor in self.waiterCancelled(url, load) }
        }
        if Task.isCancelled { return .cancelled }
        return image.map(Outcome.image) ?? .failed
    }

    private func start(_ url: URL, priority: Float) -> Load {
        let load = Load()
        loads[url] = load
        load.task = Task {
            let image = try? await ImagePipeline.shared.loadCover(for: url, priority: priority)
            if loads[url] === load { loads[url] = nil }
            return image
        }
        return load
    }

    private func waiterCancelled(_ url: URL, _ load: Load) {
        guard loads[url] === load else { return }
        load.cancelled += 1
        guard load.cancelled >= load.waiters else { return }
        loads[url] = nil
        load.task?.cancel()
    }
}
