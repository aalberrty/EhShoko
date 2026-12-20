import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation
import Observation

// MARK: - Search surface

/// The search surface shared across search designs: tokens, typed text, scope, tag suggestions,
/// saved/recent searches and clipboard gallery link offers.
@Observable
public final class SearchSurfaceModel {
    public var scope: SearchScope
    public private(set) var tokens: [SearchToken] = []
    public private(set) var text = ""
    /// Whether non-whitespace text is typed after the tokens; changes only on typing start/stop.
    public private(set) var isTyping = false
    public private(set) var revision = 0
    public private(set) var hasLinkOffer = false

    public let root: SearchRootModel
    public let suggestions: TagSuggestionModel

    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.clipboardClient) private var clipboard
    @ObservationIgnored @Dependency(\.cookieStore) private var cookieStore
    @ObservationIgnored @Dependency(\.database) private var database

    public init(scope: SearchScope = .everywhere) {
        self.scope = scope
        root = SearchRootModel()
        suggestions = TagSuggestionModel()
    }

    public var keyword: String {
        SearchTokens(tokens: tokens, remainder: text.trimmingCharacters(in: .whitespaces)).keyword
    }

    public var isEmpty: Bool { tokens.isEmpty && !isTyping }

    public func isAvailable(_ scope: SearchScope) -> Bool {
        scope == .everywhere || cookieStore.didLogin
    }

    public var matchingQuickSearches: [SearchKeyword] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return root.quickSearchKeywords }
        return root.quickSearchKeywords.filter {
            $0.keyword.localizedCaseInsensitiveContains(trimmed) || $0.title.localizedCaseInsensitiveContains(trimmed)
        }
    }

    public var matchingRecentSearches: [String] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return root.historyKeywords }
        return root.historyKeywords.filter { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    public func observe() async {
        await root.observe()
    }

    public func cancel() {
        suggestions.cancel()
    }

    public func fieldDidEdit(_ edit: TagSearchFieldEdit) {
        let tookToken = edit.tokens.count > tokens.count
        if tokens != edit.tokens { tokens = edit.tokens }
        if text != edit.text { text = edit.text }
        updateIsTyping(edit.text)
        let lookup = TagSuggestionModel.normalize(SearchTokens.lookupText(beforeCaret: edit.beforeCaret))
        // Avoid calling `textDidChange("")` twice when `lookup` itself clears the list.
        if tookToken && !lookup.trimmingCharacters(in: .whitespaces).isEmpty {
            suggestions.textDidChange("")
        }
        suggestions.textDidChange(lookup)
    }

    public func replaceKeyword(_ keyword: String) {
        let split = SearchTokens.split(TagSuggestionModel.normalize(keyword))
        var seen = Set<SearchToken>()
        tokens = split.tokens.filter { seen.insert($0).inserted }
        text = split.remainder
        updateIsTyping(split.remainder)
        revision += 1
        suggestions.textDidChange("")
    }

    public func submit(on stack: StackRouter) {
        search(keyword, on: stack)
    }

    public func search(_ keyword: String, on stack: StackRouter) {
        stack.push(Self.route(for: keyword, in: scope))
    }

    nonisolated public static func route(for keyword: String, in scope: SearchScope) -> Route {
        switch scope {
        case .everywhere: .typedSearch(keyword: keyword)
        case .favorites, .watched: .listSearch(scope, keyword: keyword)
        }
    }

    public func clearRecentSearches() async {
        try? await database.clearSearchHistory()
    }

    public func removeRecentSearch(_ keyword: String) async {
        await root.removeHistoryKeyword(keyword)
    }

    public func checkForLink() async {
        let found = settings.detectsLinksFromClipboard ? await clipboard.hasProbableURL() : false
        if hasLinkOffer != found { hasLinkOffer = found }
    }

    public func openLink() -> URL? {
        hasLinkOffer = false
        return clipboard.url().flatMap(EhURL.appLink(for:))
    }

    private func updateIsTyping(_ value: String) {
        let typing = !value.trimmingCharacters(in: .whitespaces).isEmpty
        if isTyping != typing { isTyping = typing }
    }
}

// MARK: - Search root & results

/// Search tab root state backed by live database observations.
@Observable
public final class SearchRootModel {
    public static let recentGalleryLimit = 10

    public var keyword = ""
    public private(set) var historyKeywords: [String] = []
    public private(set) var quickSearchWords: [QuickSearchWord] = [] {
        didSet {
            var seen = Set<SearchKeyword>()
            seen.reserveCapacity(quickSearchWords.count)
            quickSearchKeywords = quickSearchWords.compactMap { word in
                let item = SearchKeyword(keyword: word.content, title: word.name.isEmpty ? word.content : word.name)
                return seen.insert(item).inserted ? item : nil
            }
        }
    }
    /// De-duplicated by content and name; memoized whenever `quickSearchWords` updates.
    public private(set) var quickSearchKeywords: [SearchKeyword] = []
    public private(set) var recentGalleries: [Gallery] = []
    public var sheet: SearchSheet?

    @ObservationIgnored private var pendingSearch: String?
    @ObservationIgnored @Dependency(\.database) private var database

    public init() {}

    public func observe() async {
        await withDiscardingTaskGroup { group in
            group.addTask { await self.observeHistoryKeywords() }
            group.addTask { await self.observeQuickSearchWords() }
            group.addTask { await self.observeRecentGalleries() }
        }
    }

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

    public func removeHistoryKeyword(_ keyword: String) async {
        try? await database.removeSearchKeyword(keyword)
    }

    public func showFilters() { sheet = .filters }
    public func showQuickSearch() { sheet = .quickSearch }

