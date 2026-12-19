import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation

// MARK: - Batched SQLite writer

/// Batches reader page metadata and debounces reading-progress writes through a serialized queue.
final class ReaderPageWriter {
    static let pageDelay: Duration = .milliseconds(500)
    static let progressDelay: Duration = .milliseconds(500)

    private let gid: String
    private let database: AppDatabase
    private let clock: any Clock<Duration>
    private let logger: AppLogger

    private var pendingPages: [Int: GalleryPage] = [:]
    private var pageTimer: Task<Void, Never>?
    private var pendingProgress: Int?
    private var progressTimer: Task<Void, Never>?
    private var lastWrite: Task<Void, Never>?
    private(set) var writeCount = 0

    init(gid: String, database: AppDatabase, clock: any Clock<Duration>, logger: AppLogger) {
        self.gid = gid
        self.database = database
        self.clock = clock
        self.logger = logger
    }

    func add(_ page: GalleryPage) {
        pendingPages[page.index] = pendingPages[page.index].map { $0.merging(page) } ?? page
        guard pageTimer == nil else { return }
        pageTimer = Task { [weak self, clock] in
            do {
                try await clock.sleep(for: Self.pageDelay)
            } catch {
                return
            }
            self?.flushPages()
        }
    }

    func setProgress(_ progress: Int) {
        pendingProgress = progress
        progressTimer?.cancel()
        progressTimer = Task { [weak self, clock] in
            do {
                try await clock.sleep(for: Self.progressDelay)
            } catch {
                return
            }
            self?.flushProgress()
        }
    }

    func flush() {
        flushPages()
        flushProgress()
    }

    func deletePages() {
        pageTimer?.cancel()
        pageTimer = nil
        pendingPages = [:]
        enqueue { [gid, database] in try await database.deletePages(gid: gid) }
    }

    func waitUntilWritten() async {
        while let write = lastWrite {
            await write.value
            if lastWrite == write { return }
        }
    }

    private func flushPages() {
        pageTimer?.cancel()
        pageTimer = nil
        guard !pendingPages.isEmpty else { return }
        let pages = pendingPages.values.sorted { $0.index < $1.index }
        pendingPages = [:]
        enqueue { [database] in try await database.upsertPages(pages) }
    }

    private func flushProgress() {
        progressTimer?.cancel()
        progressTimer = nil
        guard let progress = pendingProgress else { return }
        pendingProgress = nil
        enqueue { [gid, database] in try await database.updateReadingProgress(gid: gid, progress: progress) }
    }

    private func enqueue(_ write: @escaping @Sendable () async throws -> Void) {
        let previous = lastWrite
        let logger = logger
        writeCount += 1
        lastWrite = Task {
            await previous?.value
            do {
                try await write()
            } catch {
                logger.error("Saving reader state failed: \(error)", category: "Reader")
            }
        }
    }
}

nonisolated private extension GalleryPage {
    func merging(_ newer: GalleryPage) -> GalleryPage {
        var page = self
        page.pageURL = newer.pageURL ?? pageURL
        page.imageURL = newer.imageURL ?? imageURL
        page.originalImageURL = newer.originalImageURL ?? originalImageURL
        page.previewURL = newer.previewURL ?? previewURL
        page.imageWidth = newer.imageWidth ?? imageWidth
        page.imageHeight = newer.imageHeight ?? imageHeight
        return page
    }
}

// MARK: - Shared preview-page loader

/// Coalesces preview-page fetches shared between the page resolver and the slider preview strip.
final class ReaderPreviewLoader {
    var onLoad: ((_ listed: PreviewPage, _ previewPage: Int) -> Void)?

    private struct Fetch {
        let id: Int
        let task: Task<PreviewPage, any Error>
        var waiters = 0
        var isForStrip = false
    }

    private let galleryURL: URL?
    private let client: EhClient
    private var fetches: [Int: Fetch] = [:]
    private var lastFetchID = 0
    private var loaded: Set<Int> = []
    private var failed: Set<Int> = []

    init(galleryURL: URL?, client: EhClient) {
        self.galleryURL = galleryURL
        self.client = client
    }

    func page(_ number: Int) async throws -> PreviewPage {
        guard let fetch = fetch(number) else { throw AppError.notFound }
        fetches[number]?.waiters += 1
        let id = fetch.id
        return try await withTaskCancellationHandler {
            try await fetch.task.value
        } onCancel: {
            Task { @MainActor [weak self] in self?.leave(number, fetch: id) }
        }
    }

    func load(previewPage number: Int) {
        guard !loaded.contains(number), !failed.contains(number), fetch(number) != nil else { return }
        fetches[number]?.isForStrip = true
    }

    func retryFailed() { failed = [] }

    func stop() {
        for fetch in fetches.values { fetch.task.cancel() }
        fetches = [:]
    }

    func reset() {
        stop()
        loaded = []
        failed = []
    }

    private func fetch(_ number: Int) -> Fetch? {
        if let fetch = fetches[number] { return fetch }
        guard let galleryURL else { return nil }
        lastFetchID += 1
        let id = lastFetchID
        let task = Task { [weak self, client] in
            do {
                let listed = try await client.previewPage(galleryURL: galleryURL, pageNumber: number)
                self?.finish(number, fetch: id, listed: listed)
                return listed
            } catch {
                self?.finish(number, fetch: id, listed: nil)
                throw error
            }
        }
        let fetch = Fetch(id: id, task: task)
        fetches[number] = fetch
        return fetch
    }

    private func finish(_ number: Int, fetch id: Int, listed: PreviewPage?) {
        guard fetches[number]?.id == id else { return }
        fetches[number] = nil
        guard let listed, !listed.isEmpty else {
            failed.insert(number)
            return
        }
        failed.remove(number)
        loaded.insert(number)
        onLoad?(listed, number)
    }

    private func leave(_ number: Int, fetch id: Int) {
        guard var fetch = fetches[number], fetch.id == id else { return }
        fetch.waiters -= 1
        if fetch.waiters <= 0, !fetch.isForStrip {
            fetch.task.cancel()
            fetches[number] = nil
        } else {
            fetches[number] = fetch
        }
    }
}

// MARK: - Temporary share file

nonisolated enum ReaderShareFile {
    @concurrent
    static func write(_ data: Data, gid: String, page: Int) async throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "ReaderShare/\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "\(gid)-\(page).\(fileExtension(for: data))"
        let url = directory.appending(path: name, directoryHint: .notDirectory)
        try data.write(to: url, options: .atomic)
        return url
    }

    @concurrent
    static func remove(_ file: URL) async {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    static func fileExtension(for data: Data) -> String {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if bytes.starts(with: [0x47, 0x49, 0x46, 0x38]) { return "gif" }
        if bytes.count >= 12, bytes.starts(with: [0x52, 0x49, 0x46, 0x46]),
           Array(bytes[8..<12]) == [0x57, 0x45, 0x42, 0x50]
        {
            return "webp"
        }
        return "jpg"
    }
}
