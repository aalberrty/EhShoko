import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// The signed-in library: "1,284 galleries in 10 folders" under the bar's title, then the
/// eleven piles, three across on a phone and five on a wider screen
/// (`wall.md` section 7, `mockups/wall/06-library-light`).
///
/// It draws the first page of All favourites that `list` holds, and the folders opened this
/// session. Before the page is here the piles are placeholders, already named, since the
/// names are stored; a first page that failed is the shared error view in place of the piles.
struct WallLibraryPage: View {
    /// All favourites, the shared model's; `nil` until the library has chosen it.
    let list: GalleryListModel?
    /// The galleries of each folder opened this session, by folder; their piles take their
    /// covers from these rather than from All's page.
    let folders: [Int: [GalleryEntry]]
    /// The total under the bar's title. Off under `tabs`, where the screen has no title.
    let showsSummary: Bool
    /// A folder's list; `WallPile.allFolders` is every folder.
    let open: (Int) -> Void

    @Environment(UserStore.self) private var userStore
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The grid's width, which sets the number of columns and the piles' size.
    @State private var width: CGFloat = 0

    var body: some View {
        let hasEntries = list?.entries.isEmpty == false
        let error = list?.loadingState.failed
        // One branch for the placeholders and the piles, so the page arriving keeps the
        // scroll view and fills the same piles. A page with no favourites at all comes back
        // as "not found" and is shown as piles with nothing in them.
        if let error, !hasEntries, error != .notFound {
            ListFailedState(error: error) { list?.retry() }
        } else {
            piles(isLoaded: hasEntries || error != nil, isOffline: hasEntries && error?.isNetworkError == true)
        }
    }

    /// `isOffline`: a reload failed while the earlier page is still shown.
    private func piles(isLoaded: Bool, isOffline: Bool) -> some View {
        let covers = WallPileCovers.covers(in: list?.entries ?? [], folders: folders)
        let columns = columnCount
        let metrics = WallPileMetrics(
            columnWidth: columnWidth(columns), nameLines: typeSize.isAccessibilitySize ? 2 : 1
        )
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if showsSummary {
                    WallLibrarySummary()
                        .padding(.horizontal, 20)
                        .padding(.bottom, 4)
                }
                if isOffline {
                    ListOfflineBanner(form: .card) { list?.retry() }
                        .padding(.horizontal, Self.margin)
                        .padding(.vertical, 8)
                }
                LazyVGrid(columns: Self.columns(columns), spacing: 16) {
                    ForEach(pileValues(covers, isLoaded: isLoaded)) { pile in
                        Button {
                            open(pile.folder)
                        } label: {
                            WallPileView(pile: pile, metrics: metrics).equatable()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.top, 4)
            }
            .padding(.bottom, 24)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .refreshable { await list?.refresh() }
    }

    /// All, then the ten folders in the site's order. Names are the site's, stored from the
    /// last favourites page; counts are absent until a page has been loaded this session. A
    /// folder opened this session has its own page, so its pile is complete without All's.
    ///
    /// A cover in two piles (All's newest are also their folders' newest) is loaded and
    /// decoded once: `CoverImage` joins the two views' requests.
    private func pileValues(_ covers: [Int: [URL]], isLoaded: Bool) -> [WallPile] {
        userStore.shortLibraryFolders.map { folder in
            WallPile(
                folder: folder.index, name: folder.name, count: folder.count?.formatted(),
                cards: WallPileCovers.cards(
                    covers[folder.index] ?? [], isLoaded: isLoaded || folders[folder.index] != nil
                )
            )
        }
    }

    // MARK: Columns

    /// Three across on a phone, five where there is room (an iPad, a phone on its side). At
    /// accessibility text sizes one on a phone and three on a wider screen, as Ledger's
    /// library does, so that a name keeps its words.
    private var columnCount: Int {
        let isWide = width >= Self.wideWidth
        switch (isWide, typeSize.isAccessibilitySize) {
        case (false, false): return 3
        case (false, true): return 1
        case (true, false): return 5
        case (true, true): return 3
        }
    }

    private func columnWidth(_ columns: Int) -> CGFloat {
        guard width > 0 else { return 0 }
        let gaps = Self.columnSpacing * CGFloat(columns - 1)
        return (width - 2 * Self.margin - gaps) / CGFloat(columns)
    }

    private static func columns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: columnSpacing, alignment: .top), count: count)
    }

    private static let margin: CGFloat = 12
    private static let columnSpacing: CGFloat = 4
    /// Five piles of the drawn size and their gaps.
    private static let wideWidth: CGFloat = 600
}

/// "1,284 galleries in 10 folders", 14 pt secondary, under the bar's large title. A line of
/// its own height while the counts are unknown, so the piles do not move when they come.
private struct WallLibrarySummary: View {
    @Environment(UserStore.self) private var userStore
    @Environment(\.look) private var look

    var body: some View {
        let counts = userStore.favoriteFolderCounts
        let summary = userStore.favoriteTotalCount.map { L10n.Localizable.Library.summary($0.formatted(), counts.count) }
        Text(summary ?? " ")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(look.secondaryLabel)
            .lineLimit(2)
            .accessibilityHidden(summary == nil)
    }
}
