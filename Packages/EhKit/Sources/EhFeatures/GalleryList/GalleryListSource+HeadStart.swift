import EhModels
import Foundation

// Which list a new screen loads as it appears, so that `StackRouter.requestAhead` can ask for it
// before the screen is built.

nonisolated extension GalleryListKind {
    /// `nil` for the library, which chooses its folder itself, and for the history, which is
    /// not the site's.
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
