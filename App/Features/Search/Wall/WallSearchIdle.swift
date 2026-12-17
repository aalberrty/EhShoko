import EhFeatures
import SwiftUI

// The groups of Wall's surface that do not depend on the typed text. Each is absent when it
// has nothing to show, but for the quick searches' heading. Tapping a quick search or a recent
// search searches it at once.

/// "Quick searches" with Edit, over the chips. Shown before and while typing. With none saved,
/// the heading and Edit stay before anything is typed, so that the first one can be saved here
/// (I40).
struct WallQuickSearches: View {
    let model: SearchSurfaceModel
    let isTyping: Bool

    @Environment(\.look) private var look

    var body: some View {
        let keywords = model.root.quickSearchKeywords
        if !keywords.isEmpty || !isTyping {
            WallSearchHeading(title: L10n.Localizable.SearchView.Section.Title.quickSearch) {
                EditLink(action: model.root.showQuickSearch)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
        }
        if !keywords.isEmpty {
            QuickSearchChips(keywords: keywords, height: 36, ground: look.fill3, margin: 16)
                .padding(.top, 4)
                .padding(.bottom, 10)
        }
    }
}

/// "Recent" with Clear, over the searches made from the search field: ten, or twenty on
/// regular width, the newest nearest the field. A row searches its words; its trailing cross
/// removes it.
struct WallRecentSearches: View {
    let model: SearchSurfaceModel

    @Environment(\.searchFieldController) private var field
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let newestFirst = model.root.historyKeywords.prefix(sizeClass == .regular ? 20 : 10)
        if !newestFirst.isEmpty {
            WallSearchHeading(title: L10n.Localizable.Search.Group.recent) {
                Button(L10n.Localizable.ConfirmationDialog.Button.clear) {
                    Task { await model.clearRecentSearches() }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            ForEach(newestFirst.reversed(), id: \.self) { keyword in
                WallRecentSearchRow(keyword: keyword) {
                    field.search(keyword)
                } remove: {
                    Task { await model.removeRecentSearch(keyword) }
                }
            }
        }
    }
}

private struct WallRecentSearchRow: View {
    let keyword: String
    let search: () -> Void
    let remove: () -> Void

    @Environment(\.look) private var look

    var body: some View {
        Button(action: search) {
            SearchColumns(leadWidth: WallSearchMetrics.leadWidth) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.subheadline)
                    .foregroundStyle(look.secondaryLabel)
                    .accessibilityHidden(true)
            } main: {
                Text(keyword)
                    .lookSyntaxDesign()
                    .foregroundStyle(look.label)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Room for the cross over the row's trailing edge.
            .padding(.trailing, 32)
        }
        .buttonStyle(WallSearchRowStyle())
        .overlay(alignment: .trailing) {
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(look.tertiaryLabel)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.trailing, WallSearchMetrics.rowInset - 14)
            // Read right after the row's words, so it needs no more than its verb.
            .accessibilityLabel(L10n.Localizable.ConfirmationDialog.Button.remove)
        }
    }
}

struct WallRecentlySeen: View {
    let model: SearchSurfaceModel

    var body: some View {
        let galleries = model.root.recentGalleries
        if !galleries.isEmpty {
            WallSearchHeading(title: L10n.Localizable.SearchView.Section.Title.recentlySeen)
            RecentlySeenCovers(galleries: galleries)
                .padding(.bottom, 6)
        }
    }
}
