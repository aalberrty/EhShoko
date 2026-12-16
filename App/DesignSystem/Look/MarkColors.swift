import EhModels
import SwiftUI

// The colours every look shares: the site's ten category hues and nine namespace hues, each with
// a variant for light and one for dark grounds, and the site's ten favourites folder colours.
// They live in the asset catalog under `Look/`, the first two named as their cases' raw values.

extension EhModels.Category {
    /// The category's hue for marks, dots and bars. Private galleries take Misc's.
    nonisolated var markColor: Color {
        let named = self == .private ? .misc : self
        return Color("Look/Category/\(named.rawValue)")
    }
}

extension TagNamespace {
    /// The namespace's hue for its label, dot or small capitals. Language, reclass and temp
    /// take Other's grey.
    nonisolated var markColor: Color {
        let named: TagNamespace = switch self {
        case .language, .reclass, .temp: .other
        default: self
        }
        return Color("Look/Namespace/\(named.rawValue)")
    }
}

/// The site's ten favourites folder colours, by folder index.
nonisolated enum FolderColor {
    static func color(forFolder index: Int) -> Color {
        Color("Look/Folder/Folder \(min(max(index, 0), 9))")
    }
}
