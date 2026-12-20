import EhCore
import EhModels

/// Tabs of the `tabs` bar.
nonisolated public enum AppTab: Hashable, Sendable, CaseIterable {
    case home
    case watched
    case top
    case library
    case search
}

/// Where browsing can be: the first screen, or one list.
nonisolated public enum Place: Hashable, Sendable {
    case start
    case list(GalleryListKind)
}

/// A reader presentation request over the browsing UI.
nonisolated public struct ReadingRequest: Hashable, Identifiable, Sendable {
    public let gallery: Gallery
    public let page: Int?

    public init(gallery: Gallery, page: Int? = nil) {
        self.gallery = gallery
        self.page = page
    }

    public var id: String { gallery.gid }
}

/// What a search covers.
nonisolated public enum SearchScope: String, Hashable, Sendable, CaseIterable {
    case everywhere
    case favorites
    case watched
}

/// Screens of the Settings sheet's stack.
nonisolated public enum SettingsRoute: Hashable, Sendable {
    case account
    case login
    case ehSetting
    case general
    case design
    case designPart(DesignPart)
    case designSetup(start: DesignStyle? = nil)
    case reading
    case pageTranslation
    case pageTranslationChild(PageTranslationChildRoute)
    case laboratory
    case logs
    case log(LogFile)
    case about
}

/// A screen pushed onto a `NavigationStack`.
nonisolated public enum Route: Hashable, Sendable {
    case galleryList(GalleryListKind)
    case listSearch(SearchScope, keyword: String)
    case favoritesFolder(FavoritesFolderRoute)
    case search(keyword: String)
    case typedSearch(keyword: String)
    case detail(Gallery, intent: DetailIntent? = nil, origin: GalleryOrigin = .list)
    case detailChild(DetailChildRoute)
    case settings(SettingsRoute)
}

/// Zoom source differentiating multiple covers of the same gallery on one screen.
nonisolated public enum GalleryOrigin: Hashable, Sendable {
    case list
    case coverShelf
    case recentlySeen
}

extension Route {
    public static func favoritesFolder(_ folder: Int, library: FavoritesModel? = nil) -> Route {
        .favoritesFolder(FavoritesFolderRoute(folder: folder, library: library))
    }

    /// Whether the browse chrome is hidden while this route is on top.
    public var hidesBrowseChrome: Bool {
        switch self {
        case .detail, .detailChild: true
        case .galleryList, .listSearch, .favoritesFolder, .search, .typedSearch, .settings: false
        }
    }
}

/// A screen pushed from a gallery's detail screen, sharing its model instance.
nonisolated public struct DetailChildRoute: Hashable, Sendable {
    public let parent: GalleryDetailModel
    public let destination: DetailDestination

    public init(parent: GalleryDetailModel, destination: DetailDestination) {
        self.parent = parent
        self.destination = destination
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.parent === rhs.parent && lhs.destination == rhs.destination
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(parent))
        hasher.combine(destination)
    }
}

/// A favourites folder screen optionally sharing its parent library model.
nonisolated public struct FavoritesFolderRoute: Hashable, Sendable {
    public let folder: Int
    public let library: FavoritesModel?

    public init(folder: Int, library: FavoritesModel? = nil) {
        self.folder = folder
        self.library = library
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.folder == rhs.folder && lhs.library === rhs.library
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(folder)
        hasher.combine(library.map(ObjectIdentifier.init))
    }
}
