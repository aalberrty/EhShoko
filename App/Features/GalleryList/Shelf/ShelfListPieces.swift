import EhFeatures
import EhModels
import SwiftUI

// What Shelf's list draws besides its rows (`shelf.md` section 3, "States" and "List
// controls"). Everything here scrolls with the rows, so nothing in it is glass.

/// A row while the first page loads: a cover block and three bars that shimmer.
struct ShelfListPlaceholderRow: View {
    static let count = 8

    let style: ShelfRowStyle

    var body: some View {
        let fill = style.texts.look.fill2
        HStack(alignment: .top, spacing: ShelfGalleryRow.coverSpacing) {
            RoundedRectangle(cornerRadius: ShelfGalleryRow.coverRadius, style: .continuous)
                .fill(fill)
                .frame(width: style.cover.width, height: style.cover.height)
                .padding(.leading, style.isRanked ? ShelfGalleryRow.rankWidth + ShelfGalleryRow.rankSpacing : 0)
            VStack(alignment: .leading, spacing: 10) {
                bar(fill, width: 220, height: 16)
                bar(fill, width: 120, height: 12)
                bar(fill, width: 160, height: ShelfRowMetrics.capsuleHeight)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, minHeight: style.height, maxHeight: style.height, alignment: .topLeading)
        .shimmering()
        .accessibilityHidden(true)
    }

    private func bar(_ fill: Color, width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(fill)
            .frame(maxWidth: width, minHeight: height, maxHeight: height)
    }
}

/// The list's primary control where the bar does not hold it: the filter summary as a pill
/// ("8 of 10 · ★ 3+") that opens Filters, or in a favourites folder the line "Sorted by date
/// favorited" with "Sort", a menu of the orders the site has.
struct ShelfListHeaderLine: View {
    let control: ListPrimaryControl
    let perform: (ListMenuAction) -> Void

    @Environment(\.look) private var look

    var body: some View {
        switch control {
        case .filter(let summary):
            ShelfListFilterPill(summary: summary) { perform(.filters) }
                .frame(maxWidth: .infinity, alignment: .leading)
        case .sort(let picker):
            HStack {
                Text(Self.sortedBy(picker))
                    .font(.footnote)
                    .foregroundStyle(look.secondaryLabel)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Menu {
                    ListPickerToggles(picker: picker) { perform(.sort($0)) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text(L10n.Localizable.List.sort)
                    }
                    .font(.subheadline.weight(.medium))
                    .hitAreaOutset()
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .hitAreaOutsetReturned()
            }
        }
    }

    /// The order a favourites list is in. The options are `FavoritesSortOrder`'s cases by raw
    /// value (`FolderListHost`); nothing is said before the site has told the order.
    private static func sortedBy(_ picker: ListMenuPicker) -> String {
        switch picker.selection.flatMap(EhSetting.FavoritesSortOrder.init(rawValue:)) {
        case .favoritedTime: L10n.Localizable.List.Sorted.favorited
        case .lastUpdateTime: L10n.Localizable.List.Sorted.posted
        case nil: ""
        }
    }
}

/// "8 of 10 · ★ 3+" in the tint on `fill3`, 32 high, with the filter symbol; filled while the
/// filter is not the default.
struct ShelfListFilterPill: View {
    let summary: FilterSummary
    let action: () -> Void

    @Environment(\.look) private var look

    var body: some View {
        Button(action: action) {
            Label {
                Text(summary.shortText)
            } icon: {
                Image(systemName: summary.isDefault ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .frame(minHeight: 32)
            .background(look.fill3, in: .capsule)
            .foregroundStyle(.tint)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.Localizable.FiltersView.Title.filters)
        .accessibilityValue(summary.shortText)
    }
}
