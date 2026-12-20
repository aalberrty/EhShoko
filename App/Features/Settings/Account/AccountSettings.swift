import Dependencies
import EhCore
import EhFeatures
import EhModels
import EhNetworking
import ImageIO
import SwiftUI

/// Loads the saved forum picture directly via ImageIO off the main actor (zero Kingfisher).
struct AccountPicture<Fallback: View>: View {
    let fileName: String
    let size: CGFloat
    @ViewBuilder let fallback: () -> Fallback

    @Dependency(\.accountPictures) private var pictures
    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable().aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size).clipShape(.circle)
            } else { fallback() }
        }
        .task(id: fileName) {
            guard let url = pictures.fileURL(named: fileName) else { image = nil; return }
            let maxPixels = max(1, Int((size * displayScale).rounded(.up)))
            let decoded = await Self.decodeThumbnail(at: url, maxPixels: maxPixels)
            if !Task.isCancelled { image = decoded }
        }
    }

    @concurrent
    nonisolated private static func decodeThumbnail(at url: URL, maxPixels: Int) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

struct SettingsAccountSection: View {
    @State private var model = AccountSettingModel()
    @Environment(UserStore.self) private var user
    @Environment(\.look) private var look

    private typealias Words = L10n.Localizable.Settings.Account
    private static let avatarSize: CGFloat = 56

    var body: some View {
        Section {
            header
            if model.isLoggedIn {
                NavigationLink(value: Route.settings(.ehSetting)) {
                    SettingsRowLabel(symbol: "person.crop.circle", title: Words.site)
                }
                cookiesRow
                Button { model.isConfirmingLogout = true } label: {
                    SettingsRowLabel(
                        symbol: "rectangle.portrait.and.arrow.right",
                        title: L10n.Localizable.AccountSettingView.Button.logout, role: .destructive
                    )
                }
                .confirmationDialog(
                    L10n.Localizable.ConfirmationDialog.Title.logout,
                    isPresented: $model.isConfirmingLogout, titleVisibility: .visible
                ) {
                    Button(L10n.Localizable.ConfirmationDialog.Button.logout, role: .destructive) {
                        Task { await model.logout() }
                    }
                }
            } else {
                NavigationLink(value: Route.settings(.login)) {
                    SettingsRowLabel(
                        symbol: "person.badge.key",
                        title: L10n.Localizable.AccountSettingView.Button.login, role: .tinted
                    )
                }
                cookiesRow
            }
        }.settingsRow()
    }

    private var cookiesRow: some View {
        NavigationLink(value: Route.settings(.account)) { SettingsRowLabel(symbol: "key", title: Words.cookies) }
    }

    private var header: some View {
        let title = model.isLoggedIn ? (user.displayName ?? Words.signedIn) : Words.signedOut
        let subtitle: String? = if !model.isLoggedIn { nil }
        else if let credits = user.credits { Words.SignedIn.credits(credits) }
        else { user.displayName == nil ? nil : Words.signedIn }
        return HStack(spacing: Tokens.Spacing.medium) {
            if model.isLoggedIn, let file = user.pictureFile {
                AccountPicture(fileName: file, size: Self.avatarSize) { defaultAvatar }.accessibilityHidden(true)
            } else { defaultAvatar }
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(look.label)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(look.secondaryLabel) }
            }
        }
        .padding(.vertical, Tokens.Spacing.xSmall).accessibilityElement(children: .combine)
    }

    private var defaultAvatar: some View {
        Image(systemName: "person.crop.circle").font(.system(size: Self.avatarSize * 0.5))
            .foregroundStyle(look.secondaryLabel)
            .frame(width: Self.avatarSize, height: Self.avatarSize).background(look.fill, in: .circle)
            .accessibilityHidden(true)
    }
}

