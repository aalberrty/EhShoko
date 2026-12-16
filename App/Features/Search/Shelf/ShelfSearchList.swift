import EhFeatures
import SwiftUI

/// What the surface shows above the field (`shelf.md` section 6): the quick searches; before
/// anything is typed, the recent searches and the recently seen galleries, or one line when
/// there is none of the three; while typing, the suggestions.
///
/// A plain list, so a recent search can be swiped away. Each group is a view of its own that
/// reads only its own list, so a page of suggestions redraws the suggestions and nothing
/// else; none of them reads the typed text. Everything here is content: no glass.
struct ShelfSearchList: View {
    let model: SearchSurfaceModel
    let isTyping: Bool

    var body: some View {
        List {
            ShelfQuickSearches(model: model)
            if isTyping {
                ShelfSearchSuggestions(model: model)
            } else {
                ShelfRecentSearches(model: model)
                ShelfRecentlySeen(model: model)
                if hasNothingToShow {
                    SearchHint()
                        .shelfSearchRow()
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Headings are shorter than the system's 44 pt rows; each row sets its own height.
        .environment(\.defaultMinListRowHeight, 0)
    }

    private var hasNothingToShow: Bool {
        let root = model.root
        return root.quickSearchWords.isEmpty && root.historyKeywords.isEmpty && root.recentGalleries.isEmpty
    }
}

/// A group's label: small capitals in the secondary colour, with a link in the tint
/// trailing ("Edit", "Clear"). The line is 44 pt high when it has a link, the link's target.
struct ShelfSearchHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var link: Trailing

    @Environment(\.look) private var look

    private var hasLink: Bool { Trailing.self != EmptyView.self }

    var body: some View {
        SearchHeadingLine {
            Text(title)
                .font(.footnote.weight(.semibold))
                .tracking(0.3)
                .textCase(.uppercase)
                .foregroundStyle(look.secondaryLabel)
        } link: {
            link.font(.subheadline.weight(.medium))
        }
        .frame(maxWidth: .infinity, minHeight: hasLink ? 44 : 30, alignment: .leading)
        .padding(.top, hasLink ? 6 : 14)
        .shelfSearchRow()
    }
}

extension ShelfSearchHeading where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

extension View {
    /// A row of Shelf's search list, which starts 20 pt from the leading edge and ends 16 pt
    /// from the trailing one.
    func shelfSearchRow(
        insets: EdgeInsets = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 16),
        separator: SearchRowSeparator = .none
    ) -> some View {
        searchListRow(insets: insets, separator: separator)
    }
}
