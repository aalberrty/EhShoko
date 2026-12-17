import EhDatabase
import EhModels
import EhNetworking
import Foundation

nonisolated extension GalleryListSource {
    /// What `GalleryListModel` asks the site for, and what is asked for ahead of it.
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
            // The first page sets the order; the site keeps it for the pages after it.
            if case .after(let gid, let timestamp?) = page {
                return builder.favoritesGalleries(favIndex: category, keyword: keyword, after: (gid, timestamp))
            }
            return builder.favoritesGalleries(favIndex: category, keyword: keyword, sortOrder: sortOrder)
        }
    }
}

extension GalleryListModel {
    /// The progress is read in one query, once, when the page is mapped: a page turn in the
    /// reader does not rebuild the list's entries. A failed read leaves the rows without
    /// progress, which is decoration.
    nonisolated static func entries(for page: GalleryListPage, database: AppDatabase) async -> [GalleryEntry] {
        let entries = GalleryEntry.entries(for: page.galleries, marks: page.favoriteMarks)
        guard !entries.isEmpty else { return entries }
        let progress = (try? await database.readingProgress(gids: entries.map(\.id))) ?? [:]
        return GalleryListPaging.withReadingProgress(entries, progress)
    }
}

public nonisolated struct PageStart: Hashable, Sendable, Identifiable {
    /// 1-based.
    public let page: Int
    /// The index in `entries` of its first row.
    public let index: Int

    public var id: Int { page }

    public init(page: Int, index: Int) {
        self.page = page
        self.index = index
    }
}
