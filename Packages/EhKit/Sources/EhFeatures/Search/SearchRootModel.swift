import Dependencies
import EhCore
import EhDatabase
import EhModels
import Foundation
import Observation

/// The Search tab's root: the search field, quick-search words, recently searched keywords
/// and recently seen galleries, as live database observations.
@Observable
public final class SearchRootModel {
    public static let recentGalleryLimit = 10

    public var keyword = ""
    public private(set) var historyKeywords: [String] = []
    public private(set) var quickSearchWords: [QuickSearchWord] = []
    public private(set) var recentGalleries: [Gallery] = []

    public var sheet: SearchSheet?

    // A quick-search word picked in the sheet is searched once the sheet has gone, so the
    // push does not race the dismissal.
    @ObservationIgnored private var pendingSearch: String?

    @ObservationIgnored @Dependency(\.database) private var database

    public init() {}

    /// De-duplicated by content and name.
    public var quickSearchKeywords: [SearchKeyword] {
        var seen = Set<SearchKeyword>()
        return quickSearchWords
            .map { SearchKeyword(keyword: $0.content, title: $0.name.isEmpty ? $0.content : $0.name) }
            .filter { seen.insert($0).inserted }
    }

    public func observe() async {
        await withDiscardingTaskGroup { group in
            group.addTask { await self.observeHistoryKeywords() }
            group.addTask { await self.observeQuickSearchWords() }
            group.addTask { await self.observeRecentGalleries() }
        }
    }

    // An observation only fails when the database itself does; the list then stays as it was.

    private func observeHistoryKeywords() async {
        do {
            for try await keywords in database.observeSearchHistory() { historyKeywords = keywords }
        } catch {}
    }

    private func observeQuickSearchWords() async {
        do {
            for try await words in database.observeQuickSearchWords() { quickSearchWords = words }
        } catch {}
    }

    private func observeRecentGalleries() async {
        do {
            for try await galleries in database.observeHistory(limit: Self.recentGalleryLimit) {
                recentGalleries = galleries
            }
        } catch {}
    }

    // MARK: Actions

    public func removeHistoryKeyword(_ keyword: String) async {
        try? await database.removeSearchKeyword(keyword)
    }

    public func showFilters() {
        sheet = .filters
    }

    public func showQuickSearch() {
        sheet = .quickSearch
    }

    public func selectQuickSearchWord(_ content: String) {
        keyword = content
        pendingSearch = content
        sheet = nil
    }

    /// The word picked in the Quick Search sheet, once: the search surface searches it when the
    /// sheet has gone. `nil` when the sheet closed without a pick.
    public func takePendingSearch() -> String? {
        defer { pendingSearch = nil }
        return pendingSearch
    }
}

nonisolated public struct SearchKeyword: Hashable, Sendable {
    public let keyword: String
    public let title: String

    public init(keyword: String, title: String) {
        self.keyword = keyword
        self.title = title
    }
}

nonisolated public enum SearchSheet: Hashable, Identifiable, Sendable {
    case filters
    case quickSearch

    public var id: Self { self }
}
