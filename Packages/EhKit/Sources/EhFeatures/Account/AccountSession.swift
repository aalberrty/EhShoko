import Dependencies
import EhCore
import EhModels
import EhNetworking
import Foundation
import Observation

/// Observable sign-in state, account upkeep (igneous, favourite folders, EhShoko profile),
/// and automatic E-Hentai / ExHentai host selection.
@Observable public final class AccountSession {
    public private(set) var isLoggedIn: Bool
    public private(set) var cookieRevision = 0

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.cookieStore) var cookies
    @ObservationIgnored @Dependency(\.settings) var settings
    @ObservationIgnored @Dependency(\.userStore) private var userStore
    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.imageCacheClient) private var imageCache
    @ObservationIgnored @Dependency(\.appLogger) var logger

    @ObservationIgnored private(set) var loginUpkeep: Task<Void, Never>?
    @ObservationIgnored var isExhentaiRefused = false

    public nonisolated init() {
        @Dependency(\.cookieStore) var cookieStore
        @Dependency(\.exhentaiRefusals) var refusals
        _isLoggedIn = cookieStore.didLogin
        refusals.listen { [weak self] in
            Task { @MainActor in self?.exhentaiDidRefuse() }
        }
    }

    static let logCategory = "Account"

    public func cookiesDidChange() {
        cookieRevision += 1
        let didLogin = cookies.didLogin
        if didLogin != isLoggedIn {
            isLoggedIn = didLogin
        }
    }

    public func refresh() async {
        cookiesDidChange()
        guard isLoggedIn else { return }
        if cookies.shouldFetchIgneous, await fetchIgneous() {
            useExhentaiIfAllowed()
        }
        async let categories: Void = refreshFavoriteCategories()
        async let profile: Void = pinAppProfile()
        _ = await (categories, profile)
    }

    public func logout() async {
        loginUpkeep?.cancel()
        loginUpkeep = nil
        userStore.clear()
        cookies.clearAll()
        cookiesDidChange()
        useSite(.ehentai)
        async let pages: Void = removeStoredImageURLs()
        async let images: Void = imageCache.clearDiskCache()
        _ = await (pages, images)
    }

    public func loginDidComplete() {
        cookies.removeYay()
        cookies.syncExCookies()
        cookies.fulfillAnotherHostField()
        cookies.shareForumCookies()
        cookiesDidChange()
        isExhentaiRefused = false
        chooseSite()
        loginUpkeep?.cancel()
        loginUpkeep = Task { await refresh() }
    }

    public func selectProfile(_ value: Int) {
        let url = settings.galleryHost.url
        let text = String(value)
        guard cookies.cookie(named: CookieName.selectedProfile, for: url).rawValue != text else { return }
        cookies.setOrEditCookie(for: url, name: CookieName.selectedProfile, value: text)
    }
}

// MARK: - Site selection

extension AccountSession {
    public func chooseSite() {
        useSite(cookies.hasExhentaiLogin && !isExhentaiRefused ? .exhentai : .ehentai)
    }

    func useExhentaiIfAllowed() {
        guard !isExhentaiRefused, cookies.hasExhentaiLogin else { return }
        useSite(.exhentai)
    }

    func exhentaiDidRefuse() {
        guard !isExhentaiRefused else { return }
        isExhentaiRefused = true
        logger.info(
            "ExHentai refused the account; using E-Hentai until the next launch or sign-in.",
            category: Self.logCategory
        )
        useSite(.ehentai)
    }

    func useSite(_ site: GalleryHost) {
        if settings.galleryHost != site {
            settings.galleryHost = site
        }
    }
}

// MARK: - Upkeep steps

private extension AccountSession {
    func fetchIgneous() async -> Bool {
        do {
            try await client.fetchIgneous()
            cookies.syncExCookies()
            cookiesDidChange()
            return true
        } catch {
            report(error, "Fetching igneous")
            cookiesDidChange()
            return false
        }
    }

    func refreshFavoriteCategories() async {
        do {
            userStore.updateFavoriteCategories(try await client.favoriteCategories())
        } catch {
            report(error, "Fetching favorite categories")
        }
    }

    func pinAppProfile() async {
        do {
            let response = try await client.verifyEhProfile()
            if let value = response.profileValue {
                selectProfile(value)
            } else if response.isProfileNotFound {
                let setting = try await client.ehProfile(action: .create, name: Self.profileName)
                if let value = setting.appProfile?.value {
                    selectProfile(value)
                }
            } else {
                logger.error("Found the EhShoko profile but failed to parse its value.", category: Self.logCategory)
            }
        } catch {
            report(error, "Verifying the EhShoko profile")
        }
    }

    func removeStoredImageURLs() async {
        do {
            try await database.deleteAllPages()
        } catch {
            report(error, "Removing stored image URLs")
        }
    }

    func report(_ error: any Error, _ step: String) {
        guard !(error is CancellationError) else { return }
        logger.error("\(step) failed: \(error)", category: Self.logCategory)
    }

    static let profileName = "EhShoko"
}

// MARK: - Dependency

nonisolated private enum AccountSessionKey: DependencyKey {
    static let liveValue = AccountSession()
    static var testValue: AccountSession { AccountSession() }
}

nonisolated extension DependencyValues {
    public var accountSession: AccountSession {
        get { self[AccountSessionKey.self] }
        set { self[AccountSessionKey.self] = newValue }
    }
}
