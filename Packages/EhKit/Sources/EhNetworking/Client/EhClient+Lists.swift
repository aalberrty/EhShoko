import EhModels
import EhParser
import Foundation

extension EhClient {
    /// One page of a gallery list, which one `request` says (`EhRequestBuilder+Lists`). The page
    /// is parsed once for its galleries and its paging.
    public func galleryList(_ request: @Sendable (EhRequestBuilder) -> URLRequest) async throws -> GalleryListPage {
        try await perform { builder in
            let request = request(builder)
            let data = try await body(request)
            let document = try Parser.htmlDocument(data: data)
            // Only the favourites have an order and folders; looking for them on other lists would
            // add a tenth to reading the page.
            let isFavorites = request.url?.path == builder.favoritesURL.path
            return GalleryListPage(
                galleries: try Parser.parseGalleries(doc: document),
                pageNumber: Parser.parsePageNum(doc: document),
                favoriteMarks: Parser.parseFavoriteMarks(doc: document),
                sortOrder: isFavorites ? Parser.parseFavoritesSortOrder(doc: document) : nil,
                folders: isFavorites ? Parser.parseFavoriteFolders(doc: document) : []
            )
        }
    }
}

/// One page of a gallery list and the paging information to request the next one.
public struct GalleryListPage: Sendable, Codable {
    public var galleries: [Gallery]
    public var pageNumber: PageNumber
    /// The favourited galleries among `galleries`, with their folder and, on a favourites page,
    /// the date; keyed by gid.
    public var favoriteMarks: [String: FavoriteMark] = [:]
    /// The order the server reports, on the first page of the favourites only.
    public var sortOrder: FavoritesSortOrder?
    /// The ten folders with their names and counts, as listed above the galleries of every
    /// favourites page, whichever folder it shows; empty on other lists.
    public var folders: [FavoriteFolder] = []
}
