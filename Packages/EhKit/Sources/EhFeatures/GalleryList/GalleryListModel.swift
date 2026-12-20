import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation
import Observation

/// Paginated gallery list backed by one `GalleryListSource`.
@Observable
public final class GalleryListModel {
    public enum FooterPhase: Equatable, Sendable {
        case idle
        case loading
        case failed
        case end
    }

    public private(set) var source: GalleryListSource
    public internal(set) var entries: [GalleryEntry] = [] {
        didSet {
            if !suppressesFilterRebuild, !titleFilter.isEmpty {
                filteredEntries = GalleryListPaging.filtered(entries, byTitle: titleFilter)
            }
        }
    }
    private var filteredEntries: [GalleryEntry] = []
    public var titleFilter = "" {
        didSet {
            guard titleFilter != oldValue else { return }
            filteredEntries = titleFilter.isEmpty ? [] : GalleryListPaging.filtered(entries, byTitle: titleFilter)
        }
    }
    public internal(set) var pageStarts: [PageStart] = []
    public private(set) var pageNumber = PageNumber()
    public private(set) var loadingState: LoadingState = .idle
    public private(set) var footerState: LoadingState = .idle
    public private(set) var needsLogin = false
    public private(set) var favoritesSortOrder: FavoritesSortOrder?
    private(set) var loadRequest = 0
    public private(set) var paginationTrigger = PaginationTrigger(pagesLoaded: 0, retries: 0)
    private(set) var nextRequest: PageRequest?

