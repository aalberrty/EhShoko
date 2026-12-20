import Dependencies
import EhCore
import EhDatabase
import EhModels
import EhNetworking
import Foundation
import Observation

/// Coordinates app launch, scene lifecycle, app lock, deep links, daily greeting and the install offer.
@Observable
public final class AppModel {
    public enum LaunchState: Equatable, Sendable {
        case launching
        case ready
        case failed(AppError)
    }

    public struct ActivationRequest: Equatable, Sendable {
        public enum Work: Equatable, Sendable {
            case authenticate
            case followUps
        }

        let id: Int
        public let work: Work
    }

    public enum ScenePhase: Equatable, Sendable {
        case active, inactive, background
    }

    public internal(set) var launchState: LaunchState = .launching
    public private(set) var launchAttempt = 0
    public var isConfirmingDatabaseDrop = false
    public private(set) var activationRequest: ActivationRequest?
    public private(set) var tabReselectionFeedback = 0

    public let router: AppRouter
    public let lock: AppLockModel
    public let links: DeepLinkModel
    public let experienceOffer: ExperienceOfferModel
    let greeting: GreetingModel

    @ObservationIgnored var scenePhase: ScenePhase?
    @ObservationIgnored var dropsDatabaseBeforeLaunch = false
    @ObservationIgnored var hasConfiguredImageCache = false
    @ObservationIgnored var hasAppliedDomainFronting = false
    @ObservationIgnored private var activationCount = 0

    @ObservationIgnored @Dependency(\.launchClient) var launchClient
    @ObservationIgnored @Dependency(\.settings) var settings
    @ObservationIgnored @Dependency(\.applicationClient) var application
    @ObservationIgnored @Dependency(\.domainFronting) var domainFronting
    @ObservationIgnored @Dependency(\.imageCacheClient) var imageCache
    @ObservationIgnored @Dependency(\.accountSession) var account
    @ObservationIgnored @Dependency(\.tagTranslationService) var tagTranslations
    @ObservationIgnored @Dependency(\.cookieStore) var cookies
    @ObservationIgnored @Dependency(\.continuousClock) var clock
    @ObservationIgnored @Dependency(\.appLogger) var logger

    public init(router: AppRouter = AppRouter()) {
        self.router = router
        lock = AppLockModel()
        links = DeepLinkModel(router: router)
        experienceOffer = ExperienceOfferModel(router: router, lock: lock)
        greeting = GreetingModel(router: router)
    }

    // MARK: Database failure

    public func dropDatabase() {
        isConfirmingDatabaseDrop = false
        dropsDatabaseBeforeLaunch = true
        launchState = .launching
        launchAttempt += 1
    }

    // MARK: Scene phase

    public func scenePhaseChanged(to phase: ScenePhase) {
        scenePhase = phase
        guard launchState == .ready else { return }
        switch phase {
        case .inactive:
            lock.sceneBecameInactive()
        case .background:
            lock.sceneEnteredBackground()
            Task { await lock.checkPasscode() }
        case .active:
            switch lock.sceneBecameActive() {
            case .locked: requestActivation(.authenticate)
            case .unlocked: requestActivation(.followUps)
            case .ignored: break
            }
        }
    }

    public func unlock() {
        guard lock.isLocked, !lock.isAuthenticating else { return }
        requestActivation(.authenticate)
    }

    public func performActivationWork() async {
        guard let request = activationRequest else { return }
        switch request.work {
        case .authenticate:
            guard await lock.authenticate(), !Task.isCancelled else { return }
            await runUnlockFollowUps()
        case .followUps:
            await runUnlockFollowUps()
        }
    }

    func requestActivation(_ work: ActivationRequest.Work) {
        activationCount += 1
        activationRequest = ActivationRequest(id: activationCount, work: work)
    }

    private func runUnlockFollowUps() async {
        links.checkClipboard()
        await greeting.fetchIfNeeded()
        guard !Task.isCancelled else { return }
        experienceOffer.offerIfDue(
            isReady: launchState == .ready, isUnlocked: !lock.isLocked, isOpeningLink: links.request != nil
        )
    }

    // MARK: Tabs

    public func selectTab(_ tab: AppTab) {
        let isReselection = tab == router.selectedTab
        let wasAtRoot = router.stack(for: tab).isAtRoot
        router.select(tab)
        guard isReselection else { return }
        let givesFeedback = switch tab {
        case .home, .top, .search: true
        case .watched, .library: !wasAtRoot || cookies.didLogin
        }
        if givesFeedback {
            tabReselectionFeedback += 1
        }
    }

