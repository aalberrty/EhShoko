import EhModels
import EhNetworking
import Foundation

/// Resolves gallery page indices to image URLs with focus-first scheduling, bounded concurrency,
/// preview-page coalescing, and MPV API support.
final class ReaderPageResolver {
    nonisolated enum Event: Sendable, Equatable {
        case resolved(PageImage)
        case failed(page: Int, error: AppError)
        case updated(page: Int)
    }

    nonisolated enum Status: Equatable {
        case unresolved
        case resolved
        case refetching
        case failed(AppError, waitingFor: Job?)
    }

    nonisolated enum Job: Hashable {
        case links(previewPage: Int)
        case mpvKeys
        case page(Int)
    }

    nonisolated enum Output: Sendable {
        case previewPage(PreviewPage)
        case mpvKeys(MPVKeys)
        case image(PageImage, skipServerIdentifier: String?)
    }

    struct Running {
        let id: Int
        let task: Task<Void, Never>
    }

    let pageCount: Int
    var onEvent: ((Event) -> Void)?

    let gid: String
    let galleryURL: URL?
    let client: EhClient
    let fetchPreviewPage: @MainActor (Int) async throws -> PreviewPage
    private let limit: Int

    var paging: PreviewPaging
    var links: [Int: URL] = [:]
    var images: [Int: PageImage] = [:]
    var statuses: [Int: Status] = [:]

    var mpvURL: URL?
    var mpvKeys: MPVKeys?
    var skipServerIdentifiers: [Int: String] = [:]

    private var needed: Set<Int> = []
    var eager: [Int] = []
    private var focus = 1
    private(set) var running: [Job: Running] = [:]
    private var lastJobID = 0
    private var isPumpScheduled = false

    init(
        gallery: Gallery, client: EhClient, previewConfig: PreviewConfig? = nil,
        maximumConcurrentRequests: Int = 4,
        previewPage: (@MainActor (Int) async throws -> PreviewPage)? = nil
    ) {
        gid = gallery.gid
        let galleryURL = gallery.galleryURL
        self.galleryURL = galleryURL
        pageCount = max(gallery.pageCount, 0)
        self.client = client
        fetchPreviewPage = previewPage ?? { number in
            guard let galleryURL else { throw AppError.notFound }
            return try await client.previewPage(galleryURL: galleryURL, pageNumber: number)
        }
        limit = max(maximumConcurrentRequests, 1)
        paging = PreviewPaging(config: previewConfig)
    }

    // MARK: Reading

    func state(of page: Int) -> ReaderPageState {
        switch status(of: page) {
        case .resolved: images[page].map { .image($0.imageURL) } ?? .pending
        case .failed: .failed
        case .unresolved, .refetching: .pending
        }
    }

    func image(of page: Int) -> PageImage? { images[page] }

    func failure(of page: Int) -> AppError? {
        if case .failed(let error, _) = status(of: page) { error } else { nil }
    }

    func status(of page: Int) -> Status { statuses[page] ?? .unresolved }

    // MARK: Start-up & demand

    func restore(previewConfig: PreviewConfig?, links: [Int: URL], images: [Int: PageImage]) {
        paging = PreviewPaging(config: previewConfig)
        for (page, link) in links where isValid(page) {
            if EhURL.isMPVURL(link) {
                mpvURL = mpvURL ?? link
            } else {
                self.links[page] = link
            }
        }
        for (page, image) in images where isValid(page) {
            self.images[page] = image
            statuses[page] = .resolved
        }
    }

    func need(_ pages: [Int]) {
        needed.formUnion(pages.filter(isValid))
        schedulePump()
    }

    func release(_ pages: [Int]) {
        for page in pages where needed.remove(page) != nil {
            if status(of: page) != .refetching, !eager.contains(page) {
                cancel(.page(page))
            }
        }
        cancelUnwantedSharedJobs()
        schedulePump()
    }

    func setFocus(_ page: Int) {
        guard page != focus else { return }
        focus = page
        schedulePump()
    }

    // MARK: Commands

    func retry(_ page: Int) {
        guard isValid(page), case .failed = status(of: page) else { return }
        statuses[page] = images[page] == nil ? .unresolved : .refetching
        requestNow(page)
    }

    func refetch(_ page: Int) {
        guard isValid(page) else { return }
        switch status(of: page) {
        case .refetching:
            return
        case .unresolved:
            schedulePump()
        case .resolved, .failed:
            statuses[page] = images[page] == nil ? .unresolved : .refetching
            requestNow(page)
        }
    }

    func resolveAgain(_ page: Int) {
        guard isValid(page) else { return }
        cancel(.page(page))
        images[page] = nil
        statuses[page] = .unresolved
        requestNow(page)
    }

    func retryAllFailed() {
        for (page, status) in statuses {
            guard case .failed = status else { continue }
            statuses[page] = images[page] == nil ? .unresolved : .refetching
            onEvent?(.updated(page: page))
        }
        schedulePump()
    }

