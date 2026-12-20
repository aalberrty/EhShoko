import EhModels
import EhNetworking
import Foundation

/// A remote gallery list endpoint and its pagination, filter and login rules.
nonisolated public enum GalleryListSource: Hashable, Sendable {
    case frontpage
    case popular
    case watched(keyword: String)
    case favorites(category: Int, keyword: String, sortOrder: FavoritesSortOrder?)
    case toplists(ToplistsType)
    case search(keyword: String)

    public enum Paging: Hashable, Sendable {
        case single
        case cursor
        case numbered
    }

    public var paging: Paging {
        switch self {
        case .popular: .single
        case .toplists: .numbered
        case .frontpage, .watched, .favorites, .search: .cursor
        }
    }

    public var supportsPageJump: Bool { paging == .numbered }

    public var followsSite: Bool {
        if case .toplists = self { false } else { true }
    }

    public var filterRange: FilterRange? {
        switch self {
        case .frontpage, .popular: .global
        case .watched: .watched
        case .search: .search
        case .favorites, .toplists: nil
        }
    }

    public var requiresLogin: Bool {
        switch self {
        case .watched, .favorites: true
        case .frontpage, .popular, .toplists, .search: false
        }
    }

    func request(_ page: PageRequest = .first, filter: Filter, _ builder: EhRequestBuilder) -> URLRequest {
        let lastID = page.lastID
        switch self {
        case .frontpage:
            return builder.frontpageGalleries(filter: filter, after: lastID)
        case .popular:
            return builder.popularGalleries(filter: filter)
        case .watched(let keyword):
            return builder.watchedGalleries(filter: filter, keyword: keyword, after: lastID)
        case .search(let keyword):
            return builder.searchGalleries(keyword: keyword, filter: filter, after: lastID)
        case .toplists(let type):
            let number: Int? = if case .page(let number) = page { number } else { nil }
            return builder.toplistsGalleries(type: type, pageNum: number)
        case .favorites(let category, let keyword, let sortOrder):
            if case .after(let gid, let timestamp?) = page {
                return builder.favoritesGalleries(favIndex: category, keyword: keyword, after: (gid, timestamp))
            }
            return builder.favoritesGalleries(favIndex: category, keyword: keyword, sortOrder: sortOrder)
        }
    }
}

// MARK: - Head-start source mapping

nonisolated extension GalleryListKind {
    public var source: GalleryListSource? {
        switch self {
        case .frontpage: .frontpage
        case .popular: .popular
        case .watched: .watched(keyword: "")
        case .toplists: .toplists(.yesterday)
        case .favorites, .history: nil
        }
    }
}

nonisolated extension Route {
    var source: GalleryListSource? {
        switch self {
        case .galleryList(let kind): kind.source
        case .search(let keyword), .typedSearch(let keyword): .search(keyword: keyword)
        case .listSearch(.watched, let keyword): .watched(keyword: keyword)
        case .listSearch, .favoritesFolder, .detail, .detailChild, .settings: nil
        }
    }
}

nonisolated extension AppTab {
    var source: GalleryListSource? {
        switch self {
        case .watched: .watched(keyword: "")
        case .top: .popular
        case .home, .library, .search: nil
        }
    }
}

// MARK: - Paging rules

nonisolated enum PageRequest: Hashable, Sendable {
    case first
    case page(Int)
    case after(lastID: String, timestamp: String?)

    var lastID: String? {
        if case .after(let lastID, _) = self { lastID } else { nil }
    }
}

nonisolated enum GalleryListPaging {
    static func nextRequest(
        after page: GalleryListPage, of source: GalleryListSource, requested: PageRequest
    ) -> PageRequest? {
        let next: PageRequest?
        switch source.paging {
        case .single:
            next = nil
        case .numbered:
            let pageNumber = page.pageNumber
            next = pageNumber.hasNextPage(isNumericBased: true) ? .page(pageNumber.current + 1) : nil
        case .cursor:
            next = cursorRequest(after: page, of: source, requested: requested)
        }
        return next == requested ? nil : next
    }

    private static func cursorRequest(
        after page: GalleryListPage, of source: GalleryListSource, requested: PageRequest
    ) -> PageRequest? {
        guard page.pageNumber.hasNextPage() else { return nil }
        if case .favorites = source {
            guard let timestamp = page.pageNumber.lastItemTimestamp,
                  let lastID = page.galleries.last?.gid ?? requested.lastID
            else { return nil }
            return .after(lastID: lastID, timestamp: timestamp)
        }
        guard let lastID = page.galleries.last?.gid ?? page.pageNumber.lastItemTimestamp else { return nil }
        return .after(lastID: lastID, timestamp: nil)
    }

    static func deduplicated<Item: Identifiable>(_ items: [Item], excluding existing: Set<Item.ID>) -> [Item] {
        var seen = existing
        return items.filter { seen.insert($0.id).inserted }
    }

    static func withReadingProgress(_ entries: [GalleryEntry], _ progress: [String: Int]) -> [GalleryEntry] {
        entries.map { entry in
            let value = progress[entry.id]
            return entry.readingProgress == value ? entry : entry.with(readingProgress: value)
        }
    }

    static func filtered(_ entries: [GalleryEntry], byTitle keyword: String) -> [GalleryEntry] {
        guard !keyword.isEmpty else { return entries }
        return entries.filter { $0.gallery.title.range(of: keyword, options: .caseInsensitive) != nil }
    }
}

extension Task where Success == Void, Failure == Never {
    /// Waits for this task to finish or for the caller to be cancelled, without cancelling `self`.
    nonisolated func waitUnlessCancelled() async {
        let (end, continuation) = AsyncStream<Never>.makeStream()
        Task<Void, Never> {
            await self.value
            continuation.finish()
        }
        for await _ in end {}
    }
}
