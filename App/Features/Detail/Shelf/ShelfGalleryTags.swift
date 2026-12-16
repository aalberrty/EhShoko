import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// "Tags" with "All 58 ›" over one line per namespace: the namespace's name right-aligned in a
/// 60 pt column, then its tags as chips. A group with more than six shows six and "+12", which
/// shows the rest; "All 58 ›" opens every group.
struct ShelfGalleryTags: View {
    let model: GalleryDetailModel

    @Environment(SettingsStore.self) private var settings
    @Environment(StackRouter.self) private var stack: StackRouter?
    @State private var expanded: Set<String> = []
    @State private var expandsAll = false
    @State private var searchCount = 0

    private static let visibleChips = 6

    var body: some View {
        let rows = model.tagRows
        if !rows.isEmpty {
            let total = rows.reduce(0) { $0 + $1.chips.count }
            let hasHidden = rows.contains { $0.chips.count > visibleChips(of: $0) }
            let actions = GalleryTagActions(model) { keyword in
                searchCount += 1
                stack?.push(.search(keyword: keyword))
            }
            VStack(alignment: .leading, spacing: 0) {
                ShelfGallerySectionHeading(
                    title: L10n.Localizable.Gallery.tags,
                    link: hasHidden ? L10n.Localizable.Gallery.all(total) : nil
                ) {
                    withAnimation(.snappy) { expandsAll = true }
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        let visible = visibleChips(of: row)
                        ShelfTagGroup(
                            name: row.tag.namespace?.localizedName ?? row.tag.rawNamespace,
                            tags: model.chips(of: row, limit: visible, settings: settings),
                            hidden: row.chips.count - visible,
                            offersDetail: settings.translatesTags, isLoggedIn: model.isLoggedIn, actions: actions
                        ) {
                            withAnimation(.snappy) { _ = expanded.insert(row.id) }
                        }
                        .equatable()
                    }
                }
                .padding(.top, 4)
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: searchCount)
        }
    }

    private func visibleChips(of row: DetailTagRow) -> Int {
        expandsAll || expanded.contains(row.id) ? row.chips.count : min(row.chips.count, Self.visibleChips)
    }
}

/// One namespace: its name and its chips.
private struct ShelfTagGroup: View, Equatable {
    let name: String
    let tags: [GalleryTagChip]
    /// How many more there are: "+12".
    let hidden: Int
    let offersDetail: Bool
    let isLoggedIn: Bool
    let actions: GalleryTagActions
    let expand: () -> Void

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.name == rhs.name && lhs.tags == rhs.tags && lhs.hidden == rhs.hidden
            && lhs.offersDetail == rhs.offersDetail && lhs.isLoggedIn == rhs.isLoggedIn
    }

    var body: some View {
        // At the accessibility text sizes the name goes above its chips, which then have the
        // width.
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout {
            // As tall as a chip, so the name sits level with the first line of chips.
            Text(name)
                .font(.caption)
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: isStacked ? nil : 60, alignment: .trailing)
                .frame(minHeight: isStacked ? nil : 28)
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: 6) {
                ForEach(tags) { tag in
                    GalleryTagButton(
                        tag: tag, fill: look.fill3, offersDetail: offersDetail, isLoggedIn: isLoggedIn, actions: actions
                    )
                }
                if hidden > 0 {
                    Button(action: expand) {
                        Text(L10n.Localizable.Gallery.Tags.more(hidden))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.tint)
                            .padding(.horizontal, 4)
                            .frame(minHeight: 28)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, ShelfGalleryLayout.leading)
        .padding(.trailing, ShelfGalleryLayout.trailing)
        .padding(.vertical, 5)
    }
}
