import EhFeatures
import EhModels

extension GalleryDetailModel {
    /// "Torrents · 3", or "Torrents" for a gallery that has none.
    var torrentsTitle: String {
        typealias Action = L10n.Localizable.Gallery.Action
        return torrentCount > 0 ? Action.Torrents.count(torrentCount) : Action.torrents
    }
}

extension [GalleryTag] {
    /// Whether the gallery carries the "translated" language tag.
    var sayTranslated: Bool {
        contains { tag in
            tag.namespace == .language && tag.contents.contains { $0.text == "translated" }
        }
    }
}

// `Error` types stay nonisolated under the target's default isolation; this reads `L10n`.
@MainActor
extension AppError {
    /// Why the page shown is the saved one.
    var savedPageNotice: String {
        self == .networkingFailed ? L10n.Localizable.Gallery.offline : headline ?? L10n.Localizable.Gallery.offline
    }
}
