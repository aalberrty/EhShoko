import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Observation

// MARK: - Row actions

/// Quick read and favourite actions for rows inside a gallery list.
@Observable
public final class GalleryActionsModel {
    public var readingRequest: ReadingRequest?
    public private(set) var favoriteChanges: [String: FavoriteChange] = [:]
    public private(set) var favoriteReport: FavoriteReport?
    public private(set) var feedback: OperationFeedback?

    @ObservationIgnored private(set) var recording: Task<Void, Never>?
    @ObservationIgnored private(set) var lastOperation: Task<Void, Never>?
    @ObservationIgnored let tasks = ModelTasks()
    @ObservationIgnored private var feedbackCounter = FeedbackCounter()
    @ObservationIgnored private var reportCounter = FavoriteReport.Counter()

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.cookieStore) private var cookieStore

    public init() {}

    public var isLoggedIn: Bool { cookieStore.didLogin }

    public func favoriteFolder(of entry: GalleryEntry) -> Int? {
        switch favoriteChanges[entry.id] {
        case .added(let folder): folder
        case .removed: nil
        case nil: entry.favorite?.folder
        }
    }

    public func read(_ gallery: Gallery) {
        readingRequest = ReadingRequest(gallery: gallery)
        recording = Task { [database] in try? await database.recordOpened(gallery) }
    }

    public func favorite(_ gallery: Gallery) {
        add(gallery, to: settings.lastFavoriteFolder, kind: .quick)
    }

    public func move(_ gallery: Gallery, to folder: Int) {
        add(gallery, to: folder, kind: .moved)
    }

    public func unfavorite(_ gallery: Gallery) {
        guard isLoggedIn else { return }
        let gid = gallery.gid
        perform(gid) { [client] in
            try await client.removeFavorite(gid: gid, galleryURL: gallery.galleryURL)
        } onSuccess: { model in
            model.favoriteChanges[gid] = .removed
        }
    }

    private func add(_ gallery: Gallery, to folder: Int, kind: FavoriteReport.Kind) {
        guard isLoggedIn, FavoriteReport.folders.contains(folder) else { return }
        let gid = gallery.gid
        perform(gid) { [client] in
            try await client.addFavorite(
                gid: gid, token: gallery.token, category: folder, galleryURL: gallery.galleryURL
            )
        } onSuccess: { model in
            model.favoriteChanges[gid] = .added(folder: folder)
            model.favoriteReport = model.reportCounter.next(gid: gid, folder: folder, kind: kind)
        }
    }

    private func perform(
        _ gid: String, _ operation: @escaping @Sendable () async throws -> Void,
        onSuccess: @escaping (GalleryActionsModel) -> Void
    ) {
        lastOperation = tasks.run("favorite-\(gid)") { [weak self] in
            let outcome = await Outcome.of(operation)
            guard let self else { return }
            switch outcome {
            case .success:
                onSuccess(self)
                feedback = feedbackCounter.next(.success)
            case .failure:
                feedback = feedbackCounter.next(.failure)
            case .cancelled:
                break
            }
        }
    }
}

nonisolated public enum FavoriteChange: Equatable, Sendable {
    case added(folder: Int)
    case removed
}

nonisolated public struct FavoriteReport: Equatable, Sendable, Identifiable {
    public static let folders = 0...9

    public enum Kind: Equatable, Sendable {
        case quick
        case chosen
        case moved
    }

    public let id: Int
    public let gid: String
    public let folder: Int
    public let kind: Kind

    struct Counter {
        private var count = 0

        mutating func next(gid: String, folder: Int, kind: Kind) -> FavoriteReport {
            count += 1
            return FavoriteReport(id: count, gid: gid, folder: folder, kind: kind)
        }
    }
}

// MARK: - History

/// Opened gallery history paged from SQLite, clearing translated page data on history reset.
@Observable
public final class HistoryModel {
    public static let pageSize = 60

    public struct Query: Hashable, Sendable {
        public let titleFilter: String
        public let limit: Int
    }

    public private(set) var entries: [GalleryEntry] = []
    public private(set) var hasMore = false
    public private(set) var isHistoryEmpty = true
    public var titleFilter = "" {
        didSet {
            if titleFilter != oldValue { limit = Self.pageSize }
        }
    }
    public private(set) var loadingState: LoadingState = .loading
    public var isClearConfirmationPresented = false

