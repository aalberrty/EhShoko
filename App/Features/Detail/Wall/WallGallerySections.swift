import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias Action = L10n.Localizable.Gallery.Action

// MARK: - WallGalleryMetrics & WallGallerySections

nonisolated struct WallGalleryMetrics: Equatable, Sendable {
    let isPane: Bool
    let backdropHeight: CGFloat
    let coverSize: CGSize
    let coverLift: CGFloat
    let panelGap: CGFloat
    let panelCorner: CGFloat
    let margin: CGFloat
    let showsGrabber: Bool

    init(isPane: Bool, isShort: Bool) {
        self.isPane = isPane
        if isPane {
            backdropHeight = 300
            coverSize = CGSize(width: 140, height: 200)
            panelGap = 12
            panelCorner = 26
            margin = 18
        } else {
            backdropHeight = 400
            coverSize = CGSize(width: 160, height: 229)
            panelGap = 19
            panelCorner = 32
            margin = 20
        }
        coverLift = isShort ? 20 : 36
        showsGrabber = !isPane
    }

    static let readableWidth: CGFloat = 640
    var panelInset: CGFloat { coverSize.height - coverLift + panelGap }
    var titleFont: Font { isPane ? .title3.bold() : .title2.bold() }
    func ground(_ look: Look) -> Color { isPane ? look.surface : look.background }
    func fill(_ look: Look) -> Color { isPane ? look.fill3 : look.surface }
}

struct WallGallerySections: View {
    let model: GalleryDetailModel
    let metrics: WallGalleryMetrics
    let otherTitle: String?
    let actions: WallGalleryPanelActions

    var body: some View {
        if let failure = model.loadingState.failed, model.detail == nil || !failure.isRetryable {
            WallGalleryFailure(error: failure, retry: failure.isRetryable ? { model.refetch() } : nil)
                .padding(.top, Tokens.Spacing.xxLarge)
        } else if model.detail != nil {
            if let failure = model.loadingState.failed {
                ListOfflineBanner(form: .line(failure.savedPageNotice), retry: model.refetch)
                    .padding(.top, 14)
            }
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
        let columns = typeSize.isAccessibilitySize ? 3 : 5
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top), count: columns), spacing: 14
        ) {
            WallRoundAction(
                title: Action.rate, systemImage: model.userRating > 0 ? "star.fill" : "star",
                metrics: metrics, isDimmed: !model.isLoggedIn
            ) { model.isLoggedIn ? model.toggleRatingControl() : signIn() }
                .galleryRatingPopover(model)
            WallRoundAction(
                title: Action.archive, systemImage: "arrow.down.circle", metrics: metrics,
                isDimmed: !model.isLoggedIn, isEnabled: !model.isLoggedIn || model.canOpenArchives
            ) { model.isLoggedIn ? model.showArchives() : signIn() }
            WallRoundAction(
                title: Action.torrents, systemImage: "square.and.arrow.down", metrics: metrics,
                isDimmed: model.torrentCount == 0, isEnabled: model.torrentCount > 0, action: model.showTorrents
            )
            .accessibilityValue(model.torrentCount > 0 ? model.torrentCount.formatted() : "")
            WallRoundAction(title: model.comments.count.formatted(), systemImage: "bubble.left", metrics: metrics) {
                model.destination = .comments(scrollTo: nil)
            }
            .accessibilityLabel(L10n.Localizable.CommentsView.Title.comments)
            .accessibilityValue(model.comments.count.formatted())
            WallRoundAction(title: Action.info, systemImage: "info.circle", metrics: metrics) {
                model.destination = .galleryInfos
            }
        }
    }
}

private struct WallRoundAction: View {
    let title: String
    let systemImage: String
    let metrics: WallGalleryMetrics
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
        .buttonStyle(.plain)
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

    private func expand() { withAnimation(.snappy) { isExpanded = true } }

    private func tags(in rows: [DetailTagRow], count: Int) -> [GalleryTagChip] {
        rows.reduce(into: []) { tags, row in
            tags += model.chips(of: row, limit: count - tags.count, settings: settings)
        }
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

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tags == rhs.tags && lhs.hidden == rhs.hidden && lhs.fillsFaintly == rhs.fillsFaintly
            && lhs.offersDetail == rhs.offersDetail && lhs.isLoggedIn == rhs.isLoggedIn
    }

    var body: some View {
        let fill = fillsFaintly ? look.fill3 : look.surface
        FlowLayout(spacing: 6) {
            ForEach(tags) { tag in
                GalleryTagButton(
                    tag: tag, fill: fill, hasDot: true, offersDetail: offersDetail,
                    isLoggedIn: isLoggedIn, actions: actions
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
                WallPreviewStrip(
                    gid: model.gallery.gid, previews: previews,
                    current: model.readingProgress ?? 0, margin: metrics.margin
                ) { model.openReader(page: $0) }
                    .equatable()
                    .padding(.horizontal, -metrics.margin)
            }
        }
    }
}

private struct WallPreviewStrip: View, Equatable {
    let gid: String
    let previews: [PreviewThumbnail]
    let current: Int
    let margin: CGFloat
    let open: (Int) -> Void

    static let width: CGFloat = 74

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.gid == rhs.gid && lhs.previews == rhs.previews
            && lhs.current == rhs.current && lhs.margin == rhs.margin
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Tokens.Spacing.small) {
                    ForEach(previews) { preview in
                        Button { open(preview.index) } label: {
                            PreviewThumbnailView(thumbnail: preview)
                                .frame(width: Self.width, height: Self.width / Tokens.Aspect.preview)
                                .clipShape(.rect(cornerRadius: 6, style: .continuous))
                                .readerSource(.preview(gid: gid, page: preview.index))
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(L10n.Localizable.Reader.Page.label(preview.index))
                                .accessibilityAddTraits(preview.index == current ? .isSelected : [])
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .onChange(of: current, initial: true) { _, page in
                guard page > 1, previews.contains(where: { $0.index == page }) else { return }
                proxy.scrollTo(page, anchor: .center)
            }
        }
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

// MARK: - Wall Failures & WallTagDetailSheet

private struct WallGalleryFailure: View {
    let error: AppError
    let retry: (() -> Void)?
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: Tokens.Spacing.medium) {
            Image(systemName: error.symbol)
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(look.tertiaryLabel)
                .accessibilityHidden(true)
            VStack(spacing: Tokens.Spacing.xSmall) {
                if let headline = error.headline {
                    Text(headline).font(.headline).lookTitleDesign().foregroundStyle(look.label)
                }
                Text(error.alertText).font(.subheadline).foregroundStyle(look.secondaryLabel)
            }
            .multilineTextAlignment(.center)
            if let retry {
                WallRetryButton(retry: retry).padding(.top, Tokens.Spacing.xSmall)
            }
        }
        .frame(maxWidth: .infinity)
    }
}
