import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias Action = L10n.Localizable.Gallery.Action

// MARK: - WallGallerySections

struct WallGallerySections: View {
    let model: GalleryDetailModel
    let metrics: WallGalleryMetrics
    let otherTitle: String?
    let actions: WallGalleryPanelActions

    var body: some View {
        if let failure = model.loadingState.failed, model.detail == nil || !failure.isRetryable {
            WallGalleryFailure(
                error: failure,
                signIn: failure.needsSignIn ? actions.signIn : nil,
                retry: failure.isRetryable ? { model.refetch() } : nil
            )
            .padding(.top, Tokens.Spacing.xxLarge)
        } else if model.detail != nil {
            GalleryCachedBanner(model: model, topPadding: 14)
            WallGalleryActions(model: model, metrics: metrics, signIn: actions.signIn)
                .padding(.top, 16)
            WallGalleryTags(model: model, metrics: metrics, search: actions.search)
            WallGalleryPreviews(model: model, metrics: metrics)
            if let otherTitle {
                WallGalleryOtherTitle(text: otherTitle, copy: actions.copy)
            }
        } else {
            WallGalleryPlaceholder(metrics: metrics)
                .padding(.top, 16)
        }
    }
}

struct WallGallerySectionHeading: View {
    let title: String
    var link: String?
    var action: () -> Void = {}

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacks = typeSize.isAccessibilitySize
        let layout = stacks
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Tokens.Spacing.xSmall))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            Text(title).lookSectionHeader()
            if !stacks { Spacer(minLength: Tokens.Spacing.small) }
            if let link {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(link).monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .accessibilityHidden(true)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(look.label)
                    .hitAreaOutset()
                }
                .buttonStyle(.plain)
                .hitAreaOutsetReturned()
            }
        }
        .padding(.top, 18)
    }
}

private struct WallGalleryOtherTitle: View {
    let text: String
    let copy: (String) -> Void
    @Environment(\.look) private var look

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(look.secondaryLabel)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 22)
            .contentShape(.rect)
            .onLongPressGesture { copy(text) }
            .accessibilityAction(named: L10n.Localizable.ReadingView.ContextMenu.Button.copy) { copy(text) }
    }
}

// MARK: - WallGalleryActions

struct WallGalleryActions: View {
    let model: GalleryDetailModel
    let metrics: WallGalleryMetrics
    let signIn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            Grid(alignment: .top, horizontalSpacing: 0, verticalSpacing: 14) {
                GridRow { rateTile; archiveTile; torrentsTile }
                GridRow { commentsTile; infoTile; Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
            }
        } else {
            HStack(alignment: .top, spacing: 0) {
                rateTile; archiveTile; torrentsTile; commentsTile; infoTile
            }
        }
    }

    private var rateTile: some View {
        WallRoundAction(
            title: model.formattedUserRating ?? Action.rate,
            systemImage: model.userRating > 0 ? "star.fill" : "star",
            metrics: metrics, isDimmed: !model.isLoggedIn
        ) { model.isLoggedIn ? model.toggleRatingControl() : signIn() }
            .accessibilityLabel(Action.rate)
            .accessibilityValue(
                model.userRating > 0 ? RatingStars.accessibilityValue(for: Double(model.userRating) / 2) : ""
            )
            .galleryRatingPopover(model)
    }

    private var archiveTile: some View {
        WallRoundAction(
            title: Action.archive, systemImage: "arrow.down.circle", metrics: metrics,
            isDimmed: !model.isLoggedIn, isEnabled: !model.isLoggedIn || model.canOpenArchives
        ) { model.isLoggedIn ? model.showArchives() : signIn() }
    }

    private var torrentsTile: some View {
        WallRoundAction(
            title: Action.torrents, systemImage: "square.and.arrow.down", metrics: metrics,
            badgeCount: model.torrentCount, isDimmed: model.torrentCount == 0,
            isEnabled: model.torrentCount > 0, action: model.showTorrents
        )
        .accessibilityValue(model.torrentCount > 0 ? model.torrentCount.formatted() : "")
    }

    private var commentsTile: some View {
        WallRoundAction(
            title: L10n.Localizable.CommentsView.Title.comments, systemImage: "bubble.left",
            metrics: metrics, badgeCount: model.comments.count
        ) { model.destination = .comments(scrollTo: nil) }
        .accessibilityLabel(L10n.Localizable.CommentsView.Title.comments)
        .accessibilityValue(model.comments.count.formatted())
    }

    private var infoTile: some View {
        WallRoundAction(title: Action.info, systemImage: "info.circle", metrics: metrics) {
            model.destination = .galleryInfos
        }
    }
}

