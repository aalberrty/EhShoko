import Dependencies
import EhCore
import EhModels
import EhNetworking
import Foundation
import Observation

/// The signed-in state of the app, the account upkeep that goes with it, and the site in use
/// (`AccountSession+Site`).
///
/// Login state lives in cookies, which are not observable, so this type keeps an observable
/// copy (`isLoggedIn`) and recomputes it whenever the session changes through it: login,
/// logout, account upkeep, or a screen reporting edited cookies with `cookiesDidChange()`.
/// One shared instance lives in `\.accountSession`.
@Observable public final class AccountSession {
    /// Whether the stored cookies form a signed-in session (legacy `didLogin` rules).
    public private(set) var isLoggedIn: Bool
    /// Bumped every time the cookies may have changed, including changes that keep
    /// `isLoggedIn` as it was (an `igneous` fetch), so screens showing cookies can reload them.
    public private(set) var cookieRevision = 0

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.cookieStore) var cookies
    @ObservationIgnored @Dependency(\.settings) var settings
    @ObservationIgnored @Dependency(\.userStore) private var userStore
    @ObservationIgnored @Dependency(\.database) private var database
    @ObservationIgnored @Dependency(\.imageCacheClient) private var imageCache
    @ObservationIgnored @Dependency(\.appLogger) var logger

    /// The upkeep started by a login. Owned here rather than by the login screen, which is
    /// popped as soon as the login succeeds.
    @ObservationIgnored private(set) var loginUpkeep: Task<Void, Never>?
    /// ExHentai refused the account since this launch or the last sign-in, so the site stays
    /// E-Hentai until the next of either.
    @ObservationIgnored var isExhentaiRefused = false

    // Nonisolated so the nonisolated `DependencyKey` can create the shared instance. Reading
    // the cookie jar is a cheap in-memory lookup; the backing storage is set directly
    // because the observation accessors are main-actor isolated.
    public nonisolated init() {
        @Dependency(\.cookieStore) var cookieStore
        @Dependency(\.exhentaiRefusals) var refusals
        _isLoggedIn = cookieStore.didLogin
        refusals.listen { [weak self] in
            Task { @MainActor in self?.exhentaiDidRefuse() }
        }
    }

    static let logCategory = "Account"

    /// Re-reads the cookies. Call after writing cookies anywhere other than through this type.
    public func cookiesDidChange() {
        cookieRevision += 1
        let didLogin = cookies.didLogin
        if didLogin != isLoggedIn {
            isLoggedIn = didLogin
        }
    }

    /// Account upkeep after launch or a sign-in. Does nothing when not logged in. Never
    /// throws: failures are logged and left for the next run.
    ///
    /// Fetches `igneous` first when ExHentai has credentials without it; one that comes back
    /// moves the site to ExHentai before the remaining requests, which go to the site in use.
    /// The favourite category names and the app's settings profile are then fetched
    /// concurrently; on ExHentai they are also what confirms that it still lets the account
    /// in, since a refusal moves the site back (`exhentaiDidRefuse()`).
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

    /// Everything legacy does on logout: forgets the stored user, deletes every cookie, the
    /// stored image URLs and the image disk cache. The site goes back to E-Hentai.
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

    /// Call when a login (form or web) has stored its cookies: tidies them like launch does,
    /// chooses the site again (ExHentai when the sign-in brought a usable `igneous`, here or
    /// in its upkeep) and starts the account upkeep. A refusal before it no longer counts.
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

    /// Points the site in use's `sp` cookie at the settings profile `value`.
    public func selectProfile(_ value: Int) {
        let url = settings.galleryHost.url
        let text = String(value)
        guard cookies.cookie(named: CookieName.selectedProfile, for: url).rawValue != text else { return }
        cookies.setOrEditCookie(for: url, name: CookieName.selectedProfile, value: text)
    }
}

// MARK: Upkeep steps

private extension AccountSession {
    /// Whether ExHentai now has a usable `igneous`.
    func fetchIgneous() async -> Bool {
        do {
            try await client.fetchIgneous()
            // The image host needs the new cookie too; launch only copies it on the next run.
            cookies.syncExCookies()
            cookiesDidChange()
            return true
        } catch {
            report(error, "Fetching igneous")
            // A refusal removed the `yay` cookie the way back set.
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

    /// Legacy `fetchEhProfileIndex`: browse with the "EhShoko" profile, creating it if missing.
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
            // A cutoff in the distant future treats every gallery as not opened recently,
            // so every stored page goes.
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

// MARK: Dependency

// The key and accessor are nonisolated (the target defaults to the main actor) so the key
// path `\.accountSession` is `Sendable`, as `@Dependency` requires.
nonisolated private enum AccountSessionKey: DependencyKey {
    static let liveValue = AccountSession()
    static var testValue: AccountSession { AccountSession() }
    static var previewValue: AccountSession { AccountSession() }
}

nonisolated extension DependencyValues {
    /// The app's one `AccountSession`.
    public var accountSession: AccountSession {
        get { self[AccountSessionKey.self] }
        set { self[AccountSessionKey.self] = newValue }
    }
}
