import EhFeatures
import EhModels
import SwiftUI

// What Shelf's and Wall's surfaces show in the same way: the quick searches as chips and the
// recently seen galleries as covers.

/// A scrolling row of quick searches: a bookmark in the tint and the words in the search
/// syntax's face, each chip in a 44 pt target. Tapping one searches it at once.
struct QuickSearchChips: View {
    let keywords: [SearchKeyword]
    let height: CGFloat
    let ground: Color
    let margin: CGFloat

    @Environment(\.searchFieldController) private var field
    @Environment(\.look) private var look

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(keywords, id: \.self) { keyword in
                    Button { field.search(keyword.keyword) } label: { chip(keyword.title) }
                        .buttonStyle(.plain)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, margin, for: .scrollContent)
    }

    private func chip(_ title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "bookmark")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title)
                .lookSyntaxDesign()
                .foregroundStyle(look.label)
        }
        .font(.footnote)
        .lineLimit(1)
        .padding(.leading, 10)
        .padding(.trailing, 13)
        .frame(minHeight: height)
        .background(ground, in: .capsule)
        .padding(.vertical, (44 - height) / 2)
        .contentShape(.rect)
    }
}

/// The last galleries opened as a scrolling row of covers 62 pt wide. A tap opens the gallery,
/// zooming out of its cover.
struct RecentlySeenCovers: View {
    let galleries: [Gallery]

    @Environment(\.openGallery) private var openGallery

    private static let cover = CGSize(width: 62, height: 89)

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                ForEach(galleries) { gallery in
                    Button { openGallery(gallery, from: .recentlySeen) } label: {
                        CoverImage(url: gallery.coverURL, size: Self.cover, cornerRadius: 8)
                            .galleryZoomSource(gallery.gid, from: .recentlySeen)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(gallery.trimmedTitle)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
    }
}

/// With no saved search, no recent search and nothing seen: one line saying what the field
/// takes.
struct SearchHint: View {
    @Environment(\.look) private var look

    var body: some View {
        Text(L10n.Localizable.Search.hint)
            .font(.subheadline)
            .foregroundStyle(look.secondaryLabel)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
    }
}
