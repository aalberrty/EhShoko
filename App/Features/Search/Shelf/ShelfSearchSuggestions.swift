import EhFeatures
import SwiftUI

/// While typing: "Suggestions", then "Search titles for “gla”", which submits the text as
/// typed, then the tags for the word at the caret (`shelf.md` section 6). Choosing a tag turns
/// the word into its token.
///
/// Tag rows come only with the tags extension, its suggestion setting and a dictionary, as
/// before; without them the titles row stands alone.
struct ShelfSearchSuggestions: View {
    let model: SearchSurfaceModel

    @Environment(\.searchFieldController) private var field

    /// The column of the namespaces and the titles row's symbol, at the default text size.
    static let leadWidth: CGFloat = 72

    var body: some View {
        let rows = TagSuggestionRowContent.rows(for: model.suggestions.suggestions)
        ShelfSearchHeading(title: L10n.Localizable.Search.suggestions)
        SearchTitlesButton(model: model)
            .labelStyle(ShelfSearchTitlesLabelStyle())
            .shelfSearchRow(separator: .row(isLast: rows.isEmpty))
        ForEach(rows) { row in
            Button { field.accept(row.item) } label: {
                TagSuggestionRow(row: row, leadWidth: Self.leadWidth)
                    .shelfSuggestionFrame()
            }
            .shelfSearchRow(separator: .row(isLast: row.id == rows.last?.id))
        }
    }
}

/// The titles row in the tag rows' columns: its symbol where they have the namespace, its
/// words where they have the tag, in the label colour rather than the list's tint.
private struct ShelfSearchTitlesLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        ShelfSearchTitlesLabel(icon: configuration.icon, title: configuration.title)
    }
}

private struct ShelfSearchTitlesLabel<Icon: View, Title: View>: View {
    let icon: Icon
    let title: Title

    @Environment(\.look) private var look

    var body: some View {
        SearchColumns(leadWidth: ShelfSearchSuggestions.leadWidth) {
            icon.foregroundStyle(look.secondaryLabel)
        } main: {
            title.foregroundStyle(look.label)
        }
        .shelfSuggestionFrame()
    }
}

private extension View {
    func shelfSuggestionFrame() -> some View {
        frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .contentShape(.rect)
    }
}
