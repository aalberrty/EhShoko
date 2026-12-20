import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation
import Observation

// MARK: - Continue

/// One gallery in progress, as Continue shows it.
public nonisolated struct ContinueItem: Identifiable, Equatable, Sendable {
    public let gallery: Gallery
    public let title: ParsedTitle
    public let page: Int
    public let pageCount: Int

    public var id: String { gallery.gid }

    public var fraction: Double {
        pageCount > 0 ? Double(page) / Double(pageCount) : 0
    }

    public init(gallery: Gallery, title: ParsedTitle? = nil, page: Int, pageCount: Int) {
        self.gallery = gallery
        self.title = title ?? TitleParser.parse(gallery.title)
        self.page = page
        self.pageCount = pageCount
    }
}

/// Galleries started and not finished, most recently opened first.
@Observable
public final class ContinueModel {
    public static let defaultLimit = 10

    public private(set) var items: [ContinueItem] = []
    public private(set) var first: ContinueItem?
    public private(set) var loadingState: LoadingState = .loading

    @ObservationIgnored private let limit: Int
    @ObservationIgnored @Dependency(\.database) private var database

    public init(limit: Int = ContinueModel.defaultLimit) {
        self.limit = limit
    }

    public func observe() async {
        do {
            for try await rows in database.observeReadingList(limit: limit) {
                apply(await Self.items(from: rows, reusing: items))
            }
        } catch {
            guard !(error is CancellationError), !Task.isCancelled else { return }
            loadingState = .failed(.databaseCorrupted(nil))
        }
    }

    @concurrent
    nonisolated static func items(
        from rows: [ReadingListItem], reusing previous: [ContinueItem] = []
    ) async -> [ContinueItem] {
        let titles = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.map { row in
            let known = titles[row.gallery.gid].flatMap { $0.gallery.title == row.gallery.title ? $0.title : nil }
            return ContinueItem(gallery: row.gallery, title: known, page: row.page, pageCount: row.pageCount)
        }
    }

    private func apply(_ newItems: [ContinueItem]) {
        if items != newItems { items = newItems }
        if first != newItems.first { first = newItems.first }
        if loadingState != .idle { loadingState = .idle }
    }
}

// MARK: - Favorites

/// Fetches favourites folder counts once per sign-in for screens that do not show a folder list.
public final class FavoriteFolderCounts {
    private let library: FavoritesModel?
    private var hasRequested = false

    @Dependency(\.ehClient) private var client
    @Dependency(\.userStore) private var userStore
    @Dependency(\.cookieStore) private var cookieStore

    public init(library: FavoritesModel? = nil) {
        self.library = library
    }

    public func loadIfUnknown() async {
        guard cookieStore.didLogin else {
            hasRequested = false
            return
        }
        guard !hasRequested, userStore.favoriteFolderCounts.isEmpty else { return }
        hasRequested = true
        await refresh()
    }

    public func refresh() async {
        guard cookieStore.didLogin else { return }
        if let library {
            await library.list(for: FavoritesModel.allFolders).refresh()
            return
        }
        do {
            let page = try await client.galleryList { $0.favoritesGalleries(favIndex: FavoritesModel.allFolders) }
            userStore.updateFavoriteFolders(page.folders)
        } catch {}
    }
}

/// Library favourites keeping one `GalleryListModel` per folder.
@Observable
public final class FavoritesModel {
    public static let categories = Array(-1...9)
    public nonisolated static let allFolders = -1

    public private(set) var category = -1
    public private(set) var list: GalleryListModel

    private var lists: [Int: GalleryListModel]

    public init() {
        let list = GalleryListModel(source: .favorites(category: -1, keyword: "", sortOrder: nil))
        self.list = list
        lists = [-1: list]
    }

    public var sortOrder: FavoritesSortOrder? { list.favoritesSortOrder }

    public func select(category: Int) {
        guard category != self.category else { return }
        self.category = category
        list = list(for: category)
    }

    public func list(for folder: Int) -> GalleryListModel {
        if let list = lists[folder] { return list }
        let list = makeList(category: folder)
        lists[folder] = list
        return list
    }

    public func loadedList(for folder: Int) -> GalleryListModel? {
        lists[folder]
    }

