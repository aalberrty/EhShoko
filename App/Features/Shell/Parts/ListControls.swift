import EhFeatures
import EhModels
import SwiftUI

// MARK: - List Context

nonisolated struct ListContext: Hashable, Sendable {
    var kind: ListKind
    var title: String
    var rankedChoices: [RankedChoice] = []
    var heading: ListHeading = .list

    var showsTitle: Bool { heading == .list }
    var drawsHeadingLine: Bool { heading != .header }
}

nonisolated enum ListHeading: Hashable, Sendable {
    case list
    case screen
    case header
}

nonisolated enum ListKind: Hashable, Sendable {
    case place(GalleryListKind)
    case search(keyword: String, recordsHistory: Bool)
    case scopedSearch(SearchScope, keyword: String)
    case folder(Int)
}

nonisolated enum RankedChoice: Hashable, Sendable {
    case popular
    case period(ToplistsType)

    static let periods: [RankedChoice] = ToplistsType.allCases.map(RankedChoice.period)
    static let popularAndPeriods: [RankedChoice] = [.popular] + periods

    @MainActor
    var title: String {
        switch self {
        case .popular: GalleryListKind.popular.title
        case .period(let type): type.localizedName
        }
    }
}

extension ListContext {
    static func place(_ place: GalleryListKind, heading: ListHeading = .list) -> ListContext {
        ListContext(
            kind: .place(place), title: place.title,
            rankedChoices: place == .toplists ? RankedChoice.periods : [], heading: heading
        )
    }

    static func place(_ place: GalleryListKind, embedsInStart: Bool) -> ListContext {
        .place(place, heading: embedsInStart ? .header : .list)
    }

    static let top = ListContext(
        kind: .place(.toplists), title: L10n.Localizable.Shell.Tab.top,
        rankedChoices: RankedChoice.popularAndPeriods
    )

    var signInKind: ListSignInState.Kind? {
        switch kind {
        case .place(.watched), .scopedSearch(.watched, _): .watched
        case .folder, .scopedSearch(.favorites, _): .favorites
        default: nil
        }
    }

    var searchScope: SearchScope {
        switch kind {
        case .place(.watched), .scopedSearch(.watched, _): .watched
        case .folder, .scopedSearch(.favorites, _): .favorites
        default: .everywhere
        }
    }
}

extension GalleryListKind {
    var title: String {
        switch self {
        case .frontpage: L10n.Localizable.FrontpageView.Title.frontpage
        case .popular: L10n.Localizable.PopularView.Title.popular
        case .watched: L10n.Localizable.WatchedView.Title.watched
        case .toplists: L10n.Localizable.ToplistsView.Title.toplists
        case .history: L10n.Localizable.HistoryView.Title.history
        case .favorites: L10n.Localizable.Shell.Place.favorites
        }
    }

    var systemImage: String {
        switch self {
        case .frontpage: "house"
        case .popular: "flame"
        case .watched: "eye"
        case .toplists: "crown"
        case .history: "clock"
        case .favorites: "heart"
        }
    }
}

// MARK: - Controls & Bar Control

nonisolated struct ListControls: Equatable, Sendable {
    var menu: ListMenuControls
    var primary: ListPrimaryControl?
    var isFinding = false

    @MainActor
    var barControl: BarControl {
        switch primary {
        case .filter(let summary):
            .button(
                systemImage: "line.3.horizontal.decrease", title: L10n.Localizable.FiltersView.Title.filters,
                narrowing: summary.isDefault ? nil : summary.longText
            )
        case .sort(let picker):
            .menu(systemImage: picker.systemImage, title: picker.title, controls: ListMenuControls(sort: picker))
        case nil:
            .menu(systemImage: "ellipsis", title: L10n.Localizable.List.Action.more, controls: menu)
        }
    }
}

nonisolated enum ListPrimaryControl: Equatable, Sendable {
    case filter(FilterSummary)
    case sort(ListMenuPicker)
}

