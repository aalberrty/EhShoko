import EhFeatures
import EhModels
import SwiftUI

// MARK: - Cell & Style

struct WallCellStyle: Equatable {
    enum Facts: Equatable {
        case standard, favorites, history

        var rowFooter: ListRowCache.RowFooterKind {
            switch self {
            case .standard: .posted
            case .favorites: .favorites
            case .history: .history
            }
        }
    }

    var density: WallDensity
    var coverHeight: CGFloat
    var captionHeight: CGFloat
    var rowSpacing: CGFloat
    var facts: Facts
    var tagLimit: Int
    var isDimmed: Bool
    var isSpoken: Bool
    var zoom: Namespace.ID
    var cache: ListRowCache
    var cacheRevision: Int

    var height: CGFloat { coverHeight + captionHeight + rowSpacing }
    var look: Look { cache.look }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.density == rhs.density && lhs.coverHeight == rhs.coverHeight && lhs.captionHeight == rhs.captionHeight
            && lhs.rowSpacing == rhs.rowSpacing && lhs.facts == rhs.facts && lhs.tagLimit == rhs.tagLimit
            && lhs.isDimmed == rhs.isDimmed && lhs.isSpoken == rhs.isSpoken && lhs.zoom == rhs.zoom
            && lhs.cache === rhs.cache && lhs.cacheRevision == rhs.cacheRevision
    }
}

struct WallCoverCell: View, Equatable {
    let entry: GalleryEntry
    var rank: Int?
    var isSelected = false
    let style: WallCellStyle