    @ObservationIgnored private var firstRequest: PageRequest = .first
    @ObservationIgnored private var needsLoad = true
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var entryIDs = Set<String>()
    @ObservationIgnored private var droppedFavoriteIDs = Set<String>()
    @ObservationIgnored private var suppressesFilterRebuild = false
    @ObservationIgnored private let tasks = ModelTasks()
    @ObservationIgnored private var firstPageLoad: Task<Void, Never>?
    @ObservationIgnored private var nextPageLoad: Task<Void, Never>?
    @ObservationIgnored var loadedSite: GalleryHost?

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.filterStore) var filterStore
    @ObservationIgnored @Dependency(\.cookieStore) var cookieStore
    @ObservationIgnored @Dependency(\.userStore) private var userStore
    @ObservationIgnored @Dependency(\.database) var database
    @ObservationIgnored @Dependency(\.settings) var settings

    public init(source: GalleryListSource) {
        self.source = source
    }

    // MARK: Derived state

    /// Computed directly from `entries` when unfiltered to avoid a second observable mutation and copy.
    public var visibleEntries: [GalleryEntry] {
        titleFilter.isEmpty ? entries : filteredEntries
    }

    public var footerPhase: FooterPhase {
        switch footerState {
        case .loading: .loading
        case .failed: .failed
        case .idle: hasNextPage ? .idle : .end
        }
    }

    public var loadTrigger: LoadTrigger {
        LoadTrigger(list: ObjectIdentifier(self), request: loadRequest, site: siteInUse)
    }

    public var hasNextPage: Bool { nextRequest != nil }
    public var canJumpPage: Bool { source.supportsPageJump && !pageNumber.isSinglePage }
    public var maximumPage: Int { pageNumber.maximum + 1 }

    // MARK: Commands

    public func loadIfNeeded() async {
        if isFromOtherSite {
            loadedSite = nil
            startOver(from: .first)
        }
        guard updateLoginState(), needsLoad else { return }
        await loadFirstPage(firstRequest)
    }

    public func refresh() async {
        guard updateLoginState() else { return }
        await loadFirstPage(.first)
    }

    public func retry() {
        needsLoad = true
        loadRequest += 1
    }

    public func reload() {
        startOver(from: .first)
    }

    public func reset(to source: GalleryListSource) {
        self.source = source
        startOver(from: .first)
    }

    @discardableResult
    public func jumpToPage(_ input: String) -> Bool {
        guard source.supportsPageJump,
              let page = Int(input.trimmingCharacters(in: .whitespaces)),
              (1...maximumPage).contains(page)
        else { return false }
        startOver(from: .page(page - 1))
        return true
    }

    @discardableResult
    public func loadMore() -> Task<Void, Never>? {
        if let nextPageLoad { return nextPageLoad }
        guard !Task.isCancelled, !needsLogin, !loadingState.isLoading, !entries.isEmpty,
              !isFromOtherSite, let request = nextRequest
        else { return nil }
        let token = generation
        let previous = footerState
        footerState = .loading
        let fetch = pageFetch(from: request)
        let signpost = PerformanceSignposts.begin(.listPage, "\(source.signpostName) next")
        let load = tasks.run(TaskKey.nextPage) { [weak self] in
            let outcome = await Outcome.of { try await signpost.markingResponses(fetch) }
            self?.finishNextPage(outcome, token: token, previous: previous)
            signpost.end(outcome.signpostOutcome { "\($0.page.galleries.count) galleries" })
        }
        nextPageLoad = load
        return load
    }

    public func refreshReadingProgress() async {
        let gids = entries.map(\.id)
        guard !gids.isEmpty else { return }
        let token = generation
        guard let progress = try? await database.readingProgress(gids: gids),
              token == generation, entries.count >= gids.count
        else { return }
        var updated = entries
        var changed = false
        for index in 0..<gids.count {
            let value = progress[updated[index].id]
            if updated[index].readingProgress != value {
                updated[index].readingProgress = value
                changed = true
            }
        }
        if changed { entries = updated }
    }

    public func retryLoadMore() {
        paginationTrigger = PaginationTrigger(
            pagesLoaded: paginationTrigger.pagesLoaded, retries: paginationTrigger.retries + 1
        )
    }

    // MARK: Loading

    private func loadFirstPage(_ request: PageRequest) async {
        if let firstPageLoad {
            await firstPageLoad.waitUnlessCancelled()
            return
        }
        generation += 1
        let token = generation
        let previous = loadingState
        firstRequest = request
        loadedSite = siteInUse
        loadingState = .loading
        tasks.cancel(TaskKey.storedPage)
        cancelNextPage()
        let fetch = pageFetch(from: request)
        let stored = request == .first ? storedPage() : nil
        let signpost = PerformanceSignposts.begin(.listPage, "\(source.signpostName) first")
        let load = tasks.run(TaskKey.firstPage) { [weak self] in
            let outcome = await Outcome.of { try await signpost.markingResponses(fetch) }
            self?.finishFirstPage(outcome, token: token, previous: previous)
            signpost.end(outcome.signpostOutcome { "\($0.page.galleries.count) galleries" })
            if case .success(let result) = outcome { await stored?.keep(result.page) }
        }
        firstPageLoad = load
        if let stored, token == 1 {
            tasks.run(TaskKey.storedPage) { [weak self, source] in
                async let result = stored.read(of: source)
                try? await Task.sleep(for: StoredListPage.patience)
                guard let result = await result else { return }
                self?.showStored(result, token: token, signpost: signpost)
            }
        }
        await load.waitUnlessCancelled()
    }

    private func showStored(_ result: PageResult, token: Int, signpost: PerformanceInterval) {
        guard token == generation, entries.isEmpty, needsLoad else { return }
        replace(with: result, updateLoadingState: false)
        signpost.event("Stored")
    }

    private func finishFirstPage(_ outcome: Outcome<PageResult>, token: Int, previous: LoadingState) {
        guard token == generation else { return }
        firstPageLoad = nil
        tasks.cancel(TaskKey.storedPage)
        switch outcome {
        case .success(let result):
            replace(with: result)
            needsLoad = false
            if !entries.isEmpty { PerformanceSignposts.contentShown(source.signpostName) }
        case .failure(let error):
            loadingState = .failed(error)
        case .cancelled:
            loadingState = previous
        }
    }

    private func finishNextPage(_ outcome: Outcome<PageResult>, token: Int, previous: LoadingState) {
        guard token == generation else { return }
        nextPageLoad = nil
        switch outcome {
        case .success(let result):
            append(result)
            footerState = .idle
        case .failure(let error):
            footerState = .failed(error)
        case .cancelled:
            footerState = previous
        }
    }

    private func cancelNextPage() {
        tasks.cancel(TaskKey.nextPage)
        nextPageLoad = nil
        footerState = .idle
    }

    private func pageFetch(from request: PageRequest) -> @Sendable () async throws -> PageResult {
        let source = source
        let filter = source.filterRange.map { filterStore[$0] } ?? Filter()
        let client = client
        let database = database
        return {
            try await Self.fetchSkippingEmptyPages(
                from: request, of: source, filter: filter, client: client, database: database
            )
        }
    }

    @concurrent
    nonisolated private static func fetchSkippingEmptyPages(
        from request: PageRequest, of source: GalleryListSource, filter: Filter, client: EhClient,
        database: AppDatabase
    ) async throws -> PageResult {
        var request = request
        while true {
            let page = try await client.galleryList { [request] in source.request(request, filter: filter, $0) }
            let next = GalleryListPaging.nextRequest(after: page, of: source, requested: request)
            guard page.galleries.isEmpty, let next else {
                let entries = await Self.entries(for: page, database: database)
                return PageResult(page: page, entries: entries, next: next)
            }
            request = next
        }
    }

    private func replace(with result: PageResult, updateLoadingState: Bool = true) {
        let unique = GalleryListPaging.deduplicated(result.entries, excluding: [])
        droppedFavoriteIDs = []
        entryIDs = Set(unique.map(\.id))
        entries = unique
        pageStarts = source.paging == .numbered && !unique.isEmpty
            ? [PageStart(page: result.page.pageNumber.current + 1, index: 0)] : []
        apply(result)
        footerState = .idle
        if updateLoadingState {
            loadingState = unique.isEmpty ? .failed(.notFound) : .idle
        }
    }

    private func append(_ result: PageResult) {
        let excluded = droppedFavoriteIDs.isEmpty ? entryIDs : entryIDs.union(droppedFavoriteIDs)
        let unique = GalleryListPaging.deduplicated(result.entries, excluding: excluded)
        entryIDs.formUnion(unique.map(\.id))
        if !unique.isEmpty {
            if source.paging == .numbered {
                pageStarts.append(PageStart(page: result.page.pageNumber.current + 1, index: entries.count))
            }
            // Filter only the appended slice instead of rescanning all `entries` on every page (avoids O(N^2)).
            suppressesFilterRebuild = true
            entries.append(contentsOf: unique)
            suppressesFilterRebuild = false
            if !titleFilter.isEmpty {
                let matched = GalleryListPaging.filtered(unique, byTitle: titleFilter)
                if !matched.isEmpty { filteredEntries.append(contentsOf: matched) }
            }
        }
        apply(result)
    }

    private func apply(_ result: PageResult) {
        let page = result.page
        pageNumber = page.pageNumber
        nextRequest = result.next
        if case .favorites = source {
            favoritesSortOrder = page.sortOrder
            userStore.updateFavoriteFolders(page.folders)
        }
        paginationTrigger = PaginationTrigger(
            pagesLoaded: paginationTrigger.pagesLoaded + 1, retries: paginationTrigger.retries
        )
    }

    private func startOver(from request: PageRequest) {
        generation += 1
        tasks.cancel(TaskKey.firstPage)
        tasks.cancel(TaskKey.storedPage)
        firstPageLoad = nil
        cancelNextPage()
        entryIDs = []
        droppedFavoriteIDs = []
        entries = []
        pageStarts = []
        pageNumber = PageNumber()
        nextRequest = nil
        loadingState = .idle
        footerState = .idle
        firstRequest = request
        needsLoad = true
        loadRequest += 1
    }

    private func updateLoginState() -> Bool {
        let needsLogin = source.requiresLogin && !cookieStore.didLogin
        if self.needsLogin != needsLogin { self.needsLogin = needsLogin }
        return !needsLogin
    }

    private enum TaskKey {
        static let firstPage = "firstPage"
        static let nextPage = "nextPage"
        static let storedPage = "storedPage"
    }
}

