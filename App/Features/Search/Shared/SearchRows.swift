import EhFeatures
import SwiftUI

/// A group's heading: its label, and its link ("Edit", "Clear") trailing on the same line. At
/// accessibility sizes the link goes under the label, so neither is cut short.
struct SearchHeadingLine<Label: View, Link: View>: View {
    @ViewBuilder let label: Label
    @ViewBuilder let link: Link

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                styledLabel
                styledLink
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                styledLabel
                Spacer(minLength: 0)
                styledLink
            }
        }
    }

    private var styledLabel: some View {
        label
            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .accessibilityAddTraits(.isHeader)
    }

    /// In a list row only the link takes the tap, not the whole row.
    private var styledLink: some View {
        link.buttonStyle(.borderless)
    }
}

/// A row's two columns: a leading column, its content trailing (a namespace or a symbol), and
/// the rest. At accessibility sizes the column goes above the rest, so the words keep the
/// row's width and wrap rather than lose their middle. In a list the separator starts where
/// the rest does.
struct SearchColumns<Lead: View, Main: View>: View {
    private let lead: Lead
    private let main: Main

    @ScaledMetric private var leadWidth: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize

    init(leadWidth: CGFloat, @ViewBuilder lead: () -> Lead, @ViewBuilder main: () -> Main) {
        _leadWidth = ScaledMetric(wrappedValue: leadWidth, relativeTo: .caption)
        self.lead = lead()
        self.main = main()
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    lead
                    separated
                }
                .padding(.vertical, 6)
            } else {
                HStack(spacing: 12) {
                    lead.frame(width: leadWidth, alignment: .trailing)
                    separated
                }
            }
        }
        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
    }

    private var separated: some View {
        main.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

/// A tag: the namespace in its colour in the leading column, then its words. One element for
/// VoiceOver.
struct TagSuggestionRow: View {
    let row: TagSuggestionRowContent
    let leadWidth: CGFloat

    var body: some View {
        SearchColumns(leadWidth: leadWidth) {
            Text(verbatim: row.namespace.rawValue)
                .font(.caption.weight(.semibold))
                .foregroundStyle(row.namespace.markColor)
        } main: {
            TagSuggestionWords(row: row)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
    }
}

/// A suggested tag with the typed part bold, and its translated name trailing.
struct TagSuggestionWords: View {
    let row: TagSuggestionRowContent

    @Environment(\.look) private var look

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(row.tag)
                .foregroundStyle(look.label)
                .layoutPriority(1)
            Spacer(minLength: 0)
            // The dictionary has no name for the tag: the row would say it twice.
            if !row.translation.characters.elementsEqual(row.tag.characters) {
                Text(row.translation)
                    .font(.subheadline)
                    .foregroundStyle(look.secondaryLabel)
            }
        }
    }
}

/// Where a row of a search list has a separator. A plain list hides the line between two rows
/// when either of them hides its edge, so a row in a group sets only its bottom edge and
/// leaves the line above it to the row before.
nonisolated enum SearchRowSeparator {
    /// A heading, a shelf, a card or the hint: no line above or below.
    case none
    /// A row with another row of its group below it.
    case below
    /// The last row of a group: the line above it, none below.
    case last

    static func row(isLast: Bool) -> Self { isLast ? .last : .below }
}

extension View {
    /// A row of a search list: on the look's ground, with lines only between the rows of one
    /// group.
    func searchListRow(insets: EdgeInsets, separator: SearchRowSeparator) -> some View {
        listRowInsets(insets)
            .listRowBackground(Color.clear)
            .listRowSeparator(separator == .none ? .hidden : .automatic, edges: .top)
            .listRowSeparator(separator == .below ? .automatic : .hidden, edges: .bottom)
    }
}