    func reset() {
        cancelAll()
        links = [:]
        images = [:]
        statuses = [:]
        mpvURL = nil
        mpvKeys = nil
        skipServerIdentifiers = [:]
        eager = []
        schedulePump()
    }

    func stop() {
        cancelAll()
        needed = []
        eager = []
    }

    // MARK: Scheduling

    private func isValid(_ page: Int) -> Bool { page >= 1 && page <= pageCount }

    private func requestNow(_ page: Int) {
        onEvent?(.updated(page: page))
        schedulePump()
    }

    func schedulePump() {
        guard !isPumpScheduled else { return }
        isPumpScheduled = true
        Task { [weak self] in
            guard let self, self.isPumpScheduled else { return }
            self.pump()
        }
    }

    private func pump() {
        isPumpScheduled = false
        let focusJob = needed.contains(focus) ? nextJob(for: focus) : nil
        if let focusJob, running[focusJob] == nil {
            if running.count >= limit { preempt() }
            if running.count < limit { start(focusJob) }
        }
        let slotsForOthers = focusJob == nil ? limit : limit - 1
        var nonFocusRunning = running.count - (focusJob.flatMap { running[$0] } != nil ? 1 : 0)
        guard nonFocusRunning < slotsForOthers else { return }
        for page in candidates() where page != focus {
            guard let job = nextJob(for: page), running[job] == nil else { continue }
            start(job)
            nonFocusRunning += 1
            if nonFocusRunning >= slotsForOthers { return }
        }
    }

    private func candidates() -> [Int] {
        let focus = focus
        let ordered = needed.sorted { lhs, rhs in
            let left = abs(lhs - focus), right = abs(rhs - focus)
            return left == right ? lhs > rhs : left < right
        }
        return ordered + eager.filter { !needed.contains($0) }
    }

    private func nextJob(for page: Int) -> Job? {
        switch status(of: page) {
        case .resolved, .failed:
            return nil
        case .unresolved, .refetching:
            if mpvKeys != nil { return .page(page) }
            if mpvURL != nil { return .mpvKeys }
            if links[page] != nil { return .page(page) }
            return .links(previewPage: paging.previewPage(for: page))
        }
    }

    func pages(waitingFor job: Job) -> [Int] {
        candidates().filter { nextJob(for: $0) == job }
    }

    private func start(_ job: Job) {
        lastJobID += 1
        let id = lastJobID
        let work = work(for: job)
        let task = Task { [weak self] in
            let result: Result<Output, any Error>
            do {
                result = .success(try await work())
            } catch {
                result = .failure(error)
            }
            self?.finish(job, id: id, result: result)
        }
        running[job] = Running(id: id, task: task)
    }

    private func finish(_ job: Job, id: Int, result: Result<Output, any Error>) {
        guard running[job]?.id == id else { return }
        running[job] = nil
        handle(result, of: job)
        pump()
    }

    private func cancel(_ job: Job) { running.removeValue(forKey: job)?.task.cancel() }

    private func cancelAll() {
        for entry in running.values { entry.task.cancel() }
        running = [:]
    }

    private func preempt() {
        let focus = focus
        let pages = running.keys.compactMap { job -> Int? in
            guard case .page(let page) = job, page != focus, status(of: page) != .refetching else { return nil }
            return page
        }
        guard let farthest = pages.max(by: { abs($0 - focus) < abs($1 - focus) }) else { return }
        cancel(.page(farthest))
    }

    private func cancelUnwantedSharedJobs() {
        var sharedJobs: [Job] = []
        for job in running.keys {
            if case .page = job { continue }
            sharedJobs.append(job)
        }
        guard !sharedJobs.isEmpty else { return }
        var wanted = Set<Job>()
        for page in needed {
            if let job = nextJob(for: page) { wanted.insert(job) }
        }
        for page in eager {
            if let job = nextJob(for: page) { wanted.insert(job) }
        }
        for job in sharedJobs where !wanted.contains(job) {
            cancel(job)
        }
    }
}

// MARK: - Requests & results

extension ReaderPageResolver {
    typealias Work = @Sendable () async throws -> Output

    func work(for job: Job) -> Work {
        let client = client
        switch job {
        case .links(let previewPage):
            let fetchPreviewPage = fetchPreviewPage
            return { .previewPage(try await fetchPreviewPage(previewPage)) }
        case .mpvKeys:
            let mpvURL = mpvURL
            return {
                guard let mpvURL else { throw AppError.notFound }
                return .mpvKeys(try await client.mpvKeys(mpvURL: mpvURL))
            }
        case .page(let page):
            return imageWork(for: page)
        }
    }

