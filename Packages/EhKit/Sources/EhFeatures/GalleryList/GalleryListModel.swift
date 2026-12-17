import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Observation

/// A paginated list of galleries from one `GalleryListSource`.
///
/// **Driving it from a view.** Loads run in tasks the model owns, so pushing a gallery on top
/// of the list does not abandon them; they are cancelled when the model goes away or when the
/// list is replaced. The view's tasks only start them and wait for them; a cancelled view task
/// stops waiting at once, so it does not keep the model alive:
/// - `.task(id: model.loadTrigger) { await model.loadIfNeeded() }` performs the first load, and
///   loads again after `retry()`, `reload()`, `reset(to:)` or `jumpToPage(_:)`, when the screen
///   swaps in another list (a Toplists period, a Favorites folder), and from the start when
///   the app moves to the other site (`GalleryListModel+Triggers`);
/// - `.refreshable { await model.refresh() }`;
/// - the list calls `loadMore()` about one screen before its end, and the pagination footer runs
///   `.task(id: model.paginationTrigger) { model.loadMore() }`, so the next page loads when the
///   end of the list comes into view all the same, again after each page lands while the end is
///   still visible, and after `retryLoadMore()`.
@Observable
public final class GalleryListModel {
    public enum FooterPhase: Equatable, Sendable {
        /// More pages follow.
        case idle
        case loading
        case failed
        /// No more pages.
        case end
    }

    public private(set) var source: GalleryListSource
    /// Built off the main actor as each page arrives.
    public internal(set) var entries: [GalleryEntry] = [] {
        didSet { updateVisibleEntries() }
    }
    /// `entries` whose raw title contains `titleFilter`.
    public private(set) var visibleEntries: [GalleryEntry] = []
    public var titleFilter = "" {
        didSet {
            if titleFilter != oldValue { updateVisibleEntries() }
        }
    }
    /// Where each loaded page starts in `entries`, for the "Page 2" dividers of numbered lists
    /// (Toplists). Empty for every other list.
    public internal(set) var pageStarts: [PageStart] = []
    public private(set) var pageNumber = PageNumber()
    public private(set) var loadingState: LoadingState = .idle
    public private(set) var footerState: LoadingState = .idle
    public private(set) var needsLogin = false
    /// Favourites only.
    public private(set) var favoritesSortOrder: FavoritesSortOrder?
    private(set) var loadRequest = 0
    public private(set) var paginationTrigger = PaginationTrigger(pagesLoaded: 0, retries: 0)
    private(set) var nextRequest: PageRequest?

    @ObservationIgnored private var firstRequest: PageRequest = .first
    @ObservationIgnored private var needsLoad = true
    /// Bumped by every load that replaces the list; results of older loads are dropped.
    @ObservationIgnored private var generation = 0
    /// Every gallery loaded in this generation, also those dropped since, so that a later page
    /// does not bring one back.
    @ObservationIgnored private var entryIDs = Set<String>()
    @ObservationIgnored private let tasks = ModelTasks()
    /// Each is cleared by its own completion, or by whatever bumps `generation`.
    @ObservationIgnored private var firstPageLoad: Task<Void, Never>?
    @ObservationIgnored private var nextPageLoad: Task<Void, Never>?
    /// The site the shown galleries came from; `nil` before the first load and for lists that
    /// always come from one site.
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

    public var footerPhase: FooterPhase {
        switch footerState {
        case .loading: .loading
        case .failed: .failed
        case .idle: hasNextPage ? .idle : .end
        }
    }

    /// Changes whenever the view should run `loadIfNeeded()` again, also when it is handed a
    /// different list.
    public var loadTrigger: LoadTrigger {
        LoadTrigger(list: ObjectIdentifier(self), request: loadRequest, site: siteInUse)
    }

    public var hasNextPage: Bool { nextRequest != nil }

    public var canJumpPage: Bool {
        source.supportsPageJump && !pageNumber.isSinglePage
    }

    /// The last page, 1-based, for numbered sources.
    public var maximumPage: Int { pageNumber.maximum + 1 }

    // MARK: Commands

    /// Checks the login first, so a screen that needed one loads by itself once the user comes
    /// back logged in.
    public func loadIfNeeded() async {
        if isFromOtherSite {
            loadedSite = nil
            startOver(from: .first)
        }
        guard updateLoginState(), needsLoad else { return }
        await loadFirstPage(firstRequest)
    }

    /// Keeps the current galleries on screen until the first page arrives.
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

    /// Switches to `source` and loads it, even when it is the current one: a resubmitted keyword
    /// reloads.
    public func reset(to source: GalleryListSource) {
        self.source = source
        startOver(from: .first)
    }