private struct WallRoundAction: View {
    let title: String
    let systemImage: String
    let metrics: WallGalleryMetrics
    var badgeCount = 0
    var isDimmed = false
    var isEnabled = true
    let action: () -> Void

    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .title3) private var diameter: CGFloat = 50

    var body: some View {
        let isFaint = isDimmed || !isEnabled
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(isFaint ? look.tertiaryLabel : look.label)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: diameter, height: diameter)
                    .background(metrics.fill(look), in: .circle)
                    .overlay(alignment: .topTrailing) {
                        if badgeCount > 0 {
                            Text(badgeCount, format: .number)
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(look.label)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(look.raised, in: .capsule)
                                .overlay { Capsule().strokeBorder(look.separator, lineWidth: 0.5) }
                                .offset(x: 4, y: -3)
                                .accessibilityHidden(true)
                        }
                    }
                Text(title)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(isFaint ? look.tertiaryLabel : look.secondaryLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.cardPress)
        .disabled(!isEnabled)
    }
}

// MARK: - WallGalleryTags, Previews & Placeholder

struct WallGalleryTags: View {
    let model: GalleryDetailModel
    let metrics: WallGalleryMetrics
    let search: (String) -> Void

    @Environment(SettingsStore.self) private var settings
    @State private var isExpanded = false
    @State private var chipCache = WallTagChipCache()

    private static let visibleChips = 11

    var body: some View {
        let rows = model.tagRows
        if !rows.isEmpty {
            let total = model.totalTagCount
            let hidden = isExpanded ? 0 : max(total - Self.visibleChips, 0)
            let chips = chipCache.chips(
                for: model, rows: rows, limit: total - hidden, settings: settings,
                revision: model.tagTranslationRevision
            )
            VStack(alignment: .leading, spacing: 9) {
                WallGallerySectionHeading(
                    title: L10n.Localizable.Gallery.tags,
                    link: hidden > 0 ? L10n.Localizable.Gallery.all(total) : nil,
                    action: expand
                )
                WallTagCloud(
                    tags: chips, hidden: hidden, fillsFaintly: metrics.isPane,
                    offersDetail: settings.translatesTags, isLoggedIn: model.isLoggedIn,
                    actions: GalleryTagActions(model, search: search), expand: expand
                )
                .equatable()
            }
        }
    }

    private func expand() { withAnimation(.snappy) { isExpanded = true } }
}

private final class WallTagChipCache {
    private struct Key: Equatable {
        let rows: [DetailTagRow]
        let limit: Int
        let translatesTags: Bool
        let showsImages: Bool
        let revision: Int
    }

    private var key: Key?
    private var cached: [GalleryTagChip] = []

    func chips(
        for model: GalleryDetailModel, rows: [DetailTagRow], limit: Int, settings: SettingsStore, revision: Int
    ) -> [GalleryTagChip] {
        let next = Key(
            rows: rows, limit: limit, translatesTags: settings.translatesTags,
            showsImages: settings.showsImagesInTags, revision: revision
        )
        if key == next { return cached }
        var built: [GalleryTagChip] = []
        built.reserveCapacity(limit)
        for row in rows {
            let remaining = limit - built.count
            guard remaining > 0 else { break }
            built += model.chips(of: row, limit: remaining, settings: settings)
        }
        key = next
        cached = built
        return built
    }
}

private struct WallTagCloud: View, Equatable {
    let tags: [GalleryTagChip]
    let hidden: Int
    let fillsFaintly: Bool
    let offersDetail: Bool
    let isLoggedIn: Bool
    let actions: GalleryTagActions
    let expand: () -> Void

