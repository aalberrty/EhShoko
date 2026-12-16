import EhCore
import EhFeatures
import SwiftUI

/// Shows what is stored and never waits for the network. The app picks the site by itself
/// (`AccountSession+Site`), so there is no control for it.
struct SettingsAccountSection: View {
    @State private var model = AccountSettingModel()

    var body: some View {
        Section {
            SettingsAccountHeader(isSignedIn: model.isLoggedIn)
            if model.isLoggedIn {
                NavigationLink(value: Route.settings(.ehSetting)) {
                    SettingsRowLabel(symbol: "person.crop.circle", title: L10n.Localizable.Settings.Account.site)
                }
                cookiesRow
                SignOutRow(model: model)
            } else {
                NavigationLink(value: Route.settings(.login)) {
                    SettingsRowLabel(
                        symbol: "person.badge.key", title: L10n.Localizable.AccountSettingView.Button.login,
                        role: .tinted
                    )
                }
                cookiesRow
            }
        }
        .settingsRow()
    }

    private var cookiesRow: some View {
        NavigationLink(value: Route.settings(.account)) {
            SettingsRowLabel(symbol: "key", title: L10n.Localizable.Settings.Account.cookies)
        }
    }
}

private struct SettingsAccountHeader: View {
    let isSignedIn: Bool

    @Environment(UserStore.self) private var user
    @Environment(\.look) private var look

    private static let avatarSize: CGFloat = 56

    var body: some View {
        HStack(spacing: Tokens.Spacing.medium) {
            avatar
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(look.label)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(look.secondaryLabel)
                }
            }
        }
        .padding(.vertical, Tokens.Spacing.xSmall)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var avatar: some View {
        if isSignedIn, let file = user.pictureFile {
            AccountPicture(fileName: file, size: Self.avatarSize) { defaultAvatar }
                .accessibilityHidden(true)
        } else {
            defaultAvatar
        }
    }

    private var defaultAvatar: some View {
        let size = Self.avatarSize
        return Image(systemName: "person.crop.circle")
            .font(.system(size: size * 0.5))
            .foregroundStyle(look.secondaryLabel)
            .frame(width: size, height: size)
            .background(look.fill, in: .circle)
            .accessibilityHidden(true)
    }

    private var title: String {
        guard isSignedIn else { return L10n.Localizable.Settings.Account.signedOut }
        return user.displayName ?? L10n.Localizable.Settings.Account.signedIn
    }

    /// "Signed in" until the credits are known; what an account is for while signed out.
    private var subtitle: String? {
        guard isSignedIn else { return L10n.Localizable.Settings.Account.SignedOut.body }
        if let credits = user.credits {
            return L10n.Localizable.Settings.Account.SignedIn.credits(credits)
        }
        return user.displayName == nil ? nil : L10n.Localizable.Settings.Account.signedIn
    }
}

private struct SignOutRow: View {
    @Bindable var model: AccountSettingModel

    var body: some View {
        Button {
            model.isConfirmingLogout = true
        } label: {
            SettingsRowLabel(
                symbol: "rectangle.portrait.and.arrow.right", title: L10n.Localizable.AccountSettingView.Button.logout,
                role: .destructive
            )
        }
        .confirmationDialog(
            L10n.Localizable.ConfirmationDialog.Title.logout,
            isPresented: $model.isConfirmingLogout,
            titleVisibility: .visible
        ) {
            Button(L10n.Localizable.ConfirmationDialog.Button.logout, role: .destructive) {
                Task { await model.logout() }
            }
        }
    }
}
