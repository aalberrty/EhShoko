import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation
import Observation
import Synchronization

// MARK: - Preview thumbnails

/// One page's preview ready to draw: standalone image or sprite-sheet tile.
public nonisolated struct PreviewThumbnail: Identifiable, Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        case image(URL)
        case sprite(sheetURL: URL, x: Int, width: Int, height: Int)
    }

    public let index: Int
    public let source: Source

    public var id: Int { index }

    public init(index: Int, url: URL) {
        self.index = index
        if let combined = CombinedPreviewURL.parse(url) {
            source = .sprite(
                sheetURL: combined.plainURL, x: combined.offset, width: combined.width, height: combined.height
            )
        } else {
            source = .image(url)
        }
    }

    public static func sorted(_ urls: [Int: URL]) -> [PreviewThumbnail] {
        urls.sorted { $0.key < $1.key }.map { PreviewThumbnail(index: $0.key, url: $0.value) }
    }
}

// MARK: - Previews grid model

/// Previews grid loading preview pages on demand for visible cells and caching results to SQLite.
@Observable
public final class PreviewsModel {
    public let gallery: Gallery
    public let pageCount: Int

    public private(set) var thumbnails: [Int: PreviewThumbnail] = [:]
    public private(set) var retryCount = 0
    public var readerDestination: DetailDestination?

    private var failedPages: Set<Int> = []
    private var fetchedPages: Set<Int> = []
    private var paging: PreviewPaging
    @ObservationIgnored private var isReady = false
    @ObservationIgnored private var loadingPages: Set<Int> = []
    @ObservationIgnored private var visibleIndices: Set<Int> = []
    @ObservationIgnored private let tasks = ModelTasks()

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.database) private var database

    public init(gallery: Gallery, pageCount: Int, config: PreviewConfig?, previewURLs: [Int: URL]) {
        self.gallery = gallery
        self.pageCount = pageCount
        paging = PreviewPaging(config: config)
        thumbnails = previewURLs.reduce(into: [:]) { $0[$1.key] = PreviewThumbnail(index: $1.key, url: $1.value) }
    }

    public func preview(at index: Int) -> PreviewThumbnail? {
        thumbnails[index]
    }

    public func hasFailed(at index: Int) -> Bool {
        guard thumbnails[index] == nil else { return false }
        let page = page(of: index)
        return failedPages.contains(page) || fetchedPages.contains(page)
    }

    public func load() async {
        guard !isReady else { return }
        let stored = (try? await database.previewURLs(gid: gallery.gid)) ?? [:]
        var merged = thumbnails
        for (index, url) in stored where merged[index] == nil {
            merged[index] = PreviewThumbnail(index: index, url: url)
        }
        if merged != thumbnails {
            thumbnails = merged
        }
        isReady = true
        for index in visibleIndices.sorted() {
            loadPageIfNeeded(for: index)
        }
    }

    public func thumbnailAppeared(_ index: Int) {
        visibleIndices.insert(index)
        loadPageIfNeeded(for: index)
    }

    public func thumbnailDisappeared(_ index: Int) {
        visibleIndices.remove(index)
        let page = page(of: index)
        guard loadingPages.contains(page),
              !visibleIndices.contains(where: { self.page(of: $0) == page })
        else { return }
        loadingPages.remove(page)
        tasks.cancel(Self.taskKey(page))
    }

    public func select(_ index: Int) {
        if hasFailed(at: index) {
            let page = page(of: index)
            failedPages.remove(page)
            fetchedPages.remove(page)
            retryCount += 1
            loadPageIfNeeded(for: index)
        } else {
            openReader(at: index)
        }
    }

    private func openReader(at index: Int) {
        Task { [database, gid = gallery.gid] in
            try? await database.updateReadingProgress(gid: gid, progress: index)
        }
        readerDestination = .reader(page: index)
    }

    private func page(of index: Int) -> Int {
        paging.previewPage(for: index)
    }

    private func loadPageIfNeeded(for index: Int) {
        let page = page(of: index)
        guard isReady, thumbnails[index] == nil, !loadingPages.contains(page),
              !failedPages.contains(page), !fetchedPages.contains(page),
              let galleryURL = gallery.galleryURL
        else { return }
        loadingPages.insert(page)
        tasks.run(Self.taskKey(page)) { [weak self, client] in
            let outcome = await Outcome.of { try await client.previewPage(galleryURL: galleryURL, pageNumber: page) }
            self?.finishPage(page, outcome)
        }
    }

    private func finishPage(_ page: Int, _ outcome: Outcome<PreviewPage>) {
        switch outcome {
        case .cancelled:
            return
        case .failure:
            loadingPages.remove(page)
            failedPages.insert(page)
        case .success(let listed) where listed.previewURLs.isEmpty:
            loadingPages.remove(page)
            failedPages.insert(page)
        case .success(let listed):
            loadingPages.remove(page)
            fetchedPages.insert(page)
            merge(listed)
            guard paging.learn(listed: listed.indices, onPreviewPage: page, pageCount: pageCount) else { return }
            for index in visibleIndices.sorted() {
                loadPageIfNeeded(for: index)
            }
        }
    }

    private func merge(_ listed: PreviewPage) {
        var merged = thumbnails
        for (index, url) in listed.previewURLs where merged[index] == nil {
            merged[index] = PreviewThumbnail(index: index, url: url)
        }
        if merged != thumbnails {
            thumbnails = merged
        }
        let pages = GalleryPage.pages(gid: gallery.gid, listedOn: listed)
        Task { [database] in try? await database.upsertPages(pages) }
    }

    private static func taskKey(_ page: Int) -> String { "page\(page)" }
}