    @Environment(\.look) private var look
    @Environment(\.displayScale) private var displayScale
    @ScaledMetric(relativeTo: .footnote) private var dot: CGFloat = 7

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tags == rhs.tags && lhs.hidden == rhs.hidden && lhs.fillsFaintly == rhs.fillsFaintly
            && lhs.offersDetail == rhs.offersDetail && lhs.isLoggedIn == rhs.isLoggedIn
    }

    var body: some View {
        let fill = fillsFaintly ? look.fill3 : look.surface
        FlowLayout(spacing: 6) {
            ForEach(tags) { tag in
                GalleryTagButton(
                    tag: tag, fill: fill, look: look, displayScale: displayScale, dotSize: dot,
                    hasDot: true, offersDetail: offersDetail, isLoggedIn: isLoggedIn, actions: actions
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

struct WallGalleryPreviews: View {
    let model: GalleryDetailModel
    let metrics: WallGalleryMetrics

    var body: some View {
        let previews = model.previews
        if !previews.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                WallGallerySectionHeading(
                    title: L10n.Localizable.Gallery.previews,
                    link: model.showsAllPreviews ? L10n.Localizable.Gallery.all(model.pageCount) : nil
                ) { model.destination = .previews }
                WallPreviewStrip(gid: model.gallery.gid, previews: previews, model: model, margin: metrics.margin)
                    .equatable()
                    .padding(.horizontal, -metrics.margin)
            }
        }
    }
}

private struct WallPreviewStrip: View, Equatable {
    let gid: String
    let previews: [PreviewThumbnail]
    let model: GalleryDetailModel
    let margin: CGFloat

    static let width: CGFloat = 74

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.gid == rhs.gid && lhs.previews == rhs.previews && lhs.model === rhs.model && lhs.margin == rhs.margin
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Tokens.Spacing.small) {
                    ForEach(previews) { preview in
                        Button { model.openReader(page: preview.index) } label: {
                            WallPreviewStripCell(preview: preview, model: model)
                                .readerSource(.preview(gid: gid, page: preview.index))
                        }
                        .buttonStyle(.cardPress)
                        .id(preview.index)
                    }
                }
                .padding(.vertical, 3)
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .stripReadingScrollSync(model: model, previews: previews) { target in
                proxy.scrollTo(target, anchor: .center)
            }
        }
    }
}

private struct WallPreviewStripCell: View {
    let preview: PreviewThumbnail
    let model: GalleryDetailModel

    var body: some View {
        let isCurrent = model.readingProgress == preview.index
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        PreviewThumbnailView(thumbnail: preview)
            .equatable()
            .frame(width: WallPreviewStrip.width, height: WallPreviewStrip.width / Tokens.Aspect.preview)
            .clipShape(shape)
            .overlay(alignment: .bottomLeading) {
                Text(preview.index, format: .number)
                    .font(.caption2.bold())
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.black.opacity(0.6), in: .rect(cornerRadius: 5, style: .continuous))
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .padding(4)
            }
            .overlay {
                if isCurrent { shape.inset(by: -2).strokeBorder(.tint, lineWidth: 2) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Localizable.Reader.Page.label(preview.index))
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

struct WallGalleryPlaceholder: View {
    let metrics: WallGalleryMetrics
    @Environment(\.look) private var look

    private static let chipWidths: [CGFloat] = [104, 122, 78, 84, 96, 112, 70]

    var body: some View {
        let fill = metrics.fill(look)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { _ in
                    VStack(spacing: 8) {
                        Circle().fill(fill).frame(width: 50, height: 50)
                        Capsule().fill(look.fill2).frame(width: 34, height: 9)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Capsule().fill(look.fill2).frame(width: 46, height: 9).padding(.top, 24)
            FlowLayout(spacing: 6) {
                ForEach(Self.chipWidths.indices, id: \.self) { index in
                    Capsule().fill(fill).frame(width: Self.chipWidths[index], height: 28)
                }
            }
            .padding(.top, 12)
            Capsule().fill(look.fill2).frame(width: 78, height: 9).padding(.top, 24)
            HStack(spacing: Tokens.Spacing.small) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(fill)
                        .frame(width: 74, height: 74 / Tokens.Aspect.preview)
                }
            }
            .padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .shimmering()
        .accessibilityHidden(true)
    }
}
