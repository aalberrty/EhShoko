import Dependencies
import EhCore
import EhModels
import EhNetworking

/// The favourites folders' counts, for a screen that shows them without showing a folder's list.
///
/// Every favourites page brings the counts and the folders' names (`GalleryListModel` hands
/// them to `UserStore`), so this asks only while nobody has loaded one this session, once per
/// sign-in, and again on a pull to refresh. It asks for the first page of All favourites. Given
/// the library's model, that page is the model's All list, so a design that shows All next finds
/// it loaded. Without one the page is dropped once `UserStore` has the counts and names.
public final class FavoriteFolderCounts {
    /// The library's model, whose All list the counts' page goes into; `nil` keeps no list.
    private let library: FavoritesModel?
    /// Whether this sign-in has been asked for. Nothing is asked while signed out, and being
    /// signed out clears it, so a screen first shown signed out asks once the user signs in.
    private var hasRequested = false

    @Dependency(\.ehClient) private var client
    @Dependency(\.userStore) private var userStore
    @Dependency(\.cookieStore) private var cookieStore

    public init(library: FavoritesModel? = nil) {
        self.library = library
    }

    /// The screen calls it whenever it appears and whenever the sign-in changes.
    public func loadIfUnknown() async {
        guard cookieStore.didLogin else {
            hasRequested = false
            return
        }
        guard !hasRequested, userStore.favoriteFolderCounts.isEmpty else { return }
        hasRequested = true
        await refresh()
    }

    /// Asks for All favourites' first page again. Signed out it asks nothing.
    public func refresh() async {
        guard cookieStore.didLogin else { return }
        if let library {
            // The list owns the load, so the page lands even if the screen goes meanwhile.
            await library.list(for: FavoritesModel.allFolders).refresh()
            return
        }
        do {
            let page = try await client.galleryList { $0.favoritesGalleries(favIndex: FavoritesModel.allFolders) }
            userStore.updateFavoriteFolders(page.folders)
        } catch {
            // Offline or cancelled: the screen is local apart from the counts, and shows what
            // it has.
        }
    }
}
