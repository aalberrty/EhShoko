import EhFeatures
import SwiftUI

/// Ledger's library: the folder grid of the Index on its own. A row for every folder at once,
/// then the ten folders with their colours, names and counts; a tap pushes that folder's list,
/// which the list part draws. Signed out, the shared sign-in state.
///
/// Shown for the Library tab's Favourites segment and the place menu's Favourites. Under `tabs`
/// the Library tab draws the title with its switch, so the screen draws none.
///
/// The only request is the folders' counts, once, when nobody has loaded a favourites page this
/// session. They come with All's first page, which goes into the shared model's All list, so
/// Wall's piles or Shelf's All find it loaded if the design changes.
struct LedgerLibraryView: View {
    /// `LibraryScreen`'s model, whose All list holds the counts' page.
    let model: FavoritesModel

    /// The counts request, the Index's too: it asks only while the counts are unknown, so the
    /// library and the Index between them ask once.
    @State private var counts: FavoriteFolderCounts
    /// The Library tab's re-selections seen while this screen showed its root.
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
                // Weakly: the navigation controller keeps the page's refresh control, and with
                // it this action, after the page has gone; a strong capture would keep the counts
                // and the library's model alive.
                LedgerLibraryPage(showsTitle: hasTitle, open: open) { [weak counts = counts] in
                    await counts?.refresh()
                }
            } else {
                ListSignInState(kind: .favorites)
                    // No title on the page: the bar's is always shown.
                    .ledgerBarTitle(hasTitle ? L10n.Localizable.Shell.Place.favorites : nil, isAlwaysVisible: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { look.background.ignoresSafeArea() }
        .task(id: isSignedIn) { await counts.loadIfUnknown() }
        // Re-selecting the Library tab at its root reloads what this screen shows: the counts.
        .onChange(of: appRouter.rootReselectionCount(for: .library)) { _, count in
            reselection = count
        }
        .task(id: reselection) {
            if reselection != nil { await counts.refresh() }
        }
    }

    private var hasTitle: Bool {
        chrome.bar != .tabs
    }

    private func open(_ folder: Int) {
        _ = model.list(for: folder)
        stack.push(.favoritesFolder(folder, library: model))
    }
}
