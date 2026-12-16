import EhFeatures
import SwiftUI

/// What the surface shows above the field (`ledger.md` section 6): the title, the copied-link
/// card, the tag suggestions, and the groups that follow what is typed.
///
/// A plain list, so a recent search can be swiped away. Each group is a view of its own that
/// reads only what it shows: the tags read the suggestions, the card reads the link offer, and
/// one view reads the typed text for the groups it filters. Everything here is content: no
/// glass.
struct LedgerSearchList: View {
    let model: SearchSurfaceModel

    var body: some View {
        List {
            LedgerTitle(L10n.Localizable.SearchView.Title.search, size: 30)
                .frame(maxWidth: .infinity, alignment: .leading)
                .ledgerSearchRow(insets: EdgeInsets(top: 0, leading: 20, bottom: 2, trailing: 20))
            LedgerCopiedLinkCard(model: model)
            LedgerTagSuggestions(model: model)
            LedgerSearchTypedGroups(model: model)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .ledgerBarTitle(L10n.Localizable.SearchView.Title.search, titleHeight: 36)
    }
}

// MARK: The copied link

/// "Open copied link" when the clipboard probably holds a link and the setting allows it.
/// The card does not show the link: reading it would bring up the paste prompt, so it is read
/// only when the card is tapped (`controller.openCopiedLink()`), and opened as a shared link
/// is.
private struct LedgerCopiedLinkCard: View {
    let model: SearchSurfaceModel

    @Environment(\.searchFieldController) private var field

    var body: some View {
        if model.hasLinkOffer {
            Button { field.openCopiedLink() } label: {
                LedgerCopiedLinkLabel()
            }
            .buttonStyle(.plain)
            .ledgerSearchRow(insets: EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
        }
    }
}

/// A card 60 pt high on the look's raised colour with a hairline: the link symbol in the tint,
/// the title and what it is, and an "Open" pill in the tint. At accessibility sizes the pill
/// gives its room to the words; the whole card is the button.
private struct LedgerCopiedLinkLabel: View {
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HStack(spacing: 12) {
            Image(systemName: "link")
                .font(.title3)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.Localizable.Search.Link.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(look.label)
                Text(L10n.Localizable.Search.Link.body)
                    .font(.caption)
                    .foregroundStyle(look.secondaryLabel)
            }
            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            Spacer(minLength: 0)
            if !typeSize.isAccessibilitySize {
                Text(L10n.Localizable.Search.Link.open)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(onTint)
                    .padding(.horizontal, 15)
                    .frame(minHeight: 34)
                    .background(.tint, in: .capsule)
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(look.raised, in: shape)
        .overlay { shape.strokeBorder(look.separator, lineWidth: 0.5) }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.Search.Link.title)
        .accessibilityValue(L10n.Localizable.Search.Link.body)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: Headings and rows

/// A group's heading in Ledger's small capitals, with a link in the tint trailing ("Clear").
struct LedgerSearchHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var link: Trailing

    var body: some View {
        SearchHeadingLine {
            Text(title).ledgerSmallCaps()
        } link: {
            link.font(.subheadline.weight(.medium))
        }
        // The list's 44 pt row, with the words at its foot, next to the group they head.
        .padding(.bottom, 3)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .bottomLeading)
        .ledgerSearchRow()
    }
}

extension LedgerSearchHeading where Trailing == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

extension View {
    /// A row of Ledger's search list, 20 pt from both edges, its lines in the look's separator
    /// colour.
    func ledgerSearchRow(
        insets: EdgeInsets = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20),
        separator: SearchRowSeparator = .none
    ) -> some View {
        modifier(LedgerSearchRow(insets: insets, separator: separator))
    }
}

private struct LedgerSearchRow: ViewModifier {
    let insets: EdgeInsets
    let separator: SearchRowSeparator

    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        content
            .searchListRow(insets: insets, separator: separator)
            .listRowSeparatorTint(look.separator)
    }
}
