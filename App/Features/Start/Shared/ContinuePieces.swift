import EhFeatures
import SwiftUI

extension ContinueItem {
    /// "Page 87 of 212".
    var pageText: String {
        L10n.Localizable.Reader.Page.of(page, pageCount)
    }

    /// "Page 87 of 212 · 41%".
    var progressText: String {
        L10n.Localizable.Shell.Continue.progress(page, pageCount, Int((fraction * 100).rounded()))
    }

    /// The title and how far into it reading is, for VoiceOver.
    var spokenProgress: String {
        "\(title.core), \(progressText)"
    }
}

/// A 4 pt bar, both ends rounded: the share read in the tint over the look's fill. The fill is
/// a shape that takes its width from the bar's own bounds, so nothing measures the layout.
struct ContinueProgressBar: View {
    let fraction: Double
    @Environment(\.look) private var look

    var body: some View {
        Capsule()
            .fill(look.fill2)
            .overlay {
                Fill(fraction: fraction)
                    .fill(.tint)
                    .flipsForRightToLeftLayoutDirection(true)
            }
            .frame(height: 4)
    }

    private nonisolated struct Fill: Shape {
        let fraction: Double

        func path(in rect: CGRect) -> Path {
            var filled = rect
            filled.size.width *= min(max(fraction, 0), 1)
            return Path(roundedRect: filled, cornerRadius: rect.height / 2)
        }
    }
}
