import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Unprefixed gallery list switch point owning models, actions, sheets, reader cover, and load
/// lifecycle above `ListDesignSwitch` so switching list designs retains loaded content.
struct GalleryListScreen<Header: View>: View {
    private let context: ListContext
    private let favorites: FavoritesModel?
    private let history: HistoryModel?
    private let header: Header

    init(context: ListContext, @ViewBuilder header: () -> Header) {
        self.context = context
        favorites = nil
        history = nil
        self.header = header()
    }

    init(context: ListContext, favorites: FavoritesModel, @ViewBuilder header: () -> Header) {
        self.context = context
        self.favorites = favorites
        history = nil
        self.header = header()
    }

    init(context: ListContext, history: HistoryModel, @ViewBuilder header: () -> Header) {
        self.context = context
        favorites = nil
        self.history = history
        self.header = header()
    }

    #if DEBUG || HARNESS
    @Environment(\.listFixtures) private var fixtures
    #endif

    var body: some View {
        #if DEBUG || HARNESS
        if let fixtures {
            FixtureListHost(context: context, fixture: fixtures.fixture(for: context), header: header)
        } else {
            list
        }
        #else
        list
        #endif
    }

    @ViewBuilder
    private var list: some View {
        switch context.kind {
        case .place(.history):
            if let history {
                HistoryListHost(context: context, history: history, header: header)
            } else {
                OwnedHistoryListHost(context: context, header: header)
            }
        case .place(.toplists):
            RankedListHost(context: context, header: header)
        case .search(let keyword, let recordsHistory):
            SearchListHost(context: context, keyword: keyword, recordsHistory: recordsHistory, header: header)
                .id(context.kind)
        case .folder(let folder):
            if let favorites {
                FolderListHost(context: context, favorites: favorites, folder: folder, header: header)
            } else {
                OwnedFolderListHost(context: context, folder: folder, header: header)
                    .id(context.kind)
            }
        case .place, .scopedSearch:
            PlainListHost(context: context, header: header)
                .id(context.kind)
        }
    }
}

extension GalleryListScreen where Header == EmptyView {
    init(context: ListContext) {
        self.init(context: context) { EmptyView() }
    }

    init(context: ListContext, favorites: FavoritesModel) {
        self.init(context: context, favorites: favorites) { EmptyView() }
    }

    init(context: ListContext, history: HistoryModel) {
        self.init(context: context, history: history) { EmptyView() }
    }
}

struct ListDesignInput {
    let context: ListContext
    let feed: ListFeed
    let controls: ListControls
    let perform: (ListMenuAction) -> Void
    let actions: GalleryActionsModel
}

private struct ListDesignSwitch<Header: View>: View {
    let input: ListDesignInput
    let header: Header
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        switch settings.designList {
        case .shelf: ShelfListView(input: input) { header }
        case .wall: WallListView(input: input) { header }
        case .ledger: LedgerListView(input: input) { header }
        }
    }
}

// MARK: - Shared List Host

/// Wraps every list design with sheets, reader cover, feedback HUD, and reselection reloads.
/// Isolates `ListHeadingControlModifier` and `ListActionsObserver` so `ListHost.body` never
/// subscribes to `feed.phase`, `entries`, `actions.favoriteChanges`, or `actions.readingRequest`.
struct ListHost<Header: View>: View {
    let context: ListContext
    let feed: ListFeed
    let menu: ListMenuControls
    var primary: ListPrimaryControl?
    var filterRange: FilterRange?
    var performOwn: (ListMenuAction) -> Void
    let header: Header

    @State private var actions = GalleryActionsModel()
    @State private var sheet: ListSheet?
    @State private var isFinding: Bool
    @State private var selectionActions = 0
    @Environment(StackRouter.self) private var stack
    @Environment(AppRouter.self) private var appRouter
    @Environment(\.openGallery) private var openGallery
    @Environment(\.chrome) private var chrome
    @Environment(\.refresh) private var surroundingRefresh
    @Environment(\.tabsBarRootReselections) private var rootReselections

    init(
        context: ListContext, feed: ListFeed, menu: ListMenuControls,
        primary: ListPrimaryControl? = nil, filterRange: FilterRange? = nil,
        performOwn: @escaping (ListMenuAction) -> Void = { _ in }, header: Header
    ) {
        self.context = context
        self.feed = feed
        self.menu = menu
        self.primary = primary
        self.filterRange = filterRange
        self.performOwn = performOwn
        self.header = header
        _isFinding = State(initialValue: !feed.findText.isEmpty)
    }

    private enum ListSheet: Identifiable {
        case filters(FilterRange)
        case quickSearch

        var id: Int {
            switch self {
            case .filters(let range): range.rawValue
            case .quickSearch: -1
            }
        }
    }

