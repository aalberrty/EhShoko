import ConcurrencyExtras
import Dependencies
@testable import EhCore
import EhDatabase
@testable import EhFeatures
import EhModels
import EhNetworking
import EhTestSupport
import Foundation
import Synchronization
import Testing

/// An `AppModel` whose launch steps are stubs that log what they see.
final class LaunchHarness {
    enum StubError: Error { case cannotOpen, cannotDrop }

    let events = ShellEventLog()
    let settings = SettingsStore(storage: .ephemeral())
    let clock = ShellTestClock()
    let transport = StubTransport()
    /// The database the launch opened.
    let database = LockIsolated<AppDatabase?>(nil)
    var model: AppModel!

    /// - Parameters:
    ///   - openFailures: how many database opens fail before one succeeds.
    ///   - expireGate: holds the post-launch page expiry until opened.
    init(
        openFailures: Int = 0, dropFails: Bool = false, isPad: Bool = false,
        biometrics: BiometricsClient = AppFixture.biometrics(),
        clipboard: ClipboardClient = AppFixture.clipboard(), expireGate: ShellGate? = nil,
        tagTranslationRemote: TagTranslationRemote? = nil, cookieStorage: HTTPCookieStorage? = nil,
        seed: (@Sendable (AppDatabase) async throws -> Void)? = nil
    ) {
        let events = events
        let opened = database
        let opens = LockIsolated(0)
        let launchClient = LaunchClient(
            prepareCookies: { events.record("cookies") },
            openDatabase: {
                events.record("open")
                let attempt = opens.withValue { $0 += 1; return $0 }
                if attempt <= openFailures { throw StubError.cannotOpen }
                let database = try await AppDatabase.inMemory()
                try await seed?(database)
                opened.setValue(database)
                return database
            },
            dropDatabase: {
                events.record("drop")
                if dropFails { throw StubError.cannotDrop }
            },
            installDatabase: { _ in events.record("install") },
            expirePages: { _ in
                events.record("expire")
                await expireGate?.wait()
                events.record("expired")
            },
            removeRetiredModels: { events.record("retired models") }
        )
        let model = withDependencies {
            $0.launchClient = launchClient
            $0.imageCacheClient.configure = { limits in
                events.record("images \(limits.memoryBytes > 0 && limits.diskBytes > 0 ? "limited" : "unlimited")")
            }
            $0.settings = settings
            $0.date = clock.generator
            $0.continuousClock = InstantClock()
            $0.applicationClient = AppFixture.application(isPad: isPad, events: events)
            $0.domainFronting = AppFixture.domainFronting(events: events)
            $0.biometricsClient = biometrics
            $0.clipboardClient = clipboard
            $0.ehClient = AppFixture.client(HeadStartTransport(transport))
            if let tagTranslationRemote {
                $0.tagTranslationRemote = tagTranslationRemote
            }
            if let cookieStorage {
                $0.cookieStore = CookieStore(storage: cookieStorage)
            }
        } operation: {
            AppModel()
        }
        self.model = model
    }

    func launch(firstLists: [GalleryListKind] = []) async {
        await model.launch(firstLists: firstLists)
    }
}

@MainActor @Suite struct AppModelLaunchTests {
    /// The account session's first read of the cookie jar (and the stores created with it)
    /// happens in the launch, off the main actor, not in the first `body` that reads them.
    @Test func createsTheSharedStoresOffTheMainActor() async {
        let storage = ThreadRecordingCookieStorage()
        let harness = LaunchHarness(cookieStorage: storage)

        await harness.launch()

        #expect(harness.model.launchState == .ready)
        #expect(storage.readsOnMainThread.first == false)
    }

    @Test func installsTheDatabaseBeforeTheTabsCanReadIt() async throws {
        let harness = LaunchHarness()
        #expect(harness.model.launchState == .launching)

        await harness.launch()

        let events = harness.events
        let install = try #require(events.index(of: "install"))
        #expect(try #require(events.index(of: "open")) < install)
        #expect(try #require(events.index(of: "cookies")) < install)
        #expect(try #require(events.index(of: "expire")) > install)
        #expect(try #require(events.index(of: "retired models")) > install)
        #expect(harness.model.launchState == .ready)
    }

    @Test func theImageCacheGetsItsLimitsBeforeTheFirstScreen() async throws {
        let harness = LaunchHarness()

        await harness.launch()

        let configured = try #require(harness.events.index(of: "images limited"))
        #expect(configured < (try #require(harness.events.index(of: "install"))))
        #expect(harness.model.launchState == .ready)
        #expect(harness.events.all.filter { $0.hasPrefix("images") } == ["images limited"])
    }