struct SiteAccountSection: View {
    @State private var model = AccountSettingModel()
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    var body: some View {
        @Bindable var settings = settings
        Section {
            if model.isTagsManagementAvailable {
                Button { model.presentTagsManagement() } label: {
                    HStack {
                        Text(L10n.Localizable.AccountSettingView.Button.tagsManagement).foregroundStyle(look.label)
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
            }
            Toggle(L10n.Localizable.AccountSettingView.Title.showsNewDawnGreeting, isOn: $settings.showsNewDawnGreeting)
        }
        .settingsRow()
        .sheet(item: $model.destination) { switch $0 { case .webView(let url): AccountWebView(url: url) } }
        .sensoryFeedback(.impact(weight: .light), trigger: model.destination) { _, new in new != nil }
    }
}

struct AccountSettingScreen: View {
    @State private var model = AccountSettingModel()
    @State private var hud: HUDConfiguration?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            cookieSection(.ehentai, $model.ehCookies, [.memberID, .passHash])
            cookieSection(.exhentai, $model.exCookies, [.igneous, .memberID, .passHash])
        }
        .settingsFormStyle()
        .navigationTitle(L10n.Localizable.Settings.Account.cookies)
        .hud($hud)
        .sensoryFeedback(.success, trigger: model.copyCount)
        .onChange(of: model.copyCount) { hud = .copiedToClipboard }
        .onChange(of: model.cookieRevision, initial: true) { model.syncCookies() }
        .onDisappear { model.commitPendingEdits() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.commitPendingEdits() } }
    }

    private func cookieSection(
        _ host: GalleryHost, _ cookies: Binding<CookiesState>, _ fields: [AccountSettingModel.CookieField]
    ) -> some View {
        Section {
            ForEach(fields, id: \.self) { field in
                CookieRow(cookie: cookies[field: field]) { model.commit(field, host: host) }
            }
            Button(L10n.Localizable.AccountSettingView.Button.copyCookies) { model.copyCookies(host: host) }
                .font(.subheadline)
        } header: { Text(verbatim: host.rawValue).settingsSectionHeader() }
        .settingsRow()
    }
}

private struct CookieRow: View {
    @Binding var cookie: CookieState
    let commit: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        let isValid = cookie.value.status == .valid
        let statusText: String = switch cookie.value.status {
        case .valid: L10n.Localizable.Settings.Translation.Source.Token.kept
        case .notFound: L10n.Localizable.Struct.CookieValue.LocalizedString.none
        case .expired: L10n.Localizable.Struct.CookieValue.LocalizedString.expired
        case .mystery: L10n.Localizable.Struct.CookieValue.LocalizedString.mystery
        }
        let placeholder = isValid ? cookie.value.rawValue : statusText
        // Include status in the field's accessibility label when the prompt isn't already voicing it.
        let fieldLabel = cookie.editingText.isEmpty && cookie.value.status == .notFound
            ? cookie.key : "\(cookie.key), \(statusText)"
        LabeledContent {
            HStack(spacing: Tokens.Spacing.small) {
                TextField(text: $cookie.editingText, prompt: Text(placeholder)) { Text(verbatim: fieldLabel) }
                    .accessibilityLabel(Text(verbatim: fieldLabel))
                    .multilineTextAlignment(.trailing).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().submitLabel(.done).focused($isFocused)
                    .onSubmit(commit).onChange(of: isFocused) { _, focused in if !focused { commit() } }
                Image(systemName: isValid ? "checkmark.circle" : "xmark.circle")
                    .foregroundStyle(isValid ? .green : .red).accessibilityHidden(true)
            }
        } label: { Text(verbatim: cookie.key) }
    }
}

private extension CookiesState {
    subscript(field field: AccountSettingModel.CookieField) -> CookieState {
        get {
            switch field {
            case .igneous: igneous
            case .memberID: memberID
            case .passHash: passHash
            }
        }
        set {
            switch field {
            case .igneous: igneous = newValue
            case .memberID: memberID = newValue
            case .passHash: passHash = newValue
            }
        }
    }
}