    var body: some View {
        #if DEBUG || HARNESS
        let _ = ListHarnessCells.note(entry.id)
        #endif
        let cache = style.cache
        let category = cache.category(entry.gallery.category)
        VStack(alignment: .leading, spacing: 0) {
            WallCellCover(entry: entry, rank: rank, isSelected: isSelected, tile: category.coverTile, style: style)
            switch style.density {
            case .large:
                WallCellLargeCaption(entry: entry, category: category, style: style)
                    .frame(height: style.captionHeight, alignment: .top)
            case .medium:
                WallCellMediumCaption(entry: entry, category: category, style: style)
                    .frame(height: style.captionHeight, alignment: .top)
            case .small:
                EmptyView()
            }
        }
        .frame(height: style.height, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            style.isSpoken
                ? cache.spokenGridLine(for: entry, rank: rank, footer: style.facts.rowFooter)
                : entry.title.core
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Passes the category tile directly as `ListCoverImage`'s placeholder, eliminating a second `.clipShape`.
private struct WallCellCover: View {
    let entry: GalleryEntry
    let rank: Int?
    let isSelected: Bool
    let tile: Color
    let style: WallCellStyle

    var body: some View {
        let cache = style.cache
        let shape = RoundedRectangle(cornerRadius: ListGridMetrics.coverRadius, style: .continuous)
        ListCoverImage(
            url: entry.gallery.coverURL, size: nil, cornerRadius: ListGridMetrics.coverRadius,
            placeholder: tile, failureCaption: cache.coverMissing, look: style.look
        )
        .opacity(style.isDimmed ? 0.5 : 1)
        .frame(maxWidth: .infinity)
        .frame(height: style.coverHeight)
        .overlay {
            shape.strokeBorder(isSelected ? cache.tint : cache.look.separator, lineWidth: isSelected ? 3 : 0.5)
        }
        .overlay(alignment: .bottomLeading) {
            if let rank { WallCellRank(rank: rank, density: style.density) }
        }
        .matchedTransitionSource(id: ReaderSourceID.row(gid: entry.id), in: style.zoom)
        .matchedTransitionSource(id: AnyHashable(entry.id), in: style.zoom)
    }
}

private struct WallCellRank: View {
    let rank: Int
    let density: WallDensity

    var body: some View {
        let font: Font = switch density {
        case .large: .title3.weight(.bold)
        case .medium: .subheadline.weight(.bold)
        case .small: .caption2.weight(.bold)
        }
        Text(verbatim: String(rank))
            .font(font)
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, density == .small ? 5 : 7)
            .padding(.vertical, 2)
            .background(.black.opacity(0.62), in: .rect(cornerRadius: 6, style: .continuous))
            .padding(density == .small ? 3 : 5)
    }
}

private struct WallCellMediumCaption: View {
    let entry: GalleryEntry
    let category: ListRowCache.CategoryInfo
    let style: WallCellStyle

    var body: some View {
        let cache = style.cache
        VStack(alignment: .leading, spacing: ListGridMetrics.mediumLineSpacing) {
            Text(entry.title.core)
                .font(cache.gridMediumTitleFont)
                .foregroundStyle(cache.look.label)
                .lineLimit(1)
            WallCellFacts(entry: entry, category: category, style: style)
                .font(.caption2)
        }
        .padding(.top, ListGridMetrics.mediumTop)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WallCellLargeCaption: View {
    let entry: GalleryEntry
    let category: ListRowCache.CategoryInfo
    let style: WallCellStyle

    var body: some View {
        let cache = style.cache
        // Filter non-language tags rather than `drop(while:)` so galleries starting with `reclass:`
        // don't leak trailing `language:` tags into the strip.
        let tags: [GalleryEntry.Tag] = style.tagLimit > 0
            ? Array(entry.tags.lazy.filter { $0.namespace != .language }.prefix(style.tagLimit))
            : []
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.title.core)
                .font(cache.gridLargeTitleFont)
                .foregroundStyle(cache.look.label)
                .lineLimit(2)
            if let credit = entry.credit {
                Text(credit)
                    .font(.caption)
                    .foregroundStyle(cache.look.secondaryLabel)
                    .lineLimit(1)
                    .padding(.top, ListGridMetrics.creditSpacing)
            }
            WallCellFacts(entry: entry, category: category, style: style)
                .font(.caption)
                .padding(.top, ListGridMetrics.factsSpacing)
            if !tags.isEmpty {
                WallCellTagLine(tags: tags, cache: cache)
                    .padding(.top, ListGridMetrics.tagSpacing)
            }
        }
        .padding(.top, ListGridMetrics.largeTop)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WallCellFacts: View {
    let entry: GalleryEntry
    let category: ListRowCache.CategoryInfo
    let style: WallCellStyle

    var body: some View {
        let folder = style.facts == .favorites ? entry.favorite?.folder : nil
        let dot = ListGridMetrics.dotSize
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: folder == nil ? 2.5 : dot / 2, style: .continuous)
                .fill(folder.map(FolderColor.color(forFolder:)) ?? category.color)
                .frame(width: dot, height: dot)
            Text(style.cache.gridFactsLine(
                for: entry, isLarge: style.density == .large, isHistory: style.facts == .history
            ))
            .foregroundStyle(style.cache.look.secondaryLabel)
            .lineLimit(1)
        }
    }
}

private struct WallCellTagLine: View {
    let tags: [GalleryEntry.Tag]
    let cache: ListRowCache
    private static let onLight = Color.black.opacity(0.72)
    private static let chipPadding = EdgeInsets(top: 2, leading: 6, bottom: 2, trailing: 6)

    var body: some View {
        let look = cache.look
        let height = cache.gridMetrics.chipHeight
        RowChipStripLayout(spacing: 4, height: height) {
            ForEach(tags) { tag in
                Text(cache.tagText(tag))
                    .foregroundStyle(tag.watchedColor.map { $0.isLight ? Self.onLight : .white } ?? look.secondaryLabel)
                    .padding(Self.chipPadding)
                    .background(tag.watchedColor?.color ?? look.fill3, in: .rect(cornerRadius: 6, style: .continuous))
            }
        }
        .font(.caption2)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }
}

struct WallPlaceholderCell: View {
    let style: WallCellStyle

    var body: some View {
        let look = style.cache.look
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: ListGridMetrics.coverRadius, style: .continuous)
                .fill(look.surface)
                .frame(height: style.coverHeight)
            switch style.density {
            case .large:
                bar(look, width: 150, height: 14).padding(.top, ListGridMetrics.largeTop + 2)
                bar(look, width: 96, height: 10).padding(.top, 10)
                bar(look, width: 124, height: 10).padding(.top, 10)
            case .medium:
                bar(look, width: 96, height: 10).padding(.top, ListGridMetrics.mediumTop + 2)
                bar(look, width: 64, height: 8).padding(.top, 6)
            case .small:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, minHeight: style.height, maxHeight: style.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func bar(_ look: Look, width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(look.surface)
            .frame(maxWidth: width, minHeight: height, maxHeight: height)
    }
}
