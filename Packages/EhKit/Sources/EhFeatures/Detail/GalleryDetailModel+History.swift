import EhModels
import Foundation

// The history's record of the gallery: written when the page opens, and again with the
// gallery's new address when the client found it on exhentai.org, so that history and
// Continue reopen it there.
extension GalleryDetailModel {
    /// Writes `gallery` to the history, after any earlier write of this screen, so the
    /// history ends with the latest address.
    func record(_ gallery: Gallery) {
        let previous = recording
        let database = database
        recording = Task {
            await previous?.value
            try? await database.recordOpened(gallery)
        }
    }

    /// Takes the address the page was loaded from when it is not the gallery's: the client
    /// found the gallery on exhentai.org. The reader, the actions and the history follow it.
    func follow(_ galleryURL: URL?) {
        guard let galleryURL, galleryURL != gallery.galleryURL else { return }
        gallery = gallery.moved(to: galleryURL)
        record(gallery)
    }
}
