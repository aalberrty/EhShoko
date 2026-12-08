import EhModels
import SwiftUI

/// Why the last sign-in failed, under the sign-in button, with the web sign-in as the way on.
/// The forum's browser check gets words of its own: only the web page can answer it. Text on
/// the screen (content); its one button is glass like the sign-in button above it.
struct LoginFailureView: View {
    let error: AppError
    /// Opens the web sign-in; `nil` where it cannot open (domain fronting).
    let webLogin: (() -> Void)?

    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: Tokens.Spacing.medium) {
            if let title {
                Text(title)
                    .font(.headline)
                    .fontDesign(look.titleDesign)
                    .foregroundStyle(look.label)
            }
            Text(message)
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
            if let webLogin {
                Button(L10n.Localizable.LoginView.Button.webLogin, systemImage: "globe", action: webLogin)
                    .glassButtonStyle()
                    .buttonBorderShape(.capsule)
                    .padding(.top, Tokens.Spacing.small)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: String? {
        error == .challenged ? L10n.Localizable.LoginView.Challenge.title : error.headline
    }

    private var message: String {
        error == .challenged ? L10n.Localizable.LoginView.Challenge.body : error.alertText
    }
}
