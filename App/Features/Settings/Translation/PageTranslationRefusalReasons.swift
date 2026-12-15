import EhCore
import SwiftUI

/// Why this device cannot translate pages, in the top card of Settings › Translation: each
/// reason the check found, and under it what was measured.
struct PageTranslationRefusalReasons: View {
    let refusal: PageTranslationDeviceRefusal

    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
            ForEach(refusal.reasons, id: \.self) { reason in
                VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                    Text(reason.reason)
                        .font(.subheadline)
                        .foregroundStyle(look.label)
                    if let figure = reason.figure {
                        Text(figure)
                            .font(.footnote)
                            .foregroundStyle(look.secondaryLabel)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