nonisolated enum BarControl: Equatable, Sendable {
    case button(systemImage: String, title: String, narrowing: String?)
    case menu(systemImage: String, title: String, controls: ListMenuControls)
}

nonisolated enum BarAction: Hashable, Sendable {
    case primary
    case menu(ListMenuAction)
}

struct ListHeadingControl: Equatable {
    let control: ListPrimaryControl
    let perform: (ListMenuAction) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.control == rhs.control
    }
}

extension EnvironmentValues {
    @Entry var listHeadingControl: ListHeadingControl? = nil
}

// MARK: - List Feed & Sources

struct ListFeed {
    enum Phase: Equatable {
        case signedOut(ListSignInState.Kind)
        case loading
        case empty
        case failed(AppError)
        case content
    }

    enum Footer: Equatable {
        case more, loading, failed, end
    }

    let source: any ListFeedSource
    let signIn: ListSignInState.Kind?
    private(set) var surroundingRefresh: RefreshAction?

    init(_ source: any ListFeedSource, signIn: ListSignInState.Kind? = nil) {
        self.source = source
        self.signIn = signIn
    }

    func refreshing(with refresh: RefreshAction?) -> ListFeed {
        var feed = self
        feed.surroundingRefresh = refresh
        return feed
    }

    var entries: [GalleryEntry] { source.feedEntries }
    var phase: Phase { source.feedPhase(signIn: signIn) }
    var staleError: AppError? { source.feedStaleError }
    var footer: Footer { source.feedFooter }
    var pageStarts: [PageStart] { source.feedPageStarts }

    var findText: String {
        get { source.feedFindText }
        nonmutating set { source.feedFindText = newValue }
    }

    func refresh() async {
        await Self.refresh(source: source, surrounding: surroundingRefresh)
    }

    static func refresh(source: (any ListFeedSource)?, surrounding: RefreshAction?) async {
        guard let source else { return }
        guard let surrounding else { return await source.feedRefresh() }
        async let surroundings: Void = surrounding()
        await source.feedRefresh()
        await surroundings
    }

    func retry() { source.feedRetry() }
    func loadNextPageAhead() { if footer != .failed { source.feedLoadNextPage() } }
    func retryNextPage() { source.feedRetryNextPage() }
    func reload() { source.feedReload() }
    func refreshReadingProgress() async { await source.feedRefreshReadingProgress() }
}

protocol ListFeedSource: AnyObject {
    var feedEntries: [GalleryEntry] { get }
    func feedPhase(signIn: ListSignInState.Kind?) -> ListFeed.Phase
    var feedStaleError: AppError? { get }
    var feedFooter: ListFeed.Footer { get }
    var feedPageStarts: [PageStart] { get }
    var feedFindText: String { get set }
    var feedLoadTrigger: ListFeedTrigger { get }
    var feedNextPageTrigger: ListFeedTrigger { get }
    func feedLoad() async
    func feedLoadNextPage()
    func feedRefresh() async
    func feedRetry()
    func feedRetryNextPage()
    func feedReload()
    func feedRefreshReadingProgress() async
}

enum ListFeedTrigger: Hashable {
    case load(GalleryListModel.LoadTrigger)
    case page(GalleryListModel.PaginationTrigger)
    case history(HistoryModel.Query)
    case count(Int)
}

extension GalleryListModel: ListFeedSource {
    var feedEntries: [GalleryEntry] { visibleEntries }

    func feedPhase(signIn: ListSignInState.Kind?) -> ListFeed.Phase {
        if needsLogin { return .signedOut(signIn ?? .favorites) }
        if !entries.isEmpty { return .content }
        switch loadingState {
        case .failed(.notFound): return .empty
        case .failed(let error): return .failed(error)
        case .idle, .loading: return .loading
        }
    }

    var feedStaleError: AppError? { entries.isEmpty ? nil : loadingState.failed }

    var feedFooter: ListFeed.Footer {
        switch footerPhase {
        case .idle: .more
        case .loading: .loading
        case .failed: .failed
        case .end: .end
        }
    }

