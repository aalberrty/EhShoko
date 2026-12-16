import Dependencies
import EhCore
import EhDatabase
import EhModels
import Observation

/// The search results for one keyword.
///
/// A search the user typed is recorded in the search history; one built from a tag, an
/// uploader or a title is not.
@Observable
public final class SearchResultsModel {
    public let list: GalleryListModel

    /// The keyword still to record in the search history.
    @ObservationIgnored private var unrecordedKeyword: String?

    @ObservationIgnored @Dependency(\.database) private var database

    public init(keyword: String, recordsHistory: Bool) {
        list = GalleryListModel(source: .search(keyword: keyword))
        unrecordedKeyword = recordsHistory ? keyword : nil
    }

    /// Records the search. Call from the view's `.task`; later calls do nothing.
    public func start() async {
        guard let keyword = unrecordedKeyword else { return }
        unrecordedKeyword = nil
        // Losing a history entry is not worth interrupting the search for.
        try? await database.recordSearchKeyword(keyword)
    }
}
