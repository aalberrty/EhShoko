import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - ShelfGalleryFigures

struct ShelfGalleryFigures: View {
    let detail: GalleryDetail
    let readingProgress: Int?
    let isTranslated: Bool

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 0) {
                    row([rating, pages, language])
                    Rectangle().fill(look.separator).frame(height: 0.5)
                    row([size, favorited])
                }
            } else {
                row([rating, pages, language, size, favorited])
            }
        }
        .padding(.horizontal, Tokens.Spacing.small)
        .overlay(alignment: .top) { Rectangle().fill(look.separator).frame(height: 0.5) }
        .overlay(alignment: .bottom) { Rectangle().fill(look.separator).frame(height: 0.5) }
    }

    private func row(_ figures: [ShelfFigure]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(figures.enumerated()), id: \.offset) { index, figure in
                if index > 0 {
                    Rectangle().fill(look.separator).frame(width: 0.5).padding(.vertical, 16)
                }
                ShelfFigureView(figure: figure)
            }
        }
        .frame(minHeight: 66)
    }

    private var rating: ShelfFigure {
        ShelfFigure(
            title: L10n.Localizable.Gallery.Figure.rating,
            value: Double(detail.rating).formatted(.number.precision(.fractionLength(2))),
            caption: .stars(Double(detail.rating))
        )
    }

    private var pages: ShelfFigure {
        let progress = readingProgress ?? 0
        return ShelfFigure(
            title: L10n.Localizable.Gallery.Figure.pages, value: detail.pageCount.formatted(),
            caption: progress > 0 ? .text(L10n.Localizable.Gallery.Figure.Pages.read(progress)) : nil
        )
    }

    private var language: ShelfFigure {
        ShelfFigure(
            title: L10n.Localizable.Gallery.Figure.language, value: detail.language.code ?? "–",
            caption: isTranslated ? .text(L10n.Localizable.Gallery.Figure.translated) : nil,
            accessibilityValue: detail.language.localizedName
        )
    }

    private var size: ShelfFigure {
        ShelfFigure(
            title: L10n.Localizable.Gallery.Figure.size,
            value: detail.sizeCount.formatted(.number.precision(.fractionLength(0...1))),
            caption: .text(detail.sizeType)
        )
    }

    private var favorited: ShelfFigure {
        typealias Figure = L10n.Localizable.Gallery.Figure
        return ShelfFigure(
            title: Figure.favorited, value: detail.favoritedCount.formatted(),
            caption: .text(detail.favoritedCount == 1 ? Figure.person : Figure.people)
        )
    }
}

private struct ShelfFigure {
    enum Caption { case text(String), stars(Double) }
    let title: String
    let value: String
    var caption: Caption?
    var accessibilityValue: String?
}

private struct ShelfFigureView: View {
    let figure: ShelfFigure
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: 1) {
            Text(figure.title)
                .font(.caption2.weight(.semibold))
                .tracking(0.4)
                .textCase(.uppercase)
                .foregroundStyle(look.secondaryLabel)
            Text(figure.value)
                .font(.title3.bold())
                .monospacedDigit()
                .foregroundStyle(look.label)
            switch figure.caption {
            case .text(let text):
                Text(text).font(.caption2).foregroundStyle(look.secondaryLabel)
            case .stars(let rating):
                RatingStars(rating: rating, tint: .look)
                    .font(.caption2)
                    .imageScale(.small)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .accessibilityHidden(true)
            case nil:
                Text(verbatim: " ").font(.caption2).accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Tokens.Spacing.small)
        .accessibilityElement(children: .combine)
        .accessibilityValue(figure.accessibilityValue ?? "")
    }
}

// MARK: - ShelfGalleryActions

struct ShelfGalleryActions: View {
    let model: GalleryDetailModel
    let signIn: () -> Void

