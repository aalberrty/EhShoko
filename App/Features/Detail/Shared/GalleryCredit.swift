import EhFeatures
import EhModels
import SwiftUI

/// The circle and the artists the shown title names. A tap searches the one name it holds;
/// with several, it offers each.
struct GalleryCredit<Label: View>: View {
    let model: GalleryDetailModel
    let title: ShownGalleryTitle
    let search: (String) -> Void
    @ViewBuilder let label: Label

    var body: some View {
        let names = title.parsed.artists.count + (title.parsed.circle == nil ? 0 : 1)
        Group {
            if names > 1 {
                Menu {
                    // Built when the menu opens.
                    ForEach(searches) { target in
                        Button(L10n.Localizable.List.Action.searchArtist(target.name), systemImage: target.systemImage) {
                            search(target.keyword)
                        }
                    }
                } label: {
                    label
                }
                .menuStyle(.button)
            } else {
                Button {
                    if let target = searches.first { search(target.keyword) }
                } label: {
                    label
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// Matched against the gallery's tags only when they are asked for, so the heading does not
    /// follow the tags.
    private var searches: [GalleryCreditSearch] {
        var gallery = model.gallery
        gallery.title = title.full
        if !model.tagRows.isEmpty { gallery.tags = model.tagRows.map(\.tag) }
        return GalleryCreditSearch.targets(for: GalleryEntry(gallery: gallery))
    }
}
