import EhModels

/// One request for a page of a list.
nonisolated enum PageRequest: Hashable, Sendable {
    case first
    /// A 0-based page of a `.numbered` list.
    case page(Int)
    /// The page after a gallery, for `.cursor` lists. Favourites also need the timestamp of the
    /// last item.
    case after(lastID: String, timestamp: String?)

    var lastID: String? {
        if case .after(let lastID, _) = self { lastID } else { nil }
    }
}

nonisolated struct FetchedPage: Sendable {
    var galleries: [Gallery]
    var pageNumber: PageNumber
    var sortOrder: FavoritesSortOrder?
    /// Keyed by gid.
    var favoriteMarks: [String: FavoriteMark] = [:]
    /// Favourites pages only.
    var folders: [FavoriteFolder] = []
}

/// The paging rules of the lists, as pure functions.
nonisolated enum GalleryListPaging {
    /// Cursor lists continue after the last gallery **of the page just received**: the last of
    /// the whole list would repeat the same request forever when a page is empty or only holds
    /// duplicates. An empty page has no last gallery, so the site's own "next" link is used
    /// instead: on every list but favourites it is `next=<gid>`, which the parser keeps whole in
    /// `lastItemTimestamp` (it splits at `-`, and there is none). Favourites links are
    /// `next=<gid>-<timestamp>`; without a timestamp there is no next page.
    ///
    /// A request identical to the one that produced `page` means no progress, so it ends the list.
    static func nextRequest(
        after page: FetchedPage, of source: GalleryListSource, requested: PageRequest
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
        after page: FetchedPage, of source: GalleryListSource, requested: PageRequest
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

    /// An entry whose progress is unchanged is kept as it is; the others are copied with
    /// everything else they show, ages included, so nothing is parsed or counted again.
    static func withReadingProgress(_ entries: [GalleryEntry], _ progress: [String: Int]) -> [GalleryEntry] {
        entries.map { entry in
            let value = progress[entry.id]
            return entry.readingProgress == value ? entry : entry.with(readingProgress: value)
        }
    }

    /// Entries whose raw title contains `keyword`, ignoring case. The raw title, not the parsed
    /// one, so a circle or a language in brackets still matches.
    static func filtered(_ entries: [GalleryEntry], byTitle keyword: String) -> [GalleryEntry] {
        guard !keyword.isEmpty else { return entries }
        return entries.filter { $0.gallery.title.range(of: keyword, options: .caseInsensitive) != nil }
    }
}
