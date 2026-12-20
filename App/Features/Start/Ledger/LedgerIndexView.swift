import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Ledger's Index: Continue, lists, favourites folders, and saved searches — phone page or iPad sidebar.
struct LedgerIndexView: View {
    @State private var model = LedgerIndexModel()
    @State private var editsQuickSearches = false
    @State private var hud: HUDConfiguration?

    @Environment(\.chrome) private var chrome
    @Environment(AccountSession.self) private var accountSession
    @Environment(AppRouter.self) private var appRouter
    @Environment(StackRouter.self) private var stack
    @Environment(\.openURL) private var openURL
    @Environment(\.openContinueReader) private var openContinueReader

    private static let pasteControl = BarControl.button(
        systemImage: "doc.on.clipboard", title: L10n.Localizable.Search.Link.title, narrowing: nil
    )

    var body: some View {
        let navigation = LedgerIndexNavigation(
            appRouter: appRouter, stack: stack, openContinueReader: openContinueReader
        )
        Group {
            if chrome.isLeadingColumn {
                LedgerIndexColumn(model: model, navigation: navigation) { editsQuickSearches = true }
            } else {
                LedgerIndexPage(model: model, navigation: navigation) { editsQuickSearches = true }
            }
        }
        .startAccountButton()
        .barControl(Self.pasteControl) { _ in Task { await openPastedLink() } }
        .sheet(isPresented: $editsQuickSearches) {
            QuickSearchSheet { keyword in
                editsQuickSearches = false
                navigation.run(keyword)
            }
        }
        .hud($hud)
        .task { await model.observeHistoryCount() }
        .task { await model.observeQuickSearches() }
        .task(id: accountSession.isLoggedIn) { await model.folderCounts.loadIfUnknown() }
        .onAppear { PerformanceSignposts.contentShown("index") }
    }

    private func openPastedLink() async {
        if let link = await model.pastedGalleryLink() {
            openURL(link)
        } else {
            hud = .error(caption: L10n.Localizable.Hud.Error.noLink)
        }
    }
}

// MARK: - Navigation & Items

struct LedgerIndexNavigation {
    let appRouter: AppRouter
    let stack: StackRouter
    let openContinueReader: ContinueReaderOpener

    func open(_ kind: GalleryListKind) { appRouter.go(to: .list(kind), start: .ledger) }

    func openFolder(_ index: Int) {
        stack.closeSidePane()
        stack.path = [.favoritesFolder(index)]
    }

    func run(_ keyword: String) {
        stack.push(SearchSurfaceModel.route(for: keyword, in: .everywhere))
    }

    func continueReading(_ item: ContinueItem) { openContinueReader(item, from: .card) }
    func signIn() { appRouter.presentSignIn() }

    func choose(_ place: LedgerIndexPlace) {
        switch place {
        case .list(let kind): open(kind)
        case .folder(let index): openFolder(index)
        }
    }
}

struct LedgerIndexListItem: Identifiable, Equatable {
    let kind: GalleryListKind
    let value: String?

    var id: GalleryListKind { kind }

    static func items(
        frontPage: FilterSummary? = nil, watched: FilterSummary? = nil,
        isSignedIn: Bool, historyCount: Int?
    ) -> [Self] {
        func summary(_ filter: FilterSummary?) -> String? {
            guard let filter, !filter.isDefault else { return nil }
            return filter.shortText
        }
        return [
            Self(kind: .frontpage, value: summary(frontPage)),
            Self(kind: .popular, value: nil),
            Self(kind: .watched, value: isSignedIn ? summary(watched) : L10n.Localizable.Start.Ledger.signIn),
            Self(kind: .toplists, value: nil),
            Self(kind: .history, value: historyCount.map { $0.formatted() }),
        ]
    }
}

// MARK: - Phone Page

private struct LedgerIndexPage: View {
    let model: LedgerIndexModel
    let navigation: LedgerIndexNavigation
    let editQuickSearches: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                LedgerTitle(L10n.Localizable.Shell.Place.index)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                LedgerIndexPageContinue(navigation: navigation)
                LedgerIndexPageLists(model: model, navigation: navigation)
                LedgerIndexPageFavorites(navigation: navigation)
                LedgerIndexPageQuickSearches(model: model, navigation: navigation, edit: editQuickSearches)
            }
            .padding(.bottom, 24)
        }
        .background { look.background.ignoresSafeArea() }
        .refreshable { [weak model = model] in await model?.folderCounts.refresh() }
        .ledgerBarTitle(L10n.Localizable.Shell.Place.index)
    }
}

private struct LedgerIndexPageContinue: View {
    let navigation: LedgerIndexNavigation
    @Environment(ContinueModel.self) private var continueModel
    @Environment(\.chrome) private var chrome

