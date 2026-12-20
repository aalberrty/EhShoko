import EhCore
import EhFeatures
import SwiftUI

/// Ledger's library: All Favorites row plus the ten-folder grid; tapping pushes that folder's list.
struct LedgerLibraryView: View {
    let model: FavoritesModel

    @State private var counts: FavoriteFolderCounts
    @State private var reselection: Int?

    @Environment(AccountSession.self) private var accountSession
    @Environment(AppRouter.self) private var appRouter
    @Environment(StackRouter.self) private var stack
    @Environment(\.chrome) private var chrome
    @Environment(\.look) private var look

    init(model: FavoritesModel) {
        self.model = model
        _counts = State(initialValue: FavoriteFolderCounts(library: model))
    }

    var body: some View {
        let isSignedIn = accountSession.isLoggedIn
        Group {
            if isSignedIn {
                // Capture `[weak counts]` only: UIKit keeps the refresh control's action after pop.
                LedgerLibraryPage(showsTitle: hasTitle, open: open) { [weak counts = counts] in
                    await counts?.refresh()
                }
            } else {
                ListSignInState(kind: .favorites)
                    .ledgerBarTitle(hasTitle ? L10n.Localizable.Shell.Place.favorites : nil, isAlwaysVisible: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { look.background.ignoresSafeArea() }
        .task(id: isSignedIn) { await counts.loadIfUnknown() }
        .onChange(of: appRouter.rootReselectionCount(for: .library)) { _, count in reselection = count }
        .task(id: reselection) {
            if reselection != nil { await counts.refresh() }
        }
    }

    private var hasTitle: Bool { chrome.bar != .tabs }

    private func open(_ folder: Int) {
        _ = model.list(for: folder)
        stack.push(.favoritesFolder(folder, library: model))
    }
}

private struct LedgerLibraryPage: View {
    let showsTitle: Bool
    let open: (Int) -> Void
    let refresh: () async -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if showsTitle {
                    LedgerTitle(L10n.Localizable.Shell.Place.favorites)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)
                }
                LedgerLibraryAllRow { open(-1) }
                    .padding(.top, showsTitle ? 0 : 6)
                LedgerLibraryFolderGrid(open: open)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            .padding(.bottom, 24)
        }
        // Capture only `refresh` so UIKit's retained refresh control cannot retain `open` or `self`.
        .refreshable { [refresh] in await refresh() }
        .ledgerBarTitle(showsTitle ? L10n.Localizable.Shell.Place.favorites : nil)
    }
}

private struct LedgerLibraryAllRow: View {
    let action: () -> Void

    @ScaledMetric(relativeTo: .title3) private var markWidth = LedgerLine.markWidth
    @Environment(UserStore.self) private var userStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.look) private var look

    var body: some View {
        let total = userStore.favoriteTotalCount.map { L10n.Localizable.Start.Ledger.favoritesTotal($0.formatted()) }
        let isStacked = typeSize.isAccessibilitySize
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                LedgerLine(
                    mark: .allFolders, title: L10n.Localizable.Library.All.title, value: isStacked ? nil : total
                )
                if isStacked, let total {
                    Text(total)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(look.secondaryLabel)
                        .padding(.leading, LedgerLine.markColumn(markWidth) + LedgerLine.markSpacing)
                }
            }
            .accessibilityElement(children: .combine)
            .padding(.leading, 20)
            .padding(.trailing, 16)
            .padding(.vertical, isStacked ? 8 : 0)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(LedgerRowButtonStyle())
    }
}

private struct LedgerLibraryFolderGrid: View {
    let open: (Int) -> Void

    @Environment(UserStore.self) private var userStore
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let fitting = [GridItem(.adaptive(minimum: 160), spacing: 6)]
    private static let oneColumn = [GridItem(.flexible())]

    var body: some View {
        LazyVGrid(columns: typeSize >= .xxxLarge ? Self.oneColumn : Self.fitting, spacing: 6) {
            ForEach(userStore.libraryFolders) { folder in
                LedgerFolderCell(folder: folder) { open(folder.index) }
            }
        }
    }
}
