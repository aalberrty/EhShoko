import EhDatabase
import EhModels
import EhNetworking
import Foundation

/// The front page's first page as it was last shown, kept for the next launch: its rows show at
/// once while the site is asked, and the site's replace them when they come. It is kept under
/// what makes the request (its address with the site, filters and search, the account and its
/// settings profile), so another site, filter or account never shows another request's rows.
/// Signing out, clearing the image cache or the history and changing the site's settings
/// delete it. With the app lock on, which locks every launch, nothing is kept: the rows would
/// lie under the lock's cover until it opens.
nonisolated struct StoredListPage: Sendable {
    static let list = "frontpage"
    /// A page the site answers within this, as when the launch asked for it ahead, shows
    /// without the kept rows before it: they would only flash.
    static let patience: Duration = .milliseconds(150)

    let request: String
    let database: AppDatabase

    /// Read and mapped the way the site's pages are, off the main actor.
    @concurrent
    func read(of source: GalleryListSource) async -> PageResult? {
        guard let page = try? await database.listPage(GalleryListPage.self, list: Self.list, request: request)
        else { return nil }
        let entries = await GalleryListModel.entries(for: page, database: database)
        return PageResult(page: page, entries: entries, next: GalleryListPaging.nextRequest(
            after: page, of: source, requested: .first
        ))
    }

    @concurrent
    func keep(_ page: GalleryListPage) async {
        guard !page.galleries.isEmpty else { return }
        try? await database.saveListPage(page, list: Self.list, request: request)
    }
}

extension GalleryListModel {
    /// What the first page about to be asked for keeps and reads; `nil` but for the front page.
    func storedPage() -> StoredListPage? {
        guard case .frontpage = source, settings.autoLockPolicy == .never else { return nil }
        let host = settings.galleryHost
        let filter = source.filterRange.map { filterStore[$0] } ?? Filter()
        guard let address = source.request(filter: filter, EhRequestBuilder(host: host)).url?.absoluteString
        else { return nil }
        let profile = cookieStore.cookie(named: CookieName.selectedProfile, for: host.url).rawValue
        return StoredListPage(
            request: "\(address) \(cookieStore.memberID(for: host)) \(profile)", database: database
        )
    }
}
