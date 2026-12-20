import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation
import Observation

/// Account settings screen: login/logout state and editable per-host cookies.
@Observable public final class AccountSettingModel {
    nonisolated public enum CookieField: Hashable, Sendable, CaseIterable {
        case igneous
        case memberID
        case passHash

        var keyPath: WritableKeyPath<CookiesState, CookieState> {
            switch self {
            case .igneous: \.igneous
            case .memberID: \.memberID
            case .passHash: \.passHash
            }
        }
    }

    nonisolated public enum Destination: Hashable, Sendable, Identifiable {
        case webView(URL)

        public var id: Self { self }
    }

    public var ehCookies: CookiesState = .empty(.ehentai)
    public var exCookies: CookiesState = .empty(.exhentai)
    public var destination: Destination?
    public var isConfirmingLogout = false
    public private(set) var copyCount = 0
    public private(set) var cookieCommitCount = 0
    public private(set) var isLoggingOut = false

    @ObservationIgnored private var loadedRevision: Int?

    @ObservationIgnored @Dependency(\.cookieStore) private var cookies
    @ObservationIgnored @Dependency(\.accountSession) private var session
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.clipboardClient) private var clipboard
    @ObservationIgnored @Dependency(\.accountPictures) private var pictures

    public init() {}

    public var isLoggedIn: Bool { session.isLoggedIn }
    public var cookieRevision: Int { session.cookieRevision }

    public func loadCookies() {
        loadedRevision = session.cookieRevision
        ehCookies = cookies.loadCookiesState(host: .ehentai)
        exCookies = cookies.loadCookiesState(host: .exhentai)
    }

    public func syncCookies() {
        guard loadedRevision != session.cookieRevision else { return }
        loadCookies()
    }

    public func commit(_ field: CookieField, host: GalleryHost) {
        let state = cookiesState(for: host)[keyPath: field.keyPath]
        let value = state.editingText.trimmingCharacters(in: .whitespaces)
        guard value != state.value.rawValue else {
            reloadField(field, host: host)
            return
        }
        for url in host.cookieURLs {
            cookies.setOrEditCookie(for: url, name: state.key, value: value)
        }
        let isCurrent = loadedRevision == session.cookieRevision
        session.cookiesDidChange()
        if isCurrent {
            loadedRevision = session.cookieRevision
        }
        reloadField(field, host: host)
        cookieCommitCount += 1
    }

    public func commitPendingEdits() {
        for host in GalleryHost.allCases {
            for field in CookieField.allCases {
                let state = cookiesState(for: host)[keyPath: field.keyPath]
                if state.editingText != state.value.rawValue {
                    commit(field, host: host)
                }
            }
        }
    }

    public func copyCookies(host: GalleryHost) {
        clipboard.copyText(cookies.cookiesDescription(host: host))
        copyCount += 1
    }

    public func presentTagsManagement() {
        destination = .webView(EhRequestBuilder(host: settings.galleryHost).myTagsURL)
    }

    public func logout() async {
        guard !isLoggingOut else { return }
        isLoggingOut = true
        defer { isLoggingOut = false }
        await session.logout()
        await pictures.removeAll()
        loadCookies()
    }

    public func cookiesKeyPath(for host: GalleryHost) -> ReferenceWritableKeyPath<AccountSettingModel, CookiesState> {
        host == .ehentai ? \.ehCookies : \.exCookies
    }

    private func cookiesState(for host: GalleryHost) -> CookiesState {
        self[keyPath: cookiesKeyPath(for: host)]
    }

    private func reloadField(_ field: CookieField, host: GalleryHost) {
        let fresh = cookies.loadCookiesState(host: host)[keyPath: field.keyPath]
        self[keyPath: cookiesKeyPath(for: host)][keyPath: field.keyPath] = fresh
    }
}

// MARK: - Site settings (uconfig.php)

/// Site-side settings page (`uconfig.php`): loading, profile actions and submit.
@Observable public final class EhSettingModel {
    nonisolated public enum Destination: Hashable, Sendable, Identifiable {
        case webView(URL)

        public var id: Self { self }
    }