// MARK: - Favorites overlay, stored page & triggers

extension GalleryListModel {
    public struct LoadTrigger: Hashable, Sendable {
        let list: ObjectIdentifier
        let request: Int
        let site: GalleryHost?
    }

    public struct PaginationTrigger: Hashable, Sendable {
        let pagesLoaded: Int
        let retries: Int
    }

    var siteInUse: GalleryHost? { source.followsSite ? settings.galleryHost : nil }

    var isFromOtherSite: Bool {
        guard let loadedSite, let siteInUse else { return false }
        return loadedSite != siteInUse
    }

    public func applyFavoriteChanges(_ changes: [String: FavoriteChange]) {
        guard case .favorites(let folder, _, _) = source else { return }
        let dropped = Set(changes.compactMap { gid, change in Self.leaves(folder, by: change) ? gid : nil })
        droppedFavoriteIDs = dropped
        guard !dropped.isEmpty, entries.contains(where: { dropped.contains($0.id) }) else { return }
        pageStarts = pageStarts.map { start in
            let above = entries[..<min(start.index, entries.count)].count(where: { dropped.contains($0.id) })
            return PageStart(page: start.page, index: start.index - above)
        }
        entryIDs.subtract(dropped)
        suppressesFilterRebuild = true
        entries.removeAll { dropped.contains($0.id) }
        suppressesFilterRebuild = false
        if !titleFilter.isEmpty {
            filteredEntries.removeAll { dropped.contains($0.id) }
        }
        if entries.isEmpty { reload() }
    }