    @Environment(UserStore.self) private var userStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = typeSize.isAccessibilitySize ? 2 : 4
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: Tokens.Spacing.small), count: columns),
            spacing: Tokens.Spacing.small
        ) {
            favorite
            rate
            ShelfActionTile(
                title: L10n.Localizable.Gallery.Action.archive, systemImage: "arrow.down.circle",
                isDimmed: !model.isLoggedIn, isEnabled: !model.isLoggedIn || model.canOpenArchives
            ) { model.isLoggedIn ? model.showArchives() : signIn() }
            ShelfActionTile(
                title: model.torrentsTitle, systemImage: "square.and.arrow.down",
                isDimmed: model.torrentCount == 0, isEnabled: model.torrentCount > 0, action: model.showTorrents
            )
        }
        .padding(.horizontal, Tokens.Spacing.large)
        .padding(.top, 14)
    }

    @ViewBuilder
    private var favorite: some View {
        let isFavorited = model.isFavorited
        let title = isFavorited ? L10n.Localizable.List.Action.unfavorite : L10n.Localizable.List.Action.favorite
        let tile = ShelfActionLabel(
            title: L10n.Localizable.List.Action.favorite, systemImage: isFavorited ? "heart.fill" : "heart",
            isDimmed: !model.isLoggedIn
        )
        if model.isLoggedIn {
            Menu {
                ShelfFavoriteFolderMenu(model: model, userStore: userStore)
            } label: { tile } primaryAction: {
                isFavorited ? model.unfavorite() : model.quickFavorite()
            }
            .menuStyle(.button)
            .menuOrder(.fixed)
            .buttonStyle(.plain)
            .accessibilityLabel(title)
        } else {
            Button(action: signIn) { tile }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
        }
    }

    private var rate: some View {
        ShelfActionTile(
            title: L10n.Localizable.Gallery.Action.rate, systemImage: model.userRating > 0 ? "star.fill" : "star",
            isDimmed: !model.isLoggedIn
        ) { model.isLoggedIn ? model.toggleRatingControl() : signIn() }
            .galleryRatingPopover(model)
    }
}

struct ShelfFavoriteFolderMenu: View {
    let model: GalleryDetailModel
    let userStore: UserStore

    var body: some View {
        Section {
            ForEach(Array(FavoriteReport.folders), id: \.self) { folder in
                Button(userStore.favoriteFolderName(folder)) { model.favorite(category: folder) }
            }
        }
        if model.isFavorited {
            Section {
                Button(L10n.Localizable.List.Action.unfavorite, systemImage: "heart.slash", role: .destructive) {
                    model.unfavorite()
                }
            }
        }
    }
}

private struct ShelfActionTile: View {
    let title: String
    let systemImage: String
    var isDimmed = false
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ShelfActionLabel(title: title, systemImage: systemImage, isDimmed: isDimmed || !isEnabled)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
    }
}

private struct ShelfActionLabel: View {
    let title: String
    let systemImage: String
    let isDimmed: Bool
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: systemImage)
                .font(.title3)
                .contentTransition(.symbolEffect(.replace))
            Text(title)
                .font(.caption2.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(isDimmed ? AnyShapeStyle(look.tertiaryLabel) : AnyShapeStyle(.tint))
        .padding(.horizontal, Tokens.Spacing.xSmall)
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(look.surface, in: .rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - ShelfGalleryTags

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
                ) { withAnimation(.snappy) { expandsAll = true } }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        let visible = visibleChips(of: row)
                        ShelfTagGroup(
                            name: row.tag.namespace?.localizedName ?? row.tag.rawNamespace,
                            tags: model.chips(of: row, limit: visible, settings: settings),
                            hidden: row.chips.count - visible,
                            offersDetail: settings.translatesTags, isLoggedIn: model.isLoggedIn, actions: actions
                        ) { withAnimation(.snappy) { _ = expanded.insert(row.id) } }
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

private struct ShelfTagGroup: View, Equatable {
    let name: String
    let tags: [GalleryTagChip]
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
        let isStacked = typeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        layout {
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