    private func imageWork(for page: Int) -> Work {
        let client = client
        let isRefetch = status(of: page) == .refetching
        if let keys = mpvKeys {
            guard let imageKey = keys.imageKeys[page] else { return { throw AppError.notFound } }
            let gid = gid
            let mpvURL = mpvURL
            let identifier = isRefetch ? skipServerIdentifiers[page] : nil
            return {
                let result = try await client.mpvPageImage(
                    gid: gid, index: page, mpvKey: keys.mpvKey, imageKey: imageKey, mpvURL: mpvURL,
                    skipServerIdentifier: identifier
                )
                return .image(result.image, skipServerIdentifier: result.skipServerIdentifier)
            }
        }
        guard let link = links[page] else { return { throw AppError.notFound } }
        if isRefetch, let storedImageURL = images[page]?.imageURL {
            return {
                let image = try await client.refetchPageImage(
                    index: page, pageLink: link, storedImageURL: storedImageURL
                )
                return .image(image, skipServerIdentifier: nil)
            }
        }
        return { .image(try await client.pageImage(pageLink: link, index: page), skipServerIdentifier: nil) }
    }

    func handle(_ result: Result<Output, any Error>, of job: Job) {
        switch result {
        case .success(.previewPage(let listed)):
            if case .links(let previewPage) = job {
                previewPageDidLoad(listed, previewPage: previewPage)
            }
        case .success(.mpvKeys(let keys)):
            mpvKeysDidLoad(keys)
        case .success(.image(let image, let identifier)):
            imageDidLoad(image, skipServerIdentifier: identifier)
        case .failure(let error):
            if let error = error as? AppError {
                fail(job, with: error)
            } else if !(error is CancellationError) {
                // Transition unexpected errors to `.failed(.unknown)` so `pump()` never spins retrying them.
                fail(job, with: .unknown)
            }
        }
    }

    func adopt(_ listed: PreviewPage, previewPage: Int) {
        // Skip when our own `.links` job is in flight; `finish` will process the same `PreviewPage`.
        guard running[.links(previewPage: previewPage)] == nil else { return }
        take(listed, previewPage: previewPage)
        schedulePump()
    }

    @discardableResult
    private func take(_ listed: PreviewPage, previewPage: Int) -> Bool? {
        let job = Job.links(previewPage: previewPage)
        let found = listed.pageURLs
        // Fast-path skips sorting all 40 keys on standard non-MPV preview pages.
        if found.values.contains(where: EhURL.isMPVURL),
           let mpvLink = found.keys.sorted().lazy.compactMap({ found[$0] }).first(where: { EhURL.isMPVURL($0) }) {
            mpvURL = mpvLink
            recoverPages(failedBy: job)
            return nil
        }
        let learned = paging.learn(listed: listed.indices, onPreviewPage: previewPage, pageCount: pageCount)
        links.merge(found) { _, new in new }
        recoverPages(failedBy: job)
        return learned
    }

    private func previewPageDidLoad(_ listed: PreviewPage, previewPage: Int) {
        let job = Job.links(previewPage: previewPage)
        let waiting = pages(waitingFor: job)
        guard let learned = take(listed, previewPage: previewPage) else { return }
        for page in waiting where links[page] == nil {
            if !learned || paging.previewPage(for: page) == previewPage {
                setFailed(page, .notFound, waitingFor: job)
            }
        }
    }

    private func mpvKeysDidLoad(_ keys: MPVKeys) {
        guard keys.imageKeys.count == pageCount else {
            fail(.mpvKeys, with: .notFound)
            return
        }
        mpvKeys = keys
        eager = Array(1...min(3, max(pageCount, 1)))
        recoverPages(failedBy: .mpvKeys)
    }

    private func imageDidLoad(_ image: PageImage, skipServerIdentifier: String?) {
        var image = image
        if image.originalImageURL == nil {
            image.originalImageURL = images[image.index]?.originalImageURL
        }
        images[image.index] = image
        statuses[image.index] = .resolved
        if let skipServerIdentifier {
            skipServerIdentifiers[image.index] = skipServerIdentifier
        }
        eager.removeAll { $0 == image.index }
        onEvent?(.resolved(image))
    }

    private func fail(_ job: Job, with error: AppError) {
        switch job {
        case .page(let page):
            eager.removeAll { $0 == page }
            setFailed(page, error, waitingFor: nil)
        case .links, .mpvKeys:
            for page in pages(waitingFor: job) {
                setFailed(page, error, waitingFor: job)
            }
        }
    }

    private func setFailed(_ page: Int, _ error: AppError, waitingFor job: Job?) {
        statuses[page] = .failed(error, waitingFor: job)
        onEvent?(.failed(page: page, error: error))
    }

    private func recoverPages(failedBy job: Job) {
        for (page, status) in statuses {
            guard case .failed(_, let failedJob) = status, failedJob == job else { continue }
            statuses[page] = images[page] == nil ? .unresolved : .refetching
            onEvent?(.updated(page: page))
        }
    }
}
