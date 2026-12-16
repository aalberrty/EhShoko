import Foundation

/// What a HUD shows. A loading HUD stays until it is cleared; every other hides itself after a
/// second.
struct HUDConfiguration: Equatable {
    enum Kind: Equatable {
        case loading
        case success
        case error
        /// Any SF Symbol, tinted with the accent colour.
        case symbol(String)
    }

    let kind: Kind
    let title: String
    var caption: String?

    /// The text VoiceOver announces when the HUD appears.
    var announcement: String {
        [title, caption].compactMap(\.self).joined(separator: ", ")
    }
}

extension HUDConfiguration {
    static var loading: Self { HUDConfiguration(kind: .loading, title: L10n.Localizable.Hud.Title.loading) }
    static var communicating: Self { HUDConfiguration(kind: .loading, title: L10n.Localizable.Hud.Title.communicating) }
    static var error: Self { error(caption: nil) }
    static var savedToPhotoLibrary: Self { success(caption: L10n.Localizable.Hud.Caption.savedToPhotoLibrary) }
    static var copiedToClipboard: Self { success(caption: L10n.Localizable.Hud.Caption.copiedToClipboard) }

    static func error(caption: String?) -> Self {
        HUDConfiguration(kind: .error, title: L10n.Localizable.Hud.Title.error, caption: caption)
    }

    static func success(caption: String?) -> Self {
        HUDConfiguration(kind: .success, title: L10n.Localizable.Hud.Title.success, caption: caption)
    }

    static func symbol(_ systemName: String, title: String) -> Self {
        HUDConfiguration(kind: .symbol(systemName), title: title)
    }
}