    @Test func theImageCacheIsConfiguredOnceHoweverOftenTheLaunchRuns() async {
        let harness = LaunchHarness(openFailures: 1)
        await harness.launch()
        // The database could not be opened; the cache has its limits all the same.
        #expect(harness.events.all.filter { $0.hasPrefix("images") } == ["images limited"])

        harness.model.dropDatabase()
        await harness.launch()

        #expect(harness.model.launchState == .ready)
        #expect(harness.events.all.filter { $0.hasPrefix("images") } == ["images limited"])
    }

    @Test func linksWaitUntilTheDatabaseIsInstalled() async {
        let harness = LaunchHarness()
        harness.transport.on(.path("/g/3103480/0000000000/"), reply: .fixture(AppFixture.detailPage))
        harness.model.links.open(AppFixture.galleryURL)

        await harness.model.links.handleRequest()
        #expect(harness.transport.requests.isEmpty)
        #expect(harness.model.links.request != nil)

        await harness.launch()
        await harness.model.links.handleRequest()
        #expect(harness.transport.requests.count == 1)
        #expect(harness.model.router.presentedGallery?.gid == "3103480")
    }

    @Test func appliesDomainFrontingBeforeAnyRequest() async throws {
        let harness = LaunchHarness()
        harness.settings.bypassesSNIFiltering = true

        await harness.launch()

        let applied = try #require(harness.events.index(of: "domainFronting true"))
        #expect(applied < (try #require(harness.events.index(of: "install"))))
    }

    @Test(arguments: [(false, OrientationLock.portrait), (true, .unlocked)])
    func appliesTheDefaultOrientation(isPad: Bool, expected: OrientationLock) async {
        let harness = LaunchHarness(isPad: isPad)

        await harness.launch()

        #expect(harness.events.all.contains("orientation \(expected)"))
    }

    /// The launch asks for the first screen's lists, and that screen's models take the answers
    /// instead of asking again.
    @Test func theFirstScreensListsAreAskedForOnceAndAhead() async {
        let harness = LaunchHarness()
        harness.transport.on(.any, reply: .fixture("Parser/List/FrontPageCompactList.html"))
        harness.transport.on(.path("/popular"), reply: .fixture("Parser/List/PopularCompactList.html"))

        await harness.launch(firstLists: [.frontpage, .popular])
        let (popular, frontpage) = withDependencies(from: harness.model) {
            (HomeModel(), GalleryListModel(source: .frontpage))
        }
        await popular.refresh()
        await frontpage.loadIfNeeded()

        #expect(!popular.entries.isEmpty && !frontpage.entries.isEmpty)
        let paths = harness.transport.requests.compactMap { $0.url?.path() }
        #expect(paths.filter { $0 == "/popular" }.count == 1)
        #expect(paths.filter { $0 == "/" }.count == 1)
    }

    @Test func databaseFailureStopsBeforeTheTabs() async {
        let harness = LaunchHarness(openFailures: 1)

        await harness.launch()

        guard case .failed(.databaseCorrupted(let reason)) = harness.model.launchState else {
            Issue.record("Expected a database failure, got \(harness.model.launchState)")
            return
        }
        #expect(reason?.contains("cannotOpen") == true)
        #expect(harness.events.index(of: "install") == nil)
        #expect(harness.events.index(of: "expire") == nil)
    }

    @Test func dropAndRetry() async {
        let harness = LaunchHarness(openFailures: 1)
        await harness.launch()
        let attempt = harness.model.launchAttempt
        harness.model.isConfirmingDatabaseDrop = true

        harness.model.dropDatabase()

        #expect(!harness.model.isConfirmingDatabaseDrop)
        #expect(harness.model.launchState == .launching)
        #expect(harness.model.launchAttempt == attempt + 1)

        await harness.launch()

        #expect(harness.events.all.filter { ["open", "drop", "install"].contains($0) } == ["open", "drop", "open", "install"])
        #expect(harness.model.launchState == .ready)
    }

    @Test func failedDropShowsTheErrorAgain() async {
        let harness = LaunchHarness(openFailures: 1, dropFails: true)
        await harness.launch()

        harness.model.dropDatabase()
        await harness.launch()

        #expect(harness.events.all.filter { $0 == "open" }.count == 1)
        guard case .failed(.databaseCorrupted) = harness.model.launchState else {
            Issue.record("Expected a database failure, got \(harness.model.launchState)")
            return
        }
    }

    @Test func postLaunchWorkDoesNotHoldBackTheTabs() async {
        let gate = ShellGate()
        let harness = LaunchHarness(expireGate: gate)

        let launch = Task { await harness.launch() }
        await shellWaitUntil { gate.isWaiting }

        #expect(harness.model.launchState == .ready)
        #expect(!harness.events.all.contains("expired"))

        gate.open()
        await launch.value
        #expect(harness.events.all.contains("expired"))
    }

