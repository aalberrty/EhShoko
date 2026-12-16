import EhModels
import Foundation

// Gallery lists. `lastID` asks for the page after that gallery, the site's cursor (`next`);
// toplists page by number instead.
extension EhRequestBuilder {
    public func searchGalleries(keyword: String, filter: Filter, after lastID: String? = nil) -> URLRequest {
        list(hostURL, [item(.fSearch, keyword)] + cursor(lastID), filter: filter)
    }

    public func frontpageGalleries(filter: Filter, after lastID: String? = nil) -> URLRequest {
        list(hostURL, cursor(lastID), filter: filter)
    }

    /// It has no further pages.
    public func popularGalleries(filter: Filter) -> URLRequest {
        list(popularURL, [], filter: filter)
    }

    /// Requires login. Unlike search, an empty keyword sends no `f_search` at all.
    public func watchedGalleries(filter: Filter, keyword: String = "", after lastID: String? = nil) -> URLRequest {
        list(watchedURL, cursor(lastID) + (keyword.isEmpty ? [] : [item(.fSearch, keyword)]), filter: filter)
    }

    /// - Parameters:
    ///   - favIndex: The favorites category, 0–9, or -1 for all categories.
    ///   - sortOrder: When set, also switches the account's favorites sort order
    ///     (`inline_set`), which the site remembers for later pages.
    ///   - last: The last gallery of the page before with its sort timestamp
    ///     (`PageNumber.lastItemTimestamp`): the favorites cursor is `next=<gid>-<timestamp>`.
    public func favoritesGalleries(
        favIndex: Int, keyword: String = "", sortOrder: FavoritesSortOrder? = nil,
        after last: (gid: String, timestamp: String)? = nil
    ) -> URLRequest {
        var items = cursor(last.map { "\($0.gid)-\($0.timestamp)" })
        items.append(item(.favcat, favIndex == -1 ? RequestQueryValue.all : String(favIndex)))
        if !keyword.isEmpty {
            // The favorites search only applies the keyword with these switches on.
            items.append(item(.fSearch, keyword))
            items += [RequestQueryKey.sn, .st, .sf].map { item($0, RequestQueryValue.filterOn) }
        }
        if let sortOrder {
            let value = sortOrder == .favoritedTime
                ? RequestQueryValue.sortOrderByFavoritedTime : RequestQueryValue.sortOrderByUpdateTime
            items.append(item(.inlineSet, value))
        }
        return RequestEncoding.get(favoritesURL.appendingQueryItems(items))
    }

    /// Always e-hentai.org. A `nil` page sends no `p`, which the site treats as the first page.
    public func toplistsGalleries(type: ToplistsType, pageNum: Int? = nil) -> URLRequest {
        var items = [item(.topcat, String(type.categoryIndex))]
        if let pageNum {
            items.append(item(.letterP, String(pageNum)))
        }
        return RequestEncoding.get(EhEndpoints.toplist.appendingQueryItems(items))
    }
}

private extension EhRequestBuilder {
    func item(_ key: RequestQueryKey, _ value: String) -> URLQueryItem {
        RequestEncoding.item(key, value)
    }

    func list(_ base: URL, _ items: [URLQueryItem], filter: Filter) -> URLRequest {
        RequestEncoding.get(base.appendingQueryItems(items + FilterQuery.items(for: filter)))
    }

    func cursor(_ next: String?) -> [URLQueryItem] {
        next.map { [item(.next, $0)] } ?? []
    }
}
