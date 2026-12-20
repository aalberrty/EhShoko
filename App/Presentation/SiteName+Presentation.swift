import EhModels
import Foundation

/// The site's English words for countries, H@H regions and languages, in the app's language.
///
/// `SiteNames.strings` is keyed by the site's word; a word it does not have is shown as it is.
enum SiteName {
    static func localized(_ name: String) -> String {
        Bundle.main.localizedString(forKey: name, value: name, table: "SiteNames")
    }
}

extension Language {
    var localizedName: String { SiteName.localized(rawValue) }
}