    static let logCategory = "Launch"
}

// MARK: - Launch sequence

extension AppModel {
    static let dropDelay: Duration = .milliseconds(500)

    public func launch(firstLists: [GalleryListKind] = []) async {
        guard launchState != .ready else { return }
        launchState = .launching
        guard await dropDatabaseIfRequested() else { return }

        // Avoid touching URLSession transport synchronously on launch when SNI bypass is off.
        if settings.bypassesSNIFiltering {
            applyDomainFronting(true)
        }
        application.setOrientationLock(application.isPad() ? .unlocked : .portrait)

        let needsLaunchLock = settings.autoLockPolicy != .never
        // Fire head-start requests as soon as cookies + critical stores are ready, in parallel with DB open & cache.
        async let headStart: Void = prepareHeadStart(firstLists)
        async let imageCacheConfigured: Void = configureImageCache()
        async let passcodeChecked: Void = checkLaunchPasscode(needed: needsLaunchLock)

        let database: AppDatabase
        do {
            database = try await launchClient.openDatabase()
        } catch is CancellationError {
            return
        } catch {
            await imageCacheConfigured
            logger.error("Opening the database failed: \(error)", category: Self.logCategory)
            launchState = .failed(.databaseCorrupted(String(describing: error)))
            return
        }
        await headStart
        await imageCacheConfigured
        launchClient.installDatabase(database)
        guard !Task.isCancelled else { return }

        await passcodeChecked
        if needsLaunchLock {
            lock.lockAtLaunch()
        }
        links.isAcceptingLinks = true
        launchState = .ready
        PerformanceSignposts.launchReady()
        if let scenePhase {
            scenePhaseChanged(to: scenePhase)
        }
        await runPostLaunchWork(database: database, needsPasscodeCheck: !needsLaunchLock)
    }

    public func followDomainFrontingSetting() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.observeDomainFrontingSetting() }
            group.addTask { await self.observeTagExtensionSetting() }
        }
    }

    private func observeDomainFrontingSetting() async {
        await forEachObservedValue(of: { [settings] in settings.bypassesSNIFiltering }) { enabled in
            guard enabled || hasAppliedDomainFronting else { return }
            applyDomainFronting(enabled)
        }
    }

    private func observeTagExtensionSetting() async {
        var wasEnabled = settings.enablesTagsExtension
        await forEachObservedValue(of: { [settings] in settings.enablesTagsExtension }) { enabled in
            let toggledOn = enabled && !wasEnabled
            wasEnabled = enabled
            guard toggledOn, launchState == .ready, !tagTranslations.isLoaded else { return }
            Task { [tagTranslations] in await tagTranslations.load() }
        }
    }

    private func dropDatabaseIfRequested() async -> Bool {
        guard dropsDatabaseBeforeLaunch else { return true }
        dropsDatabaseBeforeLaunch = false
        do {
            try await clock.sleep(for: Self.dropDelay)
            try await launchClient.dropDatabase()
            return true
        } catch is CancellationError {
            return false
        } catch {
            logger.error("Dropping the database failed: \(error)", category: Self.logCategory)
            launchState = .failed(.databaseCorrupted(String(describing: error)))
            return false
        }
    }

    private func checkLaunchPasscode(needed: Bool) async {
        guard needed else { return }
        await lock.checkPasscode()
    }

    private func prepareHeadStart(_ firstLists: [GalleryListKind]) async {
        await launchClient.prepareCookies()
        await withDependencies(from: self) {
            await Self.resolveCriticalStores()
        }
        guard !Task.isCancelled else { return }
        account.chooseSite()
        router.home.requestAhead(firstLists.map(\.source))
    }

    @concurrent
    nonisolated private static func resolveCriticalStores() async {
        @Dependency(\.filterStore) var filterStore
        @Dependency(\.accountSession) var accountSession
        _ = (filterStore, accountSession)
    }

    private func configureImageCache() async {
        guard !hasConfiguredImageCache else { return }
        hasConfiguredImageCache = true
        await imageCache.configure(.standard(physicalMemory: ProcessInfo.processInfo.physicalMemory))
    }

    private func runPostLaunchWork(database: AppDatabase, needsPasscodeCheck: Bool) async {
        await withTaskGroup(of: Void.self) { group in
            if needsPasscodeCheck {
                group.addTask { await self.lock.checkPasscode() }
            }
            group.addTask { await self.expirePages(in: database) }
            group.addTask { await self.account.refresh() }
            group.addTask { await self.prepareTagTranslations() }
            group.addTask { await self.launchClient.removeRetiredModels() }
            if settings.autoLockPolicy != .never {
                group.addTask { try? await database.deleteListPages() }
            }
        }
    }

    private func expirePages(in database: AppDatabase) async {
        do {
            try await launchClient.expirePages(database)
        } catch is CancellationError {
            return
        } catch {
            logger.warning("Deleting expired pages failed: \(error)", category: Self.logCategory)
        }
    }

    private func prepareTagTranslations() async {
        guard settings.enablesTagsExtension else { return }
        await tagTranslations.load()
        await tagTranslations.fetchUpdates()
    }

    func applyDomainFronting(_ enabled: Bool) {
        hasAppliedDomainFronting = true
        guard domainFronting.isEnabled() != enabled else { return }
        domainFronting.setEnabled(enabled)
    }
}

