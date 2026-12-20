import EhFeatures
import EhModels
import SwiftUI

struct ShelfRowStyle: Equatable {
    var isRanked: Bool
    var footer: ListRowCache.RowFooterKind
    var tagLimit: Int
    var usesShortPages = false
    var isSpoken = false
    var height: CGFloat
    var zoom: Namespace.ID
    var cache: ListRowCache
    var cacheRevision: Int

    var showsTags: Bool { tagLimit > 0 }
    var cover: CGSize { isRanked ? ShelfGalleryRow.rankedCover : ShelfGalleryRow.cover }
    var look: Look { cache.look }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isRanked == rhs.isRanked && lhs.footer == rhs.footer && lhs.tagLimit == rhs.tagLimit
            && lhs.usesShortPages == rhs.usesShortPages && lhs.isSpoken == rhs.isSpoken
            && lhs.height == rhs.height && lhs.zoom == rhs.zoom
            && lhs.cache === rhs.cache && lhs.cacheRevision == rhs.cacheRevision
    }
}

/// Shelf's gallery row: cover, title, credit, metadata capsules, optional single-line tag strip,
/// and cached rating/footer line. Reads zero environment values; pre-formats a single accessibility
/// label with `.ignore` to avoid traversing child accessibility nodes per row.
struct ShelfGalleryRow: View, Equatable {
    let entry: GalleryEntry
    var rank: Int?
    var isSelected = false
    let style: ShelfRowStyle

    static let cover = CGSize(width: 88, height: 126)
    static let rankedCover = CGSize(width: 76, height: 109)
    static let coverSpacing: CGFloat = 12
    static let rankWidth: CGFloat = 30
    static let rankSpacing: CGFloat = 8
    static let coverRadius: CGFloat = 10

    static func textInset(isRanked: Bool) -> CGFloat {
        isRanked
            ? rankWidth + rankSpacing + rankedCover.width + coverSpacing
            : cover.width + coverSpacing
    }

    var body: some View {
        #if DEBUG || HARNESS
        let _ = ListHarnessCells.note(entry.id)
        #endif
        let cache = style.cache
        let insets = ShelfListLayout.insets(isRanked: style.isRanked)
        let separatorLeading = insets.leading + Self.textInset(isRanked: style.isRanked)
        let label = style.isSpoken
            ? cache.spokenRowLine(for: entry, rank: rank, footer: style.footer)
            : cache.compactRowLabel(for: entry)
        HStack(alignment: .top, spacing: Self.coverSpacing) {
            if style.isRanked {
                ShelfRowRank(rank: rank, cache: cache)
                    .padding(.trailing, Self.rankSpacing - Self.coverSpacing)
            }
            ShelfRowCover(entry: entry, size: style.cover, zoom: style.zoom, look: style.look)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.title.core)
                    .font(cache.rowTitleFont)
                    .foregroundStyle(cache.look.label)
                    .lineLimit(2)
                if let credit = entry.credit {
                    Text(credit)
                        .font(ShelfRowFonts.credit)
                        .foregroundStyle(cache.look.secondaryLabel)
                        .lineLimit(1)
                        .padding(.top, ListRowMetrics.creditSpacing)
                }
                ShelfRowCapsules(entry: entry, usesShortPages: style.usesShortPages, cache: cache)
                    .padding(.top, ListRowMetrics.capsuleSpacing)
                if style.showsTags, !entry.tags.isEmpty {
                    ShelfRowTagLine(tags: entry.tags.prefix(style.tagLimit), cache: cache)
                        .padding(.top, ListRowMetrics.tagSpacing)
                }
                Spacer(minLength: ListRowMetrics.footerSpacing)
                ShelfRowFooter(entry: entry, footer: style.footer, cache: cache)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: style.height, alignment: .top)
        .padding(insets)
        .background(isSelected ? cache.tint.opacity(0.11) : Color.clear)
        .overlay(alignment: .bottomTrailing) {
            cache.look.separator.frame(height: 0.5).padding(.leading, separatorLeading).accessibilityHidden(true)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private nonisolated enum ShelfRowFonts {
    static let credit = Font.footnote
    static let capsule = Font.caption.weight(.semibold)
    static let tag = Font.caption2
    static let footer = Font.caption
    static let rank = Font.title2.weight(.bold)
}

private struct ShelfRowRank: View {
    let rank: Int?
    let cache: ListRowCache

    var body: some View {
        Text(verbatim: rank.map(String.init) ?? "")
            .font(ShelfRowFonts.rank)
            .monospacedDigit()
            .foregroundStyle(rank.map { $0 <= 3 } ?? false ? cache.tint : cache.look.secondaryLabel)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: ShelfGalleryRow.rankWidth)
            .frame(maxHeight: .infinity)
    }
}

private struct ShelfRowCover: View {
    let entry: GalleryEntry
    let size: CGSize
    let zoom: Namespace.ID
    let look: Look