    var body: some View {
        if !chrome.continueIsInChrome, let item = continueModel.first {
            LedgerIndexContinueCard(item: item, isCompact: false) { navigation.continueReading(item) }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
        }
    }
}

private struct LedgerIndexPageLists: View {
    let model: LedgerIndexModel
    let navigation: LedgerIndexNavigation
    @Environment(FilterStore.self) private var filterStore
    @Environment(AccountSession.self) private var accountSession

    var body: some View {
        let items = LedgerIndexListItem.items(
            frontPage: FilterSummary(filterStore.globalFilter),
            watched: FilterSummary(filterStore.watchedFilter),
            isSignedIn: accountSession.isLoggedIn, historyCount: model.historyCount
        )
        LedgerIndexSectionHeader(title: L10n.Localizable.Start.Ledger.lists).ledgerIndexPageHeader()
        ForEach(items) { item in
            LedgerIndexPageRow(isLast: item.kind == items.last?.kind) { navigation.open(item.kind) } label: {
                LedgerLine(mark: .symbol(item.kind.systemImage), title: item.kind.title, value: item.value).equatable()
            }
        }
    }
}

private struct LedgerIndexPageFavorites: View {
    let navigation: LedgerIndexNavigation
    @Environment(UserStore.self) private var userStore
    @Environment(AccountSession.self) private var accountSession
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let twoColumns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
    private static let oneColumn = [GridItem(.flexible())]

    var body: some View {
        if accountSession.isLoggedIn {
            let totalLabel = if let count = userStore.favoriteTotalCount {
                "\(L10n.Localizable.Library.all) · \(count.formatted())"
            } else {
                L10n.Localizable.Library.all
            }
            LedgerIndexSectionHeader(title: L10n.Localizable.Shell.Place.favorites) {
                Button { navigation.openFolder(-1) } label: {
                    HStack(spacing: 2) {
                        Text(totalLabel).monospacedDigit()
                        Image(systemName: "chevron.forward").imageScale(.small).fontWeight(.semibold)
                    }
                    .hitAreaOutset()
                }
                .buttonStyle(.borderless)
                .hitAreaOutsetReturned()
            }
            .ledgerIndexPageHeader()
            LazyVGrid(columns: typeSize >= .xxxLarge ? Self.oneColumn : Self.twoColumns, spacing: 6) {
                ForEach(userStore.libraryFolders) { folder in
                    LedgerFolderCell(folder: folder) { navigation.openFolder(folder.index) }.equatable()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
        } else {
            LedgerIndexSectionHeader(title: L10n.Localizable.Shell.Place.favorites).ledgerIndexPageHeader()
            LedgerIndexPageRow(isLast: true, action: navigation.signIn) {
                LedgerLine(mark: .symbol("person.crop.circle"), title: L10n.Localizable.Start.Ledger.signInFavorites)
                    .equatable()
            }
        }
    }
}

private struct LedgerIndexPageQuickSearches: View {
    let model: LedgerIndexModel
    let navigation: LedgerIndexNavigation
    let edit: () -> Void

    var body: some View {
        let words = model.quickSearches
        LedgerIndexSectionHeader(title: L10n.Localizable.Start.Ledger.quickSearches) {
            if words.isEmpty {
                Button(action: edit) { Text(L10n.Localizable.Common.add).hitAreaOutset() }
                    .buttonStyle(.borderless)
                    .hitAreaOutsetReturned()
            } else {
                EditLink(action: edit)
            }
        }
        .ledgerIndexPageHeader()
        if words.isEmpty {
            LedgerIndexPageRow(isLast: true, action: edit) {
                LedgerLine(
                    mark: .symbol("plus.circle"),
                    title: L10n.Localizable.QuickSearchView.Empty.action
                )
                .equatable()
            }
        } else {
            ForEach(words) { word in
                LedgerIndexPageRow(isLast: word.id == words.last?.id) { navigation.run(word.content) } label: {
                    LedgerLine(
                        mark: .symbol("magnifyingglass"), title: word.content,
                        value: word.name.isEmpty ? nil : word.name, isSyntax: true
                    )
                    .equatable()
                }
            }
        }
    }
}

private struct LedgerIndexPageRow<Label: View>: View {
    let isLast: Bool
    let action: () -> Void
    @ViewBuilder var label: Label

    @ScaledMetric(relativeTo: .title3) private var markWidth = LedgerLine.markWidth
    @Environment(\.look) private var look

    var body: some View {
        Button(action: action) {
            label
                .padding(.leading, 20)
                .padding(.trailing, 16)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(LedgerRowButtonStyle())
        .overlay(alignment: .bottom) {
            if !isLast {
                Rectangle()
                    .fill(look.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 20 + LedgerLine.markColumn(markWidth) + LedgerLine.markSpacing)
            }
        }
    }
}

private extension View {
    func ledgerIndexPageHeader() -> some View {
        padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 4)
    }
}