// MARK: - Daily greeting

/// Fetches the daily "New Dawn" greeting on launch and unlock when enabled and due.
@Observable
final class GreetingModel {
    private let router: AppRouter
    @ObservationIgnored private var isFetching = false

    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.cookieStore) private var cookies
    @ObservationIgnored @Dependency(\.settings) private var settings
    @ObservationIgnored @Dependency(\.userStore) private var userStore
    @ObservationIgnored @Dependency(\.date) private var date
    @ObservationIgnored @Dependency(\.appLogger) private var logger

    init(router: AppRouter) {
        self.router = router
    }

    func fetchIfNeeded() async {
        guard !isFetching, cookies.didLogin, settings.showsNewDawnGreeting,
              Self.isDue(lastUpdate: userStore.greeting, now: date.now)
        else { return }
        isFetching = true
        defer { isFetching = false }
        do {
            let greeting = try await client.greeting()
            userStore.updateGreeting(greeting)
            if !greeting.gainedNothing {
                router.presentedGreeting = greeting
            }
        } catch AppError.parseFailed {
            userStore.updateGreeting(Greeting(updateTime: date.now))
        } catch is CancellationError {
            return
        } catch {
            logger.warning("Greeting fetch failed: \(error)", category: Self.logCategory)
        }
    }

    nonisolated static func isDue(lastUpdate greeting: Greeting?, now: Date) -> Bool {
        guard let updateTime = greeting?.updateTime else { return true }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let startOfDay = calendar.startOfDay(for: now)
        return now > startOfDay && updateTime < startOfDay
    }

    nonisolated static let logCategory = "Greeting"
}

// MARK: - Experience offer

/// One-time post-install sheet letting the user pick a preset or launch the setup wizard.
@Observable
public final class ExperienceOfferModel {
    public var selection: DesignStyle = .shelf

    private let router: AppRouter
    private let lock: AppLockModel
    @ObservationIgnored private var pendingSetup: DesignStyle?
    @ObservationIgnored @Dependency(\.settings) private var settings

    init(router: AppRouter, lock: AppLockModel) {
        self.router = router
        self.lock = lock
    }

    public var isPresented: Bool {
        router.showsOffer(isUnlocked: !lock.isLocked)
    }

    func isDue(isReady: Bool, isUnlocked: Bool, isOpeningLink: Bool) -> Bool {
        !settings.experienceOfferShown && isReady && isUnlocked
            && !isOpeningLink && router.presentedGallery == nil
    }

    func offerIfDue(isReady: Bool, isUnlocked: Bool, isOpeningLink: Bool) {
        guard !router.offer, isDue(isReady: isReady, isUnlocked: isUnlocked, isOpeningLink: isOpeningLink) else {
            return
        }
        router.offer = true
    }

    public func appeared() {
        settings.experienceOfferShown = true
    }

    public func linkPresented() {
        pendingSetup = nil
        if router.offer { router.offer = false }
    }

    public func use() {
        settings.applyDesignPreset(selection)
        router.offer = false
    }

    public func setUp() {
        pendingSetup = selection
        router.offer = false
    }

    public func notNow() {
        router.offer = false
    }

    public func didDismiss() {
        guard let start = pendingSetup else { return }
        pendingSetup = nil
        router.presentSettings([.settings(.designSetup(start: start))])
    }
}
