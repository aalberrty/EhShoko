import SwiftUI

extension View {
    /// Blurs the view for privacy, e.g. while the app is inactive or locked (legacy `autoBlur`).
    ///
    /// Touches are ignored while the blur is visible. The radius change animates briefly.
    func autoBlur(radius: Double) -> some View {
        blur(radius: radius)
            .allowsHitTesting(radius < 1)
            .accessibilityHidden(radius >= 1)
            .animation(.linear(duration: 0.1), value: radius)
    }
}