    private var limit = HistoryModel.pageSize

    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.pageTranslationResultWriter) private var pageTranslationWriter
    @ObservationIgnored @Dependency(\.pageTranslationPatchStore) private var pageTranslationPatches

    public init() {}

    public var query: Query { Query(titleFilter: titleFilter, limit: limit) }
    public var canClear: Bool { !loadingState.isLoading && !isHistoryEmpty }

    public func observe() async {
        let query = query
        do {
            for try await page in database.observeHistory(limit: query.limit, titleFilter: query.titleFilter) {
                apply(page, entries: await Self.entries(for: page, reusing: entries, database: database))
            }
        } catch {
            fail(error)
        }
    }

    public func refresh() async {
        let query = query
        do {
            for try await page in database.observeHistory(limit: query.limit, titleFilter: query.titleFilter) {
                apply(page, entries: await Self.entries(for: page, reusing: entries, database: database))
                break
            }
        } catch {
            fail(error)
        }
    }

    public func loadMore() {
        guard hasMore, entries.count >= limit else { return }
        limit += Self.pageSize
    }

    public func clear() async {
        isClearConfirmationPresented = false
        var failure: (any Error)?
        do {
            try await database.clearHistory()
        } catch {
            failure = error
        }
        do {
            try await pageTranslationWriter.removeAll(patchStore: pageTranslationPatches)
        } catch {
            failure = failure ?? error
        }
        if let failure { fail(failure) }
    }

    @concurrent
    nonisolated static func entries(
        for page: HistoryPage, reusing previous: [GalleryEntry], database: AppDatabase
    ) async -> [GalleryEntry] {
        let entries = GalleryEntry.entries(for: page.galleries, reusing: previous)
        guard !entries.isEmpty else { return entries }
        let progress = (try? await database.readingProgress(gids: entries.map(\.id))) ?? [:]
        return GalleryListPaging.withReadingProgress(entries, progress)
    }

    private func apply(_ page: HistoryPage, entries newEntries: [GalleryEntry]) {
        if entries != newEntries { entries = newEntries }
        hasMore = page.hasMore
        isHistoryEmpty = page.isHistoryEmpty
        loadingState = .idle
    }

    private func fail(_ error: any Error) {
        guard !(error is CancellationError), !Task.isCancelled else { return }
        loadingState = .failed(.databaseCorrupted(nil))
    }
}

// MARK: - Toplists

/// Toplists screen retaining one `GalleryListModel` per period.
@Observable
public final class ToplistsModel {
    public private(set) var type: ToplistsType = .yesterday
    public private(set) var list: GalleryListModel
    public var titleFilter = "" {
        didSet { list.titleFilter = titleFilter }
    }
    public var isJumpPagePresented = false
    public var jumpPageText = ""

    @ObservationIgnored private var lists: [ToplistsType: GalleryListModel]

    public init() {
        let list = GalleryListModel(source: .toplists(.yesterday))
        self.list = list
        lists = [.yesterday: list]
    }

    public func select(_ type: ToplistsType) {
        guard type != self.type else { return }
        self.type = type
        // Propagate dependencies from the initial list (which holds `@Dependency` properties).
        let list = lists[type] ?? withDependencies(from: _list) { GalleryListModel(source: .toplists(type)) }
        lists[type] = list
        list.titleFilter = titleFilter
        self.list = list
    }

    public func presentJumpPage() {
        jumpPageText = ""
        isJumpPagePresented = true
    }

    @discardableResult
    public func confirmJumpPage() -> Bool {
        guard list.jumpToPage(jumpPageText) else { return false }
        isJumpPagePresented = false
        return true
    }
}

// MARK: - Search loosening step

public nonisolated enum LooseningStep: Equatable, Sendable {
    case reload
    case search(String)
}

extension SearchLoosening {
    @MainActor
    public func perform(on keyword: String, filterStore: FilterStore) -> LooseningStep {
        let loosened = applied(to: keyword, filter: filterStore[.search])
        switch self {
        case .dropMinimumRating, .includeAllCategories:
            filterStore[.search] = loosened.filter
            return .reload
        case .dropTag:
            return .search(loosened.keyword)
        }
    }
}