    @Test func tagTranslationUpdateDoesNotHoldBackTheTabs() async {
        let gate = ShellGate()
        let remote = TagTranslationRemote(
            latestReleaseDate: { _, stored in
                await gate.wait()
                return stored
            },
            downloadDatabase: { _ in
                Issue.record("Nothing newer to download")
                return [:]
            }
        )
        let harness = LaunchHarness(tagTranslationRemote: remote)
        harness.settings.enablesTagsExtension = true

        let launch = Task { await harness.launch() }
        await shellWaitUntil { gate.isWaiting }

        #expect(harness.model.launchState == .ready)
        gate.open()
        await launch.value
    }

    @Test func tagTranslationsAreNotUpdatedWithTheExtensionOff() async {
        let remote = TagTranslationRemote(
            latestReleaseDate: { _, stored in
                Issue.record("Checked for an update with the extension off")
                return stored
            },
            downloadDatabase: { _ in [:] }
        )
        let harness = LaunchHarness(tagTranslationRemote: remote)

        await harness.launch()

        #expect(harness.model.launchState == .ready)
    }

    @Test func locksAtLaunchWhenAutoLockIsOn() async {
        let harness = LaunchHarness()
        harness.settings.autoLockPolicy = .min5
        harness.model.scenePhaseChanged(to: .active)

        await harness.launch()

        #expect(harness.model.lock.isLocked)
        #expect(harness.model.lock.blurRadius == harness.settings.backgroundBlurRadius)
        #expect(harness.model.activationRequest?.work == .authenticate)
    }

    /// The app lock keeps no front page: one kept before the lock was turned on is deleted at
    /// launch, and without the lock it stays.
    @Test(arguments: [(AutoLockPolicy.min5, false), (.never, true)])
    func theKeptFrontPageGoesAtLaunchUnderTheAppLock(policy: AutoLockPolicy, kept: Bool) async throws {
        let harness = LaunchHarness(seed: { try await $0.saveListPage(["row"], list: "frontpage", request: "one") })
        harness.settings.autoLockPolicy = policy

        await harness.launch()

        let database = try #require(harness.database.value)
        let page = try await database.listPage([String].self, list: "frontpage", request: "one")
        #expect((page != nil) == kept)
    }

    @Test func doesNotLockWithoutAPasscode() async {
        let harness = LaunchHarness(biometrics: AppFixture.biometrics(available: false))
        harness.settings.autoLockPolicy = .min5
        harness.model.scenePhaseChanged(to: .active)

        await harness.launch()

        #expect(!harness.model.lock.isLocked)
        #expect(harness.model.activationRequest?.work == .followUps)
    }

    @Test func unlockedLaunchRunsTheFollowUps() async {
        let harness = LaunchHarness()
        harness.model.scenePhaseChanged(to: .active)

        await harness.launch()

        #expect(!harness.model.lock.isLocked)
        #expect(harness.model.activationRequest?.work == .followUps)
    }

    @Test func waitsForTheSceneToBecomeActiveBeforeAuthenticating() async {
        let harness = LaunchHarness()
        harness.settings.autoLockPolicy = .instantly
        harness.model.scenePhaseChanged(to: .inactive)

        await harness.launch()

        #expect(harness.model.lock.isLocked)
        #expect(harness.model.activationRequest == nil)

        harness.model.scenePhaseChanged(to: .active)
        #expect(harness.model.activationRequest?.work == .authenticate)
    }

    @Test func scenePhaseIsIgnoredUntilReady() {
        let harness = LaunchHarness()

        harness.model.scenePhaseChanged(to: .inactive)

        #expect(harness.model.lock.blurRadius == 0)
    }

    @Test func followsTheDomainFrontingSetting() async {
        let harness = LaunchHarness()
        let following = Task { await harness.model.followDomainFrontingSetting() }
        defer { following.cancel() }

        harness.settings.bypassesSNIFiltering = true
        await shellWaitUntil { harness.events.all.contains("domainFronting true") }
        harness.settings.bypassesSNIFiltering = false
        await shellWaitUntil { harness.events.all.contains("domainFronting false") }
    }
}

/// Records, for every lookup, whether it ran on the main thread. Holds no cookies.
// `@unchecked Sendable`: the only stored state is the mutex below.
nonisolated private final class ThreadRecordingCookieStorage: HTTPCookieStorage, @unchecked Sendable {
    private let reads = Mutex<[Bool]>([])

    var readsOnMainThread: [Bool] { reads.withLock { $0 } }

    override var cookies: [HTTPCookie]? {
        record()
        return []
    }

    override func cookies(for url: URL) -> [HTTPCookie]? {
        record()
        return []
    }

    private func record() {
        let isMain = Thread.isMainThread
        reads.withLock { $0.append(isMain) }
    }
}
