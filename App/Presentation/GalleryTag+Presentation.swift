import EhModels
import SwiftUI

extension GalleryTag.Content {
    /// Chosen for contrast with `backgroundColor`.
    var textColor: Color? {
        backgroundColor.map { $0.isLight ? .secondary : .white }
    }
}