    public var setting: EhSetting?
    public private(set) var selectedProfile: EhProfile?
    public private(set) var capableLoadThroughHathSettings: [EhSetting.LoadThroughHathSetting] = []
    public private(set) var capableImageResolutions: [EhSetting.ImageResolution] = []
    public private(set) var capableSearchResultCounts: [EhSetting.SearchResultCount] = []
    public private(set) var capableThumbnailConfigRowCounts: [EhSetting.ThumbnailRowCount] = []
    public var editingProfileName = ""
    public private(set) var loadingState: LoadingState = .idle
    public private(set) var submittingState: LoadingState = .idle
    public private(set) var successCount = 0
    public var destination: Destination?
    public var isConfirmingDeletion = false

    private var initialSetting: EhSetting?

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.accountSession) private var session
    @ObservationIgnored @Dependency(\.database) private var database

    public init() {}

    public var galleryHost: GalleryHost { settings.galleryHost }
    public var isSubmitDisabled: Bool { setting == nil || submittingState.isLoading }
    public var hasUnsavedChanges: Bool { setting != nil && setting != initialSetting }

    public func loadIfNeeded() async {
        guard setting == nil else { return }
        await load()
    }

    public func load() async {
        guard !loadingState.isLoading else { return }
        loadingState = .loading
        do {
            apply(try await client.ehSetting())
            loadingState = .idle
        } catch is CancellationError {
            loadingState = .idle
        } catch {
            loadingState = .failed(error as? AppError ?? .unknown)
        }
    }

    public func submit() async {
        guard let setting else { return }
        syncSelectedProfile()
        await perform { try await $0.submitEhSetting(setting) }
    }

    public func selectProfile(_ value: Int) async {
        guard value != selectedProfile?.value else { return }
        await profileAction(nil, set: value)
    }

    public func setSelectedProfileAsDefault() async {
        guard let profile = selectedProfile, !profile.isDefault else { return }
        await profileAction(.default, set: profile.value)
    }

    public func deleteSelectedProfile() async {
        guard let profile = selectedProfile, !profile.isDefault else { return }
        await profileAction(.delete, set: profile.value)
    }

    public func renameSelectedProfile() async {
        guard let profile = selectedProfile else { return }
        await profileAction(.rename, name: editingProfileName, set: profile.value)
    }

    public func createProfile() async {
        guard let setting, setting.isCapableOfCreatingNewProfile else { return }
        await profileAction(.create, name: editingProfileName, set: selectedProfile?.value)
    }

    public func presentWebView() {
        destination = .webView(galleryHost.url.appending(path: "uconfig.php"))
    }

    /// Re-aligns the `sp` cookie with the active profile (e.g. after a child link triggered `restoreAppProfile`).
    public func syncSelectedProfile() {
        if let value = selectedProfile?.value {
            session.selectProfile(value)
        }
    }

    public func restoreAppProfile() {
        if let value = setting?.appProfile?.value {
            session.selectProfile(value)
        }
    }

    private func profileAction(_ action: EhProfileAction?, name: String? = nil, set: Int?) async {
        await perform(countSuccess: action != nil) { try await $0.ehProfile(action: action, name: name, set: set) }
    }

    private func perform(
        countSuccess: Bool = true, _ operation: (EhClient) async throws -> EhSetting
    ) async {
        guard !submittingState.isLoading else { return }
        submittingState = .loading
        do {
            apply(try await operation(client))
            try? await database.deleteListPages()
            submittingState = .idle
            if countSuccess { successCount += 1 }
        } catch is CancellationError {
            submittingState = .idle
        } catch {
            submittingState = .failed(error as? AppError ?? .unknown)
        }
    }

    func apply(_ setting: EhSetting) {
        let profile = setting.ehProfiles.first(where: \.isSelected) ?? setting.ehProfiles.first
        self.setting = setting
        initialSetting = setting
        selectedProfile = profile
        editingProfileName = profile?.name ?? ""
        capableLoadThroughHathSettings = setting.capableLoadThroughHathSettings
        capableImageResolutions = setting.capableImageResolutions
        capableSearchResultCounts = setting.capableSearchResultCounts
        capableThumbnailConfigRowCounts = setting.capableThumbnailConfigRowCounts
    }
}
