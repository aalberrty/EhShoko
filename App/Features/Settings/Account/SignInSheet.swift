import EhCore
import EhFeatures
import SwiftUI

extension View {
    /// Presents the sign-in sheet from the surface that is on top (`topmostSheets`).
    func signInSheet(router: AppRouter, isTopmost: Bool) -> some View {
        modifier(SignInPresenter(router: router, isTopmost: isTopmost))
    }
}

private struct SignInPresenter: ViewModifier {
    let router: AppRouter
    let isTopmost: Bool

    func body(content: Content) -> some View {
        content.sheet(isPresented: isPresented, onDismiss: { router.signInDidClose() }) {
            SignInSheet(router: router)
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { isTopmost && router.isSignInPresented },
            set: { if !$0, isTopmost { router.dismissSignIn() } }
        )
    }
}

/// One sheet for the whole sign-in: small with the two ways in, full height for the forum's
/// own page, small again to say who signed in, and then it closes.
/// The sheet is the system's (no `presentationBackground`), so below full height it is glass
/// on iOS 26; nothing on it is glass.
struct SignInSheet: View {
    let router: AppRouter

    @State private var model = SignInModel()
    @State private var smallHeight = SignInMetrics.firstHeight

    var body: some View {
        Group {
            switch model.step {
            case .start:
                SignInSmallStep(height: $smallHeight, close: { router.dismissSignIn() }) {
                    SignInStart(
                        didFail: model.didFail,
                        openWebPage: { model.openWebPage() },
                        useCookies: { router.signInWithCookies() }
                    )
                }
            case .web(let url):
                AccountWebView(url: url) { model.webSignInDidFinish(cookies: $0) }
            case .done:
                SignInSmallStep(height: $smallHeight) { SignInDone() }
            }
        }
        // One height per step: the small steps cannot be pulled up, the forum's page not down.
        .presentationDetents(model.isOnWebPage ? [.large] : [.height(smallHeight)])
        .presentationDragIndicator(.visible)
        .presentationSizing(.form)
        .animation(.snappy, value: model.step)
        .task(id: model.step) { await model.confirm() }
        .onChange(of: model.isFinished) { _, isFinished in if isFinished { router.dismissSignIn() } }
        .sensoryFeedback(.impact(weight: .light), trigger: model.isOnWebPage) { _, isOnWebPage in isOnWebPage }
        .sensoryFeedback(.success, trigger: model.step) { _, step in step == .done }
        .sensoryFeedback(.error, trigger: model.didFail) { _, didFail in didFail }
    }
}

private enum SignInMetrics {
    /// The sheet's height until the first step has been measured.
    static let firstHeight: CGFloat = 372
    static let portrait: CGFloat = 76
    static let ringGap: CGFloat = 8
    static let topInset: CGFloat = 32
    static let contentWidth: CGFloat = 420
}

/// A step at the sheet's small height. The step's own height becomes the sheet's, so it fits
/// every text size; past the screen's height it scrolls.
private struct SignInSmallStep<Content: View>: View {
    @Binding var height: CGFloat
    var close: (() -> Void)?
    @ViewBuilder let content: Content

    @Environment(\.look) private var look

    var body: some View {
        ViewThatFits(in: .vertical) {
            measured
            ScrollView { measured }.scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if let close {
                Button(action: close) {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(look.secondaryLabel)
                        .frame(width: 30, height: 30).background(look.fill2, in: .circle)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.plain).padding(Tokens.Spacing.small)
                .accessibilityLabel(L10n.Localizable.Common.close)
            }
        }
    }

    private var measured: some View {
        content
            .multilineTextAlignment(.center)
            .padding(.horizontal, Tokens.Spacing.xLarge)
            .padding(.top, SignInMetrics.topInset)
            .frame(maxWidth: SignInMetrics.contentWidth)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height = $0 }
    }
}

private struct SignInStart: View {
    let didFail: Bool
    let openWebPage: () -> Void
    let useCookies: () -> Void

    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint

    private typealias Words = L10n.Localizable.LoginView

    var body: some View {
        VStack(spacing: 0) {
            // The ring is the place the account's picture takes once it is known.
            AccountPortrait(pictureFile: nil, size: SignInMetrics.portrait)
                .padding(SignInMetrics.ringGap)
                .overlay {
                    Circle().strokeBorder(look.tertiaryLabel, style: StrokeStyle(lineWidth: 2, dash: [5, 5]))
                }
                .accessibilityHidden(true)
            Text(Words.Title.login)
                .font(.title.bold()).fontDesign(look.titleDesign).foregroundStyle(look.label)
                .padding(.top, Tokens.Spacing.large).accessibilityAddTraits(.isHeader)
            Text(Words.account)
                .font(.callout).foregroundStyle(look.secondaryLabel).padding(.top, Tokens.Spacing.xxSmall)
            if didFail {
                Label {
                    Text(Words.Failed.unfinished).foregroundStyle(look.secondaryLabel)
                } icon: {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.red)
                }
                .font(.subheadline).padding(.top, Tokens.Spacing.medium)
            }
            // A filled button, not a glass one: the sheet under it is glass.
            Button(action: openWebPage) {
                Label(Words.Button.webLogin, systemImage: "globe").fontWeight(.semibold).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
            .foregroundStyle(onTint)
            .padding(.top, Tokens.Spacing.xLarge + Tokens.Spacing.xSmall)
            Button(Words.Button.useCookies, action: useCookies)
                .frame(minHeight: 44)
                .padding(.top, Tokens.Spacing.xSmall).padding(.bottom, Tokens.Spacing.small)
        }
    }
}

private struct SignInDone: View {
    @Environment(UserStore.self) private var user
    @Environment(\.look) private var look

    var body: some View {
        let signedIn = L10n.Localizable.Settings.Account.signedIn
        VStack(spacing: 0) {
            AccountPortrait(pictureFile: user.pictureFile, size: SignInMetrics.portrait)
                .padding(SignInMetrics.ringGap).accessibilityHidden(true)
            // The forum's name is known only when its profile page could be read.
            Text(user.knownName ?? signedIn)
                .font(.title.bold()).fontDesign(look.titleDesign).foregroundStyle(look.label)
                .padding(.top, Tokens.Spacing.large)
            Group {
                if user.knownName == nil { check } else {
                    Label { Text(signedIn).foregroundStyle(look.secondaryLabel) } icon: { check }
                }
            }
            .font(.callout).padding(.top, Tokens.Spacing.xSmall)
            .padding(.bottom, SignInMetrics.topInset)
        }
        .accessibilityElement(children: .combine)
        // The sheet closes by itself, so VoiceOver is told what it said.
        .onAppear {
            AccessibilityNotification.Announcement(
                [user.knownName, signedIn].compactMap(\.self).joined(separator: ", ")
            ).post()
        }
    }

    private var check: some View {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
    }
}
