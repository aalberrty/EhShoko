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

/// The account's round picture: the forum's picture kept on the device, else a person symbol.
struct AccountPortrait: View {
    let pictureFile: String?
    let size: CGFloat
    @Environment(\.look) private var look

    var body: some View {
        if let pictureFile { AccountPicture(fileName: pictureFile, size: size) { symbol } } else { symbol }
    }

    private var symbol: some View {
        Image(systemName: "person.crop.circle").font(.system(size: size * 0.5))
            .foregroundStyle(look.secondaryLabel)
            .frame(width: size, height: size).background(look.fill, in: .circle)
            .accessibilityHidden(true)
    }
}

extension UserStore {
    /// The forum name, when the profile page gave one.
    var knownName: String? { displayName?.isEmpty == false ? displayName : nil }
}

struct SettingsAccountSection: View {
    @State private var model = AccountSettingModel()
    @State private var logoutCount = 0
    @Environment(UserStore.self) private var user
    @Environment(AppRouter.self) private var appRouter: AppRouter?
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
                    HStack {
                        SettingsRowLabel(
                            symbol: "rectangle.portrait.and.arrow.right",
                            title: L10n.Localizable.AccountSettingView.Button.logout, role: .destructive
                        )
                        if model.isLoggingOut {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(model.isLoggingOut)
                .confirmationDialog(
                    L10n.Localizable.ConfirmationDialog.Title.logout,
                    isPresented: $model.isConfirmingLogout, titleVisibility: .visible
                ) {
                    Button(L10n.Localizable.ConfirmationDialog.Button.logout, role: .destructive) {
                        Task {
                            await model.logout()
                            if !model.isLoggedIn { logoutCount += 1 }
                        }
                    }
                }
            } else {
                // The sign-in is a sheet of its own, over Settings.
                Button { appRouter?.presentSignIn() } label: {
                    SettingsRowLabel(
                        symbol: "person.badge.key",
                        title: L10n.Localizable.AccountSettingView.Button.login, role: .tinted
                    )
                }
                cookiesRow
            }
        }
        .settingsRow()
        .animation(.default, value: model.isLoggedIn)
        .sensoryFeedback(.success, trigger: logoutCount)
    }

    private var cookiesRow: some View {
        NavigationLink(value: Route.settings(.account)) { SettingsRowLabel(symbol: "key", title: Words.cookies) }
    }

    private var header: some View {
        let displayName = user.knownName
        let credits = user.credits?.isEmpty == false ? user.credits : nil
        let title = model.isLoggedIn ? (displayName ?? Words.signedIn) : Words.signedOut
        let subtitle: String? = if !model.isLoggedIn { nil }
        else if let credits { Words.SignedIn.credits(credits) }
        else { displayName == nil ? nil : Words.signedIn }
        return HStack(spacing: Tokens.Spacing.medium) {
            AccountPortrait(pictureFile: model.isLoggedIn ? user.pictureFile : nil, size: Self.avatarSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxSmall) {
                Text(title).font(.title3.weight(.semibold)).foregroundStyle(look.label)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(look.secondaryLabel) }
            }
        }
        .padding(.vertical, Tokens.Spacing.xSmall).accessibilityElement(children: .combine)
    }
}

struct SiteAccountSection: View {
    @State private var model = AccountSettingModel()
    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    var body: some View {
        @Bindable var settings = settings
        Section {
            Button { model.presentTagsManagement() } label: {
                HStack {
                    Text(L10n.Localizable.AccountSettingView.Button.tagsManagement).foregroundStyle(look.label)
                    Spacer()
                    Image(systemName: "arrow.up.forward")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .contentShape(.rect)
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
        .sensoryFeedback(.success, trigger: model.cookieCommitCount)
        .onChange(of: model.copyCount) { hud = .copiedToClipboard }
        .onChange(of: model.cookieCommitCount) { hud = .saved }
        .onChange(of: model.cookieRevision, initial: true) { model.syncCookies() }
        .onDisappear { model.commitPendingEdits() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { model.commitPendingEdits() } }
    }

    private func cookieSection(
        _ host: GalleryHost, _ cookies: Binding<CookiesState>, _ fields: [AccountSettingModel.CookieField]
    ) -> some View {
        let hasCookies = fields.contains { cookies.wrappedValue[field: $0].value.status != .notFound }
        return Section {
            ForEach(fields, id: \.self) { field in
                CookieRow(cookie: cookies[field: field]) { model.commit(field, host: host) }
            }
            Button(L10n.Localizable.AccountSettingView.Button.copyCookies) { model.copyCookies(host: host) }
                .font(.subheadline)
                .disabled(!hasCookies)
        } header: {
            Text(verbatim: host.rawValue).settingsSectionHeader()
        } footer: {
            if host == .exhentai {
                Text(L10n.Localizable.AccountSettingView.Cookies.footer).settingsFootnote()
            }
        }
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
        case .valid: L10n.Localizable.Struct.CookieValue.LocalizedString.valid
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
                    .foregroundStyle(isValid ? .green : .red)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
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