    public func setSortOrder(_ order: FavoritesSortOrder, in folder: Int? = nil) {
        let folder = folder ?? category
        let target = list(for: folder)
        guard order != target.favoritesSortOrder else { return }
        lists = [folder: target]
        target.reset(to: .favorites(category: folder, keyword: "", sortOrder: order))
        if folder != category {
            list = list(for: category)
        }
    }

    public func reloadForTabReselection() {
        guard !list.needsLogin else { return }
        list.reload()
    }

    private func makeList(category: Int) -> GalleryListModel {
        // Propagate dependencies from the initial list (which holds `@Dependency` properties).
        withDependencies(from: _list) {
            GalleryListModel(source: .favorites(category: category, keyword: "", sortOrder: nil))
        }
    }
}

// MARK: - Home (Popular)

/// Popular shelf for the first screen: one page of deduplicated entries.
@Observable
public final class HomeModel {
    public private(set) var entries: [GalleryEntry] = []
    public private(set) var loadingState: LoadingState = .idle

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.filterStore) private var filterStore

    @ObservationIgnored private let tasks = ModelTasks()
    @ObservationIgnored private var load: Task<Void, Never>?

    public init() {}

    public func loadIfNeeded() {
        guard entries.isEmpty else { return }
        start()
    }

    public func reload() {
        start()
    }

    public func refresh() async {
        await start().waitUnlessCancelled()
    }

    @discardableResult
    private func start() -> Task<Void, Never> {
        if let load { return load }
        loadingState = .loading
        let fetch = fetch()
        let signpost = PerformanceSignposts.begin(.listPage, "home popular")
        let task = tasks.run(TaskKey.popular) { [weak self] in
            let outcome = await Outcome.of { try await signpost.markingResponses(fetch) }
            self?.finish(with: outcome)
            signpost.end(outcome.signpostOutcome { "\($0.count) galleries" })
        }
        load = task
        return task
    }

    private func finish(with outcome: Outcome<[GalleryEntry]>) {
        load = nil
        switch outcome {
        case .success(let entries) where entries.isEmpty:
            loadingState = .failed(.notFound)
        case .success(let entries):
            if self.entries != entries { self.entries = entries }
            loadingState = .idle
            PerformanceSignposts.contentShown("home")
        case .failure(let error):
            loadingState = .failed(error)
        case .cancelled:
            loadingState = .idle
        }
    }

    private func fetch() -> @Sendable () async throws -> [GalleryEntry] {
        let client = client
        let filter = filterStore.globalFilter
        return { try await Self.fetchEntries(client: client, filter: filter) }
    }

    @concurrent
    nonisolated private static func fetchEntries(client: EhClient, filter: Filter) async throws -> [GalleryEntry] {
        let page = try await client.galleryList { $0.popularGalleries(filter: filter) }
        let unique = GalleryListPaging.deduplicated(page.galleries, excluding: [])
        return GalleryEntry.entries(for: unique, marks: page.favoriteMarks)
    }

    private enum TaskKey {
        static let popular = "popular"
    }
}

// MARK: - Ledger Index

/// Live counts, quick searches and clipboard paste for Ledger's Index screen.
@Observable
public final class LedgerIndexModel {
    public private(set) var historyCount: Int?
    public private(set) var quickSearches: [QuickSearchWord] = []

    public let folderCounts = FavoriteFolderCounts()

    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.clipboardClient) private var clipboard

    public init() {}

    public func observeHistoryCount() async {
        do {
            for try await count in database.observeHistoryCount() where count != historyCount {
                historyCount = count
            }
        } catch {}
    }

    public func observeQuickSearches() async {
        do {
            for try await words in database.observeQuickSearchWords() where words != quickSearches {
                quickSearches = words
            }
        } catch {}
    }

    public func pastedGalleryLink() async -> URL? {
        guard await clipboard.hasProbableURL() else { return nil }
        return clipboard.url().flatMap(EhURL.appLink(for:))
    }
}

/// Active sidebar selection in Ledger's Index column.
public nonisolated enum LedgerIndexPlace: Hashable, Sendable {
    case list(GalleryListKind)
    case folder(Int)

    public init?(base route: Route?) {
        switch route {
        case nil: self = .list(.frontpage)
        case .galleryList(.favorites): return nil
        case .galleryList(let kind): self = .list(kind)
        case .favoritesFolder(let route): self = .folder(route.folder)
        case .listSearch, .search, .typedSearch, .detail, .detailChild, .settings: self = .list(.frontpage)
        }
    }
}
