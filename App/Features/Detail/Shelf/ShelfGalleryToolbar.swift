import EhFeatures
import EhModels
import SwiftUI

/// The page's top bar (`shelf.md` section 4, item 1): the system's Back, then Share and More,
/// which the system draws as one glass group. More holds Gallery infos, Similar galleries,
/// Archive and Torrents; it opens once the page has loaded.
struct ShelfGalleryToolbar: ToolbarContent {
    let model: GalleryDetailModel
    let similar: (String) -> Void

    var body: some ToolbarContent {
        if let url = model.gallery.galleryURL {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: url) {
                    Label(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up")
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button(L10n.Localizable.GalleryInfosView.Title.galleryInfos, systemImage: "info.circle") {
                    model.destination = .galleryInfos
                }
                Button(L10n.Localizable.Gallery.Action.similar, systemImage: "photo.on.rectangle.angled") {
                    if let keyword = model.similarGalleryKeyword { similar(keyword) }
                }
                Section {
                    Button(L10n.Localizable.Gallery.Action.archive, systemImage: "arrow.down.circle") {
                        model.showArchives()
                    }
                    .disabled(!model.canOpenArchives)
                    Button(model.torrentsTitle, systemImage: "square.and.arrow.down") {
                        model.showTorrents()
                    }
                    .disabled(model.torrentCount == 0)
                }
            } label: {
                // The symbol carries the system's localized "More" label for VoiceOver.
                Image(systemName: "ellipsis")
            }
            .disabled(!model.isMenuEnabled)
        }
    }
}
