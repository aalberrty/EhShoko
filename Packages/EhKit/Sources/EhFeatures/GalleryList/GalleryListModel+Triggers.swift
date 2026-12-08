import EhModels

// What makes the view ask the list to load: the ids of its tasks, and the site in use.
extension GalleryListModel {
    /// The id of the view task that runs `loadIfNeeded()`.
    public struct LoadTrigger: Hashable, Sendable {
        /// A screen that swaps in another list keeps the same view, and a new list's request
        /// counter starts at 0 like every other's, so the list's identity must be part of the id.
        /// The list shown before a swap is still retained by its screen, so its identifier
        /// cannot be reused by the new list.
        let list: ObjectIdentifier
        let request: Int
        /// The site in use, so a list on screen loads again when the app moves to the other
        /// site; `nil` for lists that always come from one site.
        let site: GalleryHost?
    }

    public struct PaginationTrigger: Hashable, Sendable {
        let pagesLoaded: Int
        let retries: Int
    }

    /// The site this list's requests go to now, or `nil` when it does not depend on it.
    /// Read through `loadTrigger`, it makes the view observe the site.
    var siteInUse: GalleryHost? {
        source.followsSite ? settings.galleryHost : nil
    }

    /// The galleries shown came from the site the app used before; the list starts over
    /// instead of mixing pages of both, as a re-selected tab does.
    var isFromOtherSite: Bool {
        guard let loadedSite, let siteInUse else { return false }
        return loadedSite != siteInUse
    }
}