    nonisolated static func leaves(_ folder: Int, by change: FavoriteChange) -> Bool {
        switch change {
        case .removed: true
        case .added(let to): folder != -1 && to != folder
        }
    }

    nonisolated static func entries(for page: GalleryListPage, database: AppDatabase) async -> [GalleryEntry] {
        let entries = GalleryEntry.entries(for: page.galleries, marks: page.favoriteMarks)
        guard !entries.isEmpty else { return entries }
        let progress = (try? await database.readingProgress(gids: entries.map(\.id))) ?? [:]
        return GalleryListPaging.withReadingProgress(entries, progress)
    }

    func storedPage() -> StoredListPage? {
        guard case .frontpage = source, settings.autoLockPolicy == .never else { return nil }
        let host = settings.galleryHost
        let filter = source.filterRange.map { filterStore[$0] } ?? Filter()
        guard let address = source.request(filter: filter, EhRequestBuilder(host: host)).url?.absoluteString
        else { return nil }
        let profile = cookieStore.cookie(named: CookieName.selectedProfile, for: host.url).rawValue
        return StoredListPage(
            request: "\(address) \(cookieStore.memberID(for: host)) \(profile)", database: database
        )
    }
}

public nonisolated struct PageStart: Hashable, Sendable, Identifiable {
    public let page: Int
    public let index: Int

    public var id: Int { page }

    public init(page: Int, index: Int) {
        self.page = page
        self.index = index
    }
}

nonisolated struct PageResult: Sendable {
    let page: GalleryListPage
    let entries: [GalleryEntry]
    let next: PageRequest?
}

nonisolated struct StoredListPage: Sendable {
    static let list = "frontpage"
    static let patience: Duration = .milliseconds(150)

    let request: String
    let database: AppDatabase

    @concurrent
    func read(of source: GalleryListSource) async -> PageResult? {
        guard let page = try? await database.listPage(GalleryListPage.self, list: Self.list, request: request)
        else { return nil }
        let entries = await GalleryListModel.entries(for: page, database: database)
        return PageResult(page: page, entries: entries, next: GalleryListPaging.nextRequest(
            after: page, of: source, requested: .first
        ))
    }

    @concurrent
    func keep(_ page: GalleryListPage) async {
        guard !page.galleries.isEmpty else { return }
        try? await database.saveListPage(page, list: Self.list, request: request)
    }
}