    /// Loads the given 1-based page of a numbered source. Returns `false`, changing nothing, when
    /// `input` is not a page number between 1 and `maximumPage`.
    @discardableResult
    public func jumpToPage(_ input: String) -> Bool {
        guard source.supportsPageJump,
              let page = Int(input.trimmingCharacters(in: .whitespaces)),
              (1...maximumPage).contains(page)
        else { return false }
        startOver(from: .page(page - 1))
        return true
    }

    /// Asks for the next page, unless one is on its way, and returns its load. Skips pages that
    /// come back empty. A caller cancelled before the load starts (a footer row that scrolled away
    /// as the previous page landed) starts nothing; once started, the load outlives the caller.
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

    /// Reads the reading progress of the loaded galleries again, in one query. Rows read it when
    /// their page is mapped and do not follow it, so whoever presented a reader over the list
    /// calls this when it closes.
    public func refreshReadingProgress() async {
        let gids = entries.map(\.id)
        guard !gids.isEmpty else { return }
        let token = generation
        guard let progress = try? await database.readingProgress(gids: gids),
              token == generation, entries.count >= gids.count
        else { return }
        // In the same generation entries are only appended, so the first `gids.count` are the
        // ones read; pages appended meanwhile were mapped with the progress as it is now.
        let refreshed = GalleryListPaging.withReadingProgress(Array(entries.prefix(gids.count)), progress)
        guard refreshed != Array(entries.prefix(gids.count)) else { return }
        entries = refreshed + entries.dropFirst(gids.count)
    }

    public func retryLoadMore() {
        paginationTrigger = PaginationTrigger(
            pagesLoaded: paginationTrigger.pagesLoaded, retries: paginationTrigger.retries + 1
        )
    }

    // MARK: Loading

    /// Waits until the caller is cancelled. While a first page is already loading, waits for
    /// that one instead.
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
        // A next page still in flight belongs to the list being replaced.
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
        // Only the list's very first load shows what it kept from the last launch.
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

    /// Too late once the site's page is in, or the list was loaded again. A load that failed
    /// meanwhile stays failed, and the rows show as a failed refresh's do.
    private func showStored(_ result: PageResult, token: Int, signpost: PerformanceInterval) {
        guard token == generation, entries.isEmpty, needsLoad else { return }
        let state = loadingState
        replace(with: result)
        loadingState = state
        signpost.event("Stored")
    }

    private func finishFirstPage(_ outcome: Outcome<PageResult>, token: Int, previous: LoadingState) {
        guard token == generation else { return }
        firstPageLoad = nil
        switch outcome {
        case .success(let result):
            replace(with: result)
            needsLoad = false
            if !entries.isEmpty {
                PerformanceSignposts.contentShown(source.signpostName)
            }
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

    /// Holds what the request needs but not the model, so a load in flight does not keep a
    /// released model alive.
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

    /// An empty page with a next page asks for the next one straight away. The page's entries are
    /// built here, off the main actor, so a row never parses anything.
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

    private func replace(with result: PageResult) {
        let unique = GalleryListPaging.deduplicated(result.entries, excluding: [])
        entryIDs = Set(unique.map(\.id))
        entries = unique
        pageStarts = source.paging == .numbered && !unique.isEmpty
            ? [PageStart(page: result.page.pageNumber.current + 1, index: 0)] : []
        apply(result)
        footerState = .idle
        loadingState = unique.isEmpty ? .failed(.notFound) : .idle
    }

    private func append(_ result: PageResult) {
        let unique = GalleryListPaging.deduplicated(result.entries, excluding: entryIDs)
        entryIDs.formUnion(unique.map(\.id))
        if !unique.isEmpty {
            if source.paging == .numbered {
                pageStarts.append(PageStart(page: result.page.pageNumber.current + 1, index: entries.count))
            }
            entries.append(contentsOf: unique)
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
        firstPageLoad = nil
        cancelNextPage()
        entryIDs = []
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
        if self.needsLogin != needsLogin {
            self.needsLogin = needsLogin
        }
        return !needsLogin
    }

    private func updateVisibleEntries() {
        visibleEntries = GalleryListPaging.filtered(entries, byTitle: titleFilter)
    }

    private enum TaskKey {
        static let firstPage = "firstPage"
        static let nextPage = "nextPage"
        static let storedPage = "storedPage"
    }
}

nonisolated struct PageResult: Sendable {
    let page: GalleryListPage
    let entries: [GalleryEntry]
    let next: PageRequest?
}