    var feedPageStarts: [PageStart] { titleFilter.isEmpty ? pageStarts : [] }

    var feedFindText: String {
        get { titleFilter }
        set { titleFilter = newValue }
    }

    var feedLoadTrigger: ListFeedTrigger { .load(loadTrigger) }
    var feedNextPageTrigger: ListFeedTrigger { .page(paginationTrigger) }
    func feedLoad() async { await loadIfNeeded() }
    func feedLoadNextPage() { loadMore() }
    func feedRefresh() async { await refresh() }
    func feedRetry() { retry() }
    func feedRetryNextPage() { retryLoadMore() }
    func feedReload() { reload() }
    func feedRefreshReadingProgress() async { await refreshReadingProgress() }
}

extension HistoryModel: ListFeedSource {
    var feedEntries: [GalleryEntry] { entries }

    func feedPhase(signIn: ListSignInState.Kind?) -> ListFeed.Phase {
        switch loadingState {
        case .loading: .loading
        case .failed(let error): .failed(error)
        case .idle: isHistoryEmpty ? .empty : .content
        }
    }

    var feedStaleError: AppError? { nil }
    var feedFooter: ListFeed.Footer { hasMore ? .loading : .end }
    var feedPageStarts: [PageStart] { [] }

    var feedFindText: String {
        get { titleFilter }
        set { titleFilter = newValue }
    }

    var feedLoadTrigger: ListFeedTrigger { .history(query) }
    var feedNextPageTrigger: ListFeedTrigger { .count(entries.count) }
    func feedLoad() async { await observe() }
    func feedLoadNextPage() { loadMore() }
    func feedRefresh() async { await refresh() }
    func feedRetry() { Task { await refresh() } }
    func feedRetryNextPage() { loadMore() }
    func feedReload() { Task { await refresh() } }
    func feedRefreshReadingProgress() async { await refresh() }
}

// MARK: - Pagination Helpers & Quantized End Watch

extension View {
    func loadsNextPage(of feed: ListFeed) -> some View {
        modifier(NextPageLoader(feed: feed))
    }

    func loadsNextPageAhead(of feed: ListFeed, with prefetcher: ListPrefetcher) -> some View {
        onScrollPhaseChange { _, phase in
            if phase.isScrolling { prefetcher.scrolled { feed.loadNextPageAhead() } }
        }
    }

    func loadsList(_ feed: ListFeed) -> some View {
        modifier(ListLoader(feed: feed))
    }
}

private struct NextPageLoader: ViewModifier {
    let feed: ListFeed

    func body(content: Content) -> some View {
        content.task(id: feed.source.feedNextPageTrigger) { feed.source.feedLoadNextPage() }
    }
}

private struct ListLoader: ViewModifier {
    let feed: ListFeed

    func body(content: Content) -> some View {
        content.task(id: feed.source.feedLoadTrigger) { await feed.source.feedLoad() }
    }
}

/// Detects when a lazy grid approaches within one viewport of its end. Uses a quantized `Sample`
/// so `onScrollGeometryChange` callbacks stay silent while scrolling away from the end.
final class ListEndWatch {
    nonisolated enum Sample: Equatable, Sendable {
        case away
        case near(contentHeight: Int)
    }

    private var asked: Int = 0

    nonisolated static func sample(_ geometry: ScrollGeometry) -> Sample {
        let content = geometry.contentSize.height
        let bottom = geometry.contentOffset.y + geometry.containerSize.height
        guard geometry.contentOffset.y > 0, content > 0, content - bottom < geometry.containerSize.height else {
            return .away
        }
        return .near(contentHeight: Int(content.rounded()))
    }

    func isReached(_ sample: Sample) -> Bool {
        guard case .near(let contentHeight) = sample else { return false }
        if contentHeight < asked { asked = 0 }
        guard contentHeight > asked else { return false }
        asked = contentHeight
        return true
    }

    func isReached(_ geometry: ScrollGeometry) -> Bool {
        isReached(Self.sample(geometry))
    }

    func reset() {
        asked = 0
    }
}
