import EhFeatures
import SwiftUI

// The groups shown before anything is typed (`shelf.md` section 6). Each is absent when it
// has nothing to show. Tapping a quick search or a recent search searches it at once, as the
// old app did.

/// "Quick searches" with Edit, over the chips. Shown while typing too.
struct ShelfQuickSearches: View {
    let model: SearchSurfaceModel

    @Environment(\.look) private var look

    var body: some View {
        let keywords = model.root.quickSearchKeywords
        if !keywords.isEmpty {
            ShelfSearchHeading(title: L10n.Localizable.SearchView.Section.Title.quickSearch) {
                EditLink(action: model.root.showQuickSearch)
            }
            QuickSearchChips(keywords: keywords, height: 34, ground: look.surface, margin: 20)
                .shelfSearchRow(insets: EdgeInsets())
        }
    }
}

/// "Recent" with Clear, over the searches made from the search field, newest first: ten, or
/// twenty on regular width, as the old app showed. A row can be swiped away.
struct ShelfRecentSearches: View {
    let model: SearchSurfaceModel

    @Environment(\.searchFieldController) private var field
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let keywords = Array(model.root.historyKeywords.prefix(sizeClass == .regular ? 20 : 10))
        if !keywords.isEmpty {
            ShelfSearchHeading(title: L10n.Localizable.Search.Group.recent) {
                Button(L10n.Localizable.ConfirmationDialog.Button.clear) {
                    Task { await model.clearRecentSearches() }
                }
            }
            ForEach(keywords, id: \.self) { keyword in
                Button { field.search(keyword) } label: {
                    ShelfRecentSearchRow(keyword: keyword)
                }
                .shelfSearchRow(separator: .row(isLast: keyword == keywords.last))
            }
            .onDelete { offsets in
                let removed = offsets.map { keywords[$0] }
                Task {
                    for keyword in removed {
                        await model.removeRecentSearch(keyword)
                    }
                }
            }
        }
    }
}

private struct ShelfRecentSearchRow: View {
    let keyword: String

    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(look.secondaryLabel)
                .accessibilityHidden(true)
            Text(keyword)
                .lookSyntaxDesign()
                .foregroundStyle(look.label)
                .lineLimit(1)
                .truncationMode(.middle)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
}

struct ShelfRecentlySeen: View {
    let model: SearchSurfaceModel

    var body: some View {
        let galleries = model.root.recentGalleries
        if !galleries.isEmpty {
            ShelfSearchHeading(title: L10n.Localizable.SearchView.Section.Title.recentlySeen)
            RecentlySeenCovers(galleries: galleries)
                .shelfSearchRow(insets: EdgeInsets(top: 4, leading: 0, bottom: 16, trailing: 0))
        }
    }
}