// MARK: - Concurrent LRU cache for sprite sheets

/// Bounded LRU cache with per-key single-flight deduplication executed outside the global lock,
/// so distinct sprite sheets decode concurrently across cores while identical keys decode once.
public nonisolated final class RecentValueCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    // Synchronized exclusively by `condition`.
    private final class InFlight: @unchecked Sendable {
        let condition = NSCondition()
        var finished = false
        var result: Value?
    }

    private struct State {
        var values: [Key: Value] = [:]
        var order: [Key] = []
        var inFlight: [Key: InFlight] = [:]
        var generation = 0
    }

    private enum Lookup {
        case hit(Value)
        case wait(InFlight)
        case compute(InFlight, generation: Int)
    }

    private let capacity: Int
    private let state = Mutex(State())

    public init(capacity: Int) {
        self.capacity = max(capacity, 1)
    }

    public func value(for key: Key, make: () -> Value?) -> Value? {
        let lookup: Lookup = state.withLock { state in
            if let value = state.values[key] {
                state.order.removeAll { $0 == key }
                state.order.append(key)
                return .hit(value)
            }
            if let flight = state.inFlight[key] {
                return .wait(flight)
            }
            let flight = InFlight()
            state.inFlight[key] = flight
            return .compute(flight, generation: state.generation)
        }
        switch lookup {
        case .hit(let value):
            return value
        case .wait(let flight):
            flight.condition.lock()
            while !flight.finished { flight.condition.wait() }
            let value = flight.result
            flight.condition.unlock()
            return value
        case .compute(let flight, let generation):
            let value = make()
            state.withLock { state in
                if state.inFlight[key] === flight {
                    state.inFlight[key] = nil
                }
                guard let value, state.generation == generation else { return }
                state.values[key] = value
                state.order.removeAll { $0 == key }
                state.order.append(key)
                if state.order.count > capacity {
                    state.values[state.order.removeFirst()] = nil
                }
            }
            flight.condition.lock()
            flight.result = value
            flight.finished = true
            flight.condition.broadcast()
            flight.condition.unlock()
            return value
        }
    }

    public func removeAll() {
        state.withLock { state in
            state.values.removeAll()
            state.order.removeAll()
            state.inFlight.removeAll()
            state.generation &+= 1
        }
    }
}
