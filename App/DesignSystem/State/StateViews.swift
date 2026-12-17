import SwiftUI

/// Full-screen loading indicator.
struct LoadingStateView: View {
    var title = L10n.Localizable.LoadingView.Title.loading
    @Environment(\.look) private var look

    var body: some View {
        ProgressView {
            Text(title).foregroundStyle(look.secondaryLabel)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Nothing to show.
struct EmptyStateView: View {
    var body: some View {
        ErrorStateView(message: L10n.Localizable.ErrorView.Title.notFound, systemImage: "questionmark.circle.fill")
    }
}

/// What went wrong, full screen: a large symbol, the message, and a glass button (a filled one
/// where `statusActionForm` asks) unless retrying cannot help. Colours and the title's face come
/// from the look. The view has no background, so it sits on whatever ground the screen draws.
struct ErrorStateView: View {
    var title: String?
    let message: String
    let systemImage: String
    var retryTitle = L10n.Localizable.ErrorView.Button.retry
    var retry: (() -> Void)?

    @Environment(\.look) private var look
    @Environment(\.statusActionForm) private var actionForm
    @Environment(\.onTint) private var onTint

    var body: some View {
        ContentUnavailableView {
            Label {
                if let title {
                    Text(title)
                        .fontDesign(look.titleDesign)
                        .foregroundStyle(look.label)
                }
            } icon: {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(look.tertiaryLabel)
            }
        } description: {
            Text(message)
                .foregroundStyle(look.secondaryLabel)
        } actions: {
            if let retry {
                let button = Button(retryTitle, action: retry).buttonBorderShape(.capsule)
                switch actionForm {
                case .glass:
                    button.glassButtonStyle()
                case .filled:
                    button
                        .buttonStyle(.borderedProminent)
                        // The style draws its label white, which vanishes on a light tint.
                        .foregroundStyle(onTint)
                }
            }
        }
    }
}

/// How the status views draw their button.
enum StatusActionForm {
    /// Glass: the view stands alone on its screen, above no other glass.
    case glass
    /// A pill filled with the tint: the view is inside scrolling content or on a glass sheet,
    /// where glass would be in the content or on glass.
    case filled
}

extension EnvironmentValues {
    @Entry var statusActionForm: StatusActionForm = .glass
}

extension View {
    /// Draws the buttons of the status views inside as `form`: `.filled` for one placed in
    /// scrolling content or on a sheet below full height.
    func statusActionForm(_ form: StatusActionForm) -> some View {
        environment(\.statusActionForm, form)
    }
}