    var body: some View {
        ListCoverImage(url: entry.gallery.coverURL, size: size, cornerRadius: ShelfGalleryRow.coverRadius, look: look)
            .matchedTransitionSource(id: ReaderSourceID.row(gid: entry.id), in: zoom)
            .matchedTransitionSource(id: AnyHashable(entry.id), in: zoom)
    }
}

private struct ShelfRowCapsules: View {
    let entry: GalleryEntry
    let usesShortPages: Bool
    let cache: ListRowCache

    var body: some View {
        let category = cache.category(entry.gallery.category)
        let look = cache.look
        let count = entry.gallery.pageCount
        HStack(spacing: 6) {
            Text(category.name)
                .foregroundStyle(category.color)
                .shelfRowCapsule(category.capsuleTint, padding: 8)
                .layoutPriority(2)
            if let code = entry.languageCode {
                Text(code)
                    .foregroundStyle(look.secondaryLabel)
                    .shelfRowCapsule(look.fill3)
                    .layoutPriority(1)
            }
            Text(usesShortPages ? cache.shortPages(count) : cache.pages(count))
                .foregroundStyle(look.secondaryLabel)
                .minimumScaleFactor(0.85)
                .shelfRowCapsule(look.fill3)
                .layoutPriority(1)
        }
        .font(ShelfRowFonts.capsule)
        .lineLimit(1)
    }
}

private extension View {
    func shelfRowCapsule(_ fill: Color, padding: CGFloat = 7) -> some View {
        self.padding(.horizontal, padding)
            .frame(minHeight: ListRowMetrics.capsuleHeight)
            .background(fill, in: .capsule)
    }
}

private struct ShelfRowTagLine: View {
    let tags: ArraySlice<GalleryEntry.Tag>
    let cache: ListRowCache

    private static let onLight = Color.black.opacity(0.72)
    private static let chipPadding = EdgeInsets(top: 2, leading: 7, bottom: 2, trailing: 7)

    var body: some View {
        let look = cache.look
        let chipHeight = cache.rowMetrics.chipHeight
        RowChipStripLayout(spacing: 5, height: chipHeight) {
            ForEach(tags) { tag in
                Text(cache.tagText(tag))
                    .foregroundStyle(tag.watchedColor.map { $0.isLight ? Self.onLight : .white } ?? look.secondaryLabel)
                    .padding(Self.chipPadding)
                    .background(tag.watchedColor?.color ?? look.fill3, in: .rect(cornerRadius: 6, style: .continuous))
            }
        }
        .font(ShelfRowFonts.tag)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }
}

private struct ShelfRowFooter: View {
    let entry: GalleryEntry
    let footer: ListRowCache.RowFooterKind
    let cache: ListRowCache

    var body: some View {
        let look = cache.look
        HStack(spacing: 5) {
            switch footer {
            case .posted, .history:
                cache.stars(halfStars: entry.halfStars)
                    .foregroundStyle(look.rating)
                Text(cache.ratingLine(for: entry, isHistory: footer == .history))
            case .favorites:
                Image(systemName: "star.fill")
                    .font(.caption2)
                    .foregroundStyle(look.rating)
                    .accessibilityHidden(true)
                Text(entry.ratingText)
                    .fontWeight(.bold)
                    .foregroundStyle(look.label)
                    .fixedSize()
                if let favorite = entry.favorite {
                    Text(verbatim: "·")
                        .foregroundStyle(look.tertiaryLabel)
                        .accessibilityHidden(true)
                    Circle()
                        .fill(FolderColor.color(forFolder: favorite.folder))
                        .frame(width: 7, height: 7)
                    Text(cache.favoriteLine(favorite: favorite, added: entry.addedAge))
                }
            }
        }
        .font(ShelfRowFonts.footer)
        .foregroundStyle(look.secondaryLabel)
        .lineLimit(1)
    }
}

struct ShelfListPlaceholderRow: View {
    static let count = 8
    let style: ShelfRowStyle

    var body: some View {
        let fill = style.cache.look.fill2
        HStack(alignment: .top, spacing: ShelfGalleryRow.coverSpacing) {
            RoundedRectangle(cornerRadius: ShelfGalleryRow.coverRadius, style: .continuous)
                .fill(fill)
                .frame(width: style.cover.width, height: style.cover.height)
                .padding(.leading, style.isRanked ? ShelfGalleryRow.rankWidth + ShelfGalleryRow.rankSpacing : 0)
            VStack(alignment: .leading, spacing: 10) {
                bar(fill, width: 220, height: 16)
                bar(fill, width: 120, height: 12)
                bar(fill, width: 160, height: ListRowMetrics.capsuleHeight)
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

struct ShelfListFilterPill: View {
    let summary: FilterSummary
    let action: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        Button(action: action) {
            Label {
                Text(summary.shortText)
            } icon: {
                Image(
                    systemName: summary.isDefault
                        ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill"
                )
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
        .buttonStyle(.cardPress)
        .accessibilityLabel(L10n.Localizable.FiltersView.Title.filters)
        .accessibilityValue(summary.isDefault ? "" : summary.shortText)
    }
}
