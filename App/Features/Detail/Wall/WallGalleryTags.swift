import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// "TAGS" with "All 58 ›" over the tags as one wrapping run of chips on fills, each with a dot
/// in its namespace's colour. The first eleven are shown, then "+47", which shows the rest in
/// place, as "All 58 ›" does.
struct WallGalleryTags: View {
    let model: GalleryDetailModel
    let metrics: WallGalleryMetrics
    let search: (String) -> Void

    @Environment(SettingsStore.self) private var settings
    @State private var isExpanded = false

    private static let visibleChips = 11

    var body: some View {
        let rows = model.tagRows
        if !rows.isEmpty {
            let total = rows.reduce(0) { $0 + $1.chips.count }
            let hidden = isExpanded ? 0 : max(total - Self.visibleChips, 0)
            VStack(alignment: .leading, spacing: 9) {
                WallGallerySectionHeading(
                    title: L10n.Localizable.Gallery.tags,
                    link: hidden > 0 ? L10n.Localizable.Gallery.all(total) : nil,
                    action: expand
                )
                WallTagCloud(
                    tags: tags(in: rows, count: total - hidden), hidden: hidden, fillsFaintly: metrics.isPane,
                    offersDetail: settings.translatesTags, isLoggedIn: model.isLoggedIn,
                    actions: GalleryTagActions(model, search: search), expand: expand
                )
                .equatable()
            }
        }
    }

    private func expand() {
        withAnimation(.snappy) { isExpanded = true }
    }

    /// The first `count` tags in the site's order, namespace by namespace.
    private func tags(in rows: [DetailTagRow], count: Int) -> [GalleryTagChip] {
        rows.reduce(into: []) { tags, row in
            tags += model.chips(of: row, limit: count - tags.count, settings: settings)
        }
    }
}

private struct WallTagCloud: View, Equatable {
    let tags: [GalleryTagChip]
    /// How many more there are: the "+47" chip.
    let hidden: Int
    /// On the pane's surface the chips take the look's faintest fill.
    let fillsFaintly: Bool
    let offersDetail: Bool
    let isLoggedIn: Bool
    let actions: GalleryTagActions
    let expand: () -> Void

    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tags == rhs.tags && lhs.hidden == rhs.hidden && lhs.fillsFaintly == rhs.fillsFaintly
            && lhs.offersDetail == rhs.offersDetail && lhs.isLoggedIn == rhs.isLoggedIn
    }

    var body: some View {
        let fill = fillsFaintly ? look.fill3 : look.surface
        FlowLayout(spacing: 6) {
            ForEach(tags) { tag in
                GalleryTagButton(
                    tag: tag, fill: fill, hasDot: true, offersDetail: offersDetail, isLoggedIn: isLoggedIn,
                    actions: actions
                )
            }
            if hidden > 0 {
                Button(action: expand) {
                    Text(L10n.Localizable.Gallery.Tags.more(hidden))
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(look.secondaryLabel)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 28)
                        .background(fill, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