    var body: some View {
        let controls = ListControls(menu: menu, primary: primary, isFinding: isFinding)
        let shown = feed.refreshing(with: surroundingRefresh)
        let input = ListDesignInput(
            context: context, feed: shown, controls: controls, perform: perform, actions: actions
        )
        ListDesignSwitch(input: input, header: header)
            .environment(actions)
            .modifier(ListHeadingControlModifier(
                heading: context.heading, barHoldsPrimaryControl: chrome.barHoldsPrimaryControl,
                primary: primary, feed: shown, perform: perform
            ))
            .loadsList(shown)
            .barControl(controls.barControl) { action in
                switch action {
                case .primary: perform(.filters)
                case .menu(let action): perform(action)
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .filters(let range):
                    FiltersSheet(range: range)
                case .quickSearch:
                    QuickSearchSheet { word in
                        self.sheet = nil
                        stack.push(SearchSurfaceModel.route(for: word, in: context.searchScope))
                    }
                }
            }
            .modifier(ListActionsObserver(
                actions: actions, feed: shown, openGallery: openGallery, stack: stack, appRouter: appRouter
            ))
            .galleryActionsFeedback(actions)
            .onChange(of: rootReselections) {
                if !chrome.isSidePane, !chrome.isSheet { feed.reload() }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: sheet?.id) { _, sheet in sheet != nil }
            .sensoryFeedback(.selection, trigger: selectionActions)
    }

    private func perform(_ action: ListMenuAction) {
        switch action {
        case .filters:
            if let filterRange { sheet = .filters(filterRange) }
        case .quickSearch:
            sheet = .quickSearch
        case .find:
            selectionActions += 1
            isFinding.toggle()
            if !isFinding { feed.findText = "" }
        case .reload:
            selectionActions += 1
            feed.reload()
        case .sort, .period, .nextPage, .previousPage, .jumpToPage:
            selectionActions += 1
            performOwn(action)
        case .clear:
            performOwn(action)
        }
    }
}

/// Isolated observer for context-menu actions so favoriting or opening the reader never rebuilds `ListHost`.
private struct ListActionsObserver: ViewModifier {
    let actions: GalleryActionsModel
    let feed: ListFeed
    let openGallery: GalleryOpener
    let stack: StackRouter
    let appRouter: AppRouter

    @State private var lastRead: Gallery?

    func body(content: Content) -> some View {
        content
            .readerCover(
                item: readingRequest, source: { .row(gid: $0.gallery.gid) }, onExit: leaveReader,
                onDismiss: { Task { await feed.refreshReadingProgress() } }
            )
            .onChange(of: actions.readingRequest) { _, request in
                if let request { lastRead = request.gallery }
            }
            .onChange(of: actions.favoriteChanges) { _, changes in
                (feed.source as? GalleryListModel)?.applyFavoriteChanges(changes)
            }
    }

    private var readingRequest: Binding<ReadingRequest?> {
        Binding(get: { actions.readingRequest }, set: { actions.readingRequest = $0 })
    }

    private func leaveReader(_ exit: ReaderExit) {
        switch exit {
        case .gallery:
            if let lastRead { openGallery(lastRead) }
        case .comments:
            if let lastRead { openGallery(lastRead, intent: .comments(scrollTo: nil)) }
        case .search(let keyword):
            stack.push(.search(keyword: keyword))
        case .signIn:
            appRouter.presentSignIn()
        }
    }
}

/// Child modifier so only embedded-header lists observe `feed.phase`, keeping `ListHost.body`
/// completely isolated from list data loads and pagination.
private struct ListHeadingControlModifier: ViewModifier {
    let heading: ListHeading
    let barHoldsPrimaryControl: Bool
    let primary: ListPrimaryControl?
    let feed: ListFeed
    let perform: (ListMenuAction) -> Void

    func body(content: Content) -> some View {
        content.environment(\.listHeadingControl, control)
    }

    private var control: ListHeadingControl? {
        guard heading == .header, !barHoldsPrimaryControl, let primary else { return nil }
        switch feed.phase {
        case .signedOut, .failed: return nil
        case .loading, .empty, .content: return ListHeadingControl(control: primary, perform: perform)
        }
    }
}

// MARK: - Harness Fixtures

#if DEBUG || HARNESS
struct ListFixture {
    let source: any ListFeedSource
    let menu: ListMenuControls
    let primary: ListPrimaryControl?
}

protocol ListFixtureProvider: AnyObject, Sendable {
    func fixture(for context: ListContext) -> ListFixture
}

extension EnvironmentValues {
    @Entry var listFixtures: (any ListFixtureProvider)? = nil
}

private struct FixtureListHost<Header: View>: View {
    let context: ListContext
    let fixture: ListFixture
    let header: Header

    var body: some View {
        ListHost(
            context: context, feed: ListFeed(fixture.source, signIn: context.signInKind), menu: fixture.menu,
            primary: fixture.primary, filterRange: .global, header: header
        )
    }
}
#endif
