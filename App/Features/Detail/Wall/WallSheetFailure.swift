import EhModels
import SwiftUI

/// A sheet's content could not be loaded: what went wrong and Retry as a fill, because the
/// sheet under it is glass below full height.
struct WallSheetFailure: View {
    let error: AppError
    let retry: () -> Void

    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: Tokens.Spacing.medium) {
            Image(systemName: error.symbol.rawValue)
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(look.tertiaryLabel)
                .accessibilityHidden(true)
            Text(error.alertText)
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
                .multilineTextAlignment(.center)
            WallRetryButton(retry: retry)
        }
        .padding(.horizontal, Tokens.Spacing.xLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