    public func selectQuickSearchWord(_ content: String) {
        keyword = content
        pendingSearch = content
        sheet = nil
    }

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

/// Search results wrapper recording typed keywords into search history once.
@Observable
public final class SearchResultsModel {
    public let list: GalleryListModel

    @ObservationIgnored private var unrecordedKeyword: String?
    @ObservationIgnored @Dependency(\.database) private var database

    public init(keyword: String, recordsHistory: Bool) {
        list = GalleryListModel(source: .search(keyword: keyword))
        unrecordedKeyword = recordsHistory ? keyword : nil
    }

    public func start() async {
        guard let keyword = unrecordedKeyword else { return }
        unrecordedKeyword = nil
        try? await database.recordSearchKeyword(keyword)
    }
}

nonisolated extension SearchScope {
    public var filterRange: FilterRange? {
        switch self {
        case .everywhere: .search
        case .watched: .watched
        case .favorites: nil
        }
    }
}

// MARK: - Tag suggestions

/// Debounced off-actor tag suggestions for the search field.
@Observable
public final class TagSuggestionModel {
    public static let displayLimit = 10
    public static let debounce: Duration = .milliseconds(16)

    public private(set) var suggestions: [SearchTagSuggestion] = []
    public private(set) var matchCount = 0

    @ObservationIgnored private var lookup: Task<Void, Never>?
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.tagSuggestionSource) private var source
    @ObservationIgnored @Dependency(\.continuousClock) private var clock

    public init() {}

    public var isEnabled: Bool {
        settings.enablesTagsExtension && settings.showsTagsSearchSuggestion
    }

    public func textDidChange(_ text: String) {
        lookup?.cancel()
        guard isEnabled, !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            lookup = nil
            clear()
            return
        }
        let source = source
        let clock = clock
        lookup = Task { [weak self] in
            do {
                try await clock.sleep(for: Self.debounce)
            } catch {
                return
            }
            let hasTranslations = await source.hasTranslations()
            let found = hasTranslations ? await source.suggestions(text, Self.displayLimit) : .none
            guard !Task.isCancelled, let self else { return }
            let showsImages = settings.showsImagesInTags
            suggestions = found.items.prefix(Self.displayLimit).map { showsImages ? $0 : $0.withoutImages() }
            matchCount = found.matchCount
        }
    }

    public func cancel() {
        lookup?.cancel()
        lookup = nil
    }

    private func clear() {
        if !suggestions.isEmpty { suggestions = [] }
        if matchCount != 0 { matchCount = 0 }
    }

    nonisolated public static func normalize(_ text: String) -> String {
        TagSuggestionEngine.normalizedSearchText(text)
    }
}

nonisolated public struct SearchTagSuggestion: Hashable, Identifiable, Sendable {
    public let suggestion: TagSuggestion
    public let displayValue: String
    public let imageURL: URL?

    public init(suggestion: TagSuggestion, displayValue: String, imageURL: URL?) {
        self.suggestion = suggestion
        self.displayValue = displayValue
        self.imageURL = imageURL
    }

    public var id: String { suggestion.tag.searchKeyword }

    public func withoutImages() -> SearchTagSuggestion {
        SearchTagSuggestion(suggestion: suggestion, displayValue: displayValue.removingEmojiPresentation, imageURL: nil)
    }
}

nonisolated public struct TagSuggestionResults: Sendable, Equatable {
    public let items: [SearchTagSuggestion]
    public let matchCount: Int

    public init(items: [SearchTagSuggestion], matchCount: Int) {
        self.items = items
        self.matchCount = matchCount
    }

    public static let none = TagSuggestionResults(items: [], matchCount: 0)
}

nonisolated public struct TagSuggestionSource: Sendable {
    public var hasTranslations: @Sendable () async -> Bool
    public var suggestions: @Sendable (_ text: String, _ limit: Int) async -> TagSuggestionResults

    public init(
        hasTranslations: @escaping @Sendable () async -> Bool,
        suggestions: @escaping @Sendable (_ text: String, _ limit: Int) async -> TagSuggestionResults
    ) {
        self.hasTranslations = hasTranslations
        self.suggestions = suggestions
    }

    public static let unavailable = TagSuggestionSource(hasTranslations: { false }, suggestions: { _, _ in .none })

    public static func service(_ service: TagTranslationService) -> TagSuggestionSource {
        TagSuggestionSource(
            hasTranslations: { await ensureLoaded(service) },
            suggestions: { text, limit in await results(for: text, limit: limit, service: service) }
        )
    }

    @MainActor
    private static func ensureLoaded(_ service: TagTranslationService) async -> Bool {
        if !service.isLoaded { await service.load() }
        return !service.isEmpty
    }

    @MainActor
    private static func results(
        for text: String, limit: Int, service: TagTranslationService
    ) async -> TagSuggestionResults {
        if !service.isLoaded { await service.load() }
        let found = await service.suggestions(for: text, limit: limit)
        let items = found.items.map { suggestion in
            let key = TagTranslationService.key(namespace: suggestion.tag.namespace, tag: suggestion.tag.key)
            let display = service.display(forKey: key)
            return SearchTagSuggestion(
                suggestion: suggestion,
                displayValue: display?.displayValue ?? suggestion.tag.value,
                imageURL: display?.valueImageURL
            )
        }
        return TagSuggestionResults(items: items, matchCount: found.totalMatches)
    }
}

nonisolated enum TagSuggestionSourceKey: DependencyKey {
    static var liveValue: TagSuggestionSource {
        @Dependency(\.tagTranslationService) var service
        return .service(service)
    }

    static let testValue = TagSuggestionSource.unavailable
}

nonisolated extension DependencyValues {
    public var tagSuggestionSource: TagSuggestionSource {
        get { self[TagSuggestionSourceKey.self] }
        set { self[TagSuggestionSourceKey.self] = newValue }
    }
}
