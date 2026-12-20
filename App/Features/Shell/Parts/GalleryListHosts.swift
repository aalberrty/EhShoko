import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Per-kind model hosts owned above `ListHost` and `ListDesignSwitch` so switching list designs
/// preserves loaded pages and scroll state.
struct PlainListHost<Header: View>: View {
    let context: ListContext
    let header: Header

    @State private var list: GalleryListModel
    @Environment(FilterStore.self) private var filterStore

    init(context: ListContext, header: Header) {
        self.context = context
        self.header = header
        _list = State(initialValue: GalleryListModel(source: Self.source(for: context.kind)))
    }

    var body: some View {
        let range = list.source.filterRange
        let summary = range.map { FilterSummary(filterStore[$0]) }
        ListHost(
            context: context, feed: ListFeed(list, signIn: context.signInKind),
            menu: ListMenuControls(
                filterSummary: summary, quickSearch: context.searchScope != .everywhere,
                find: context.searchScope == .everywhere, reload: true
            ),
            primary: summary.map(ListPrimaryControl.filter), filterRange: range, header: header
        )
    }

    private static func source(for kind: ListKind) -> GalleryListSource {
        switch kind {
        case .place(let place): place.source ?? .frontpage
        case .scopedSearch(.watched, let keyword): .watched(keyword: keyword)
        case .scopedSearch(.favorites, let keyword): .favorites(category: -1, keyword: keyword, sortOrder: nil)
        case .scopedSearch(.everywhere, let keyword): .search(keyword: keyword)
        case .search, .folder: .frontpage
        }
    }
}

struct SearchListHost<Header: View>: View {
    let context: ListContext
    let header: Header

    @State private var model: SearchResultsModel
    @Environment(FilterStore.self) private var filterStore

    init(context: ListContext, keyword: String, recordsHistory: Bool, header: Header) {
        self.context = context
        self.header = header
        _model = State(initialValue: SearchResultsModel(keyword: keyword, recordsHistory: recordsHistory))
    }

    var body: some View {
        let summary = FilterSummary(filterStore[.search])
        ListHost(
            context: context, feed: ListFeed(model.list),
            menu: ListMenuControls(filterSummary: summary, quickSearch: true, reload: true),
            primary: .filter(summary), filterRange: .search, header: header
        )
        .task { await model.start() }
    }
}

struct RankedListHost<Header: View>: View {
    let context: ListContext
    let header: Header

    @State private var toplists = ToplistsModel()
    @State private var popular = GalleryListModel(source: .popular)
    @State private var choice: RankedChoice
    @State private var invalidJumps = 0
    @Environment(FilterStore.self) private var filterStore

    init(context: ListContext, header: Header) {
        self.context = context
        self.header = header
        _choice = State(initialValue: context.rankedChoices.first ?? .period(.yesterday))
    }

    private var list: GalleryListModel { choice == .popular ? popular : toplists.list }

    var body: some View {
        @Bindable var toplists = toplists
        let current = list
        ListHost(
            context: context, feed: ListFeed(current), menu: menu(for: current),
            filterRange: choice == .popular ? .global : nil, performOwn: perform, header: header
        )
        .alert(L10n.Localizable.JumpPageView.Title.jumpPage, isPresented: $toplists.isJumpPagePresented) {
            TextField(text: $toplists.jumpPageText, prompt: Text(verbatim: "1")) { EmptyView() }
                .keyboardType(.numberPad)
            Button(L10n.Localizable.JumpPageView.Button.confirm) {
                if !toplists.confirmJumpPage() { invalidJumps += 1 }
            }
            .disabled(!canJump(toplists.jumpPageText, maximum: current.maximumPage))
            .keyboardShortcut(.defaultAction)
            AlertCancelButton(title: L10n.Localizable.JumpPageView.Button.cancel)
        } message: {
            Text(L10n.Localizable.JumpPageView.Message.range(current.maximumPage))
        }
        .sensoryFeedback(.error, trigger: invalidJumps)
        .onAppear {
            if case .period(let type) = choice { toplists.select(type) }
        }
    }

    private func canJump(_ text: String, maximum: Int) -> Bool {
        guard maximum >= 1, let page = Int(text.trimmingCharacters(in: .whitespaces)) else { return false }
        return (1...maximum).contains(page)
    }

