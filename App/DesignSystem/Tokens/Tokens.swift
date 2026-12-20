import SwiftUI

/// Fixed spacing, radii and image metrics shared by every screen.
///
/// Nothing here is derived from the window or screen size. `nonisolated` so image processors can
/// read them off the main actor.
nonisolated enum Tokens {
    enum Spacing {
        static let xxSmall: CGFloat = 2
        static let xSmall: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
        static let xLarge: CGFloat = 20
        static let xxLarge: CGFloat = 30
    }

    enum Radius {
        /// Covers, previews and their placeholders.
        static let image: CGFloat = 8
        /// Tag chips and small filled controls.
        static let chip: CGFloat = 8
        /// Text fields embedded in rows.
        static let field: CGFloat = 8
        /// Floating cards such as the HUD.
        static let card: CGFloat = 28
    }

    /// Width / height ratios.
    enum Aspect {
        static let cover: CGFloat = 8 / 11
        static let preview: CGFloat = 8 / 11
    }

    enum Duration {
        static let imageFade: TimeInterval = 0.25
    }
}