    private func menu(for list: GalleryListModel) -> ListMenuControls {
        let choices = context.rankedChoices
        let period = ListMenuPicker(
            title: context.title, systemImage: "calendar",
            options: choices.enumerated().map { ListMenuPicker.Option(id: $0.offset, title: $0.element.title) },
            selection: choices.firstIndex(of: choice)
        )
        let page = list.canJumpPage
            ? ListMenuPage(title: choice.title, current: list.pageNumber.current + 1, maximum: list.maximumPage) : nil
        return ListMenuControls(
            filterSummary: choice == .popular ? FilterSummary(filterStore[.global]) : nil,
            period: choices.count > 1 ? period : nil, page: page, find: true, reload: true
        )
    }

    private func perform(_ action: ListMenuAction) {
        switch action {
        case .period(let index):
            guard context.rankedChoices.indices.contains(index) else { return }
            choice = context.rankedChoices[index]
            if case .period(let type) = choice { toplists.select(type) }
        case .nextPage:
            list.jumpToPage(String(list.pageNumber.current + 2))
        case .previousPage:
            list.jumpToPage(String(list.pageNumber.current))
        case .jumpToPage:
            toplists.presentJumpPage()
        default:
            break
        }
    }
}

struct FolderListHost<Header: View>: View {
    let context: ListContext
    let favorites: FavoritesModel
    let folder: Int
    let header: Header

    @Environment(\.look) private var look

    var body: some View {
        if let list = favorites.loadedList(for: folder) {
            let orders = FavoritesSortOrder.allCases
            let options = orders.enumerated().map {
                ListMenuPicker.Option(id: $0.offset, title: $0.element.localizedName)
            }
            let sort = ListMenuPicker(
                title: L10n.Localizable.List.sort, systemImage: "arrow.up.arrow.down",
                options: options, selection: list.favoritesSortOrder.flatMap(orders.firstIndex(of:))
            )
            ListHost(
                context: context, feed: ListFeed(list, signIn: .favorites),
                menu: ListMenuControls(sort: sort, quickSearch: true, reload: true), primary: .sort(sort),
                performOwn: { action in
                    if case .sort(let index) = action, orders.indices.contains(index) {
                        favorites.setSortOrder(orders[index], in: folder)
                    }
                },
                header: header
            )
        } else {
            look.background.ignoresSafeArea().task(id: folder) { _ = favorites.list(for: folder) }
        }
    }
}

struct OwnedFolderListHost<Header: View>: View {
    let context: ListContext
    let header: Header
    @State private var favorites: FavoritesModel

    init(context: ListContext, folder: Int, header: Header) {
        self.context = context
        self.header = header
        _favorites = State(initialValue: {
            let model = FavoritesModel()
            model.select(category: folder)
            return model
        }())
    }

    var body: some View {
        FolderListHost(context: context, favorites: favorites, folder: favorites.category, header: header)
    }
}

struct HistoryListHost<Header: View>: View {
    let context: ListContext
    let history: HistoryModel
    let header: Header

    @State private var isClearing = false
    @State private var clears = 0

    var body: some View {
        @Bindable var history = history
        ListHost(
            context: context, feed: ListFeed(history),
            menu: ListMenuControls(find: true, clear: history.canClear && !isClearing),
            performOwn: { if $0 == .clear { history.isClearConfirmationPresented = true } },
            header: header
        )
        .hud(isClearing ? .loading : nil) {}
        .confirmationDialog(
            L10n.Localizable.ConfirmationDialog.Title.clearHistory,
            isPresented: $history.isClearConfirmationPresented, titleVisibility: .visible
        ) {
            Button(L10n.Localizable.ConfirmationDialog.Button.clear, role: .destructive) {
                clears += 1
                Task {
                    isClearing = true
                    defer { isClearing = false }
                    await history.clear()
                }
            }
            .disabled(isClearing)
        }
        .sensoryFeedback(.warning, trigger: clears)
    }
}

struct OwnedHistoryListHost<Header: View>: View {
    let context: ListContext
    let header: Header
    @State private var history = HistoryModel()

    var body: some View {
        HistoryListHost(context: context, history: history, header: header)
    }
}
