import EhModels
import EhPageTranslation
import Foundation
import Testing
@testable import EhCore

/// The device check as the store runs it: when it runs, what it stores, when it runs again,
/// what it waits for, and what the models' state says meanwhile.
@MainActor
@Suite struct PageTranslationModelStoreDeviceCheckTests {
    private let defaultSet: [ModelArtifactID] = [.k2xl, .cpt2, .jmtFast1, .lamaManga]
    private var defaultKey: String { PageTranslationModelStore.deviceCheckKey(.default) }

    /// A store over the default set's files, copied in, with the stub as its check.
    private func harness(_ stub: DeviceCheckStub, modelIdentifier: String = "iPhone15,3") throws -> StoreHarness {
        let harness = StoreHarness()
        for id in defaultSet { try harness.copyIn(id) }
        harness.deviceCheck = stub.environment(modelIdentifier: modelIdentifier)
        return harness
    }

    private func installAndCheck(_ store: PageTranslationModelStore) async {
        await store.refresh()
        await store.waitUntilIdle()
        await store.waitUntilDeviceCheckEnds()
    }

    private func storedRecord(_ harness: StoreHarness) throws -> PageTranslationDeviceCheckRecord {
        try JSONDecoder().decode(
            PageTranslationDeviceCheckRecord.self, from: Data(contentsOf: harness.layout.deviceCheckURL)
        )
    }

    // MARK: Passing and failing

    @Test func aPassingCheckMakesTheModelsReadyAndIsStored() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        let store = harness.store

        await installAndCheck(store)

        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 1)
        let input = try #require(stub.inputs.get().first)
        #expect(input.pipeline.modelSet == .default)
        #expect(input.repaintModel != nil)
        #expect(input.maximumEditDistance == PageTranslationDeviceCheckLimits.maximumEditDistance)
        let record = try storedRecord(harness)
        #expect(record.passed)
        #expect(record.install == DeviceCheckStub.install)
        #expect(record.modelSetKey == defaultKey)
        #expect(record.repaint == .lamaManga)
        #expect(record.measurement == .passing)
        // The iPhone's time for the page with these models (MT36's phone sitting 1).
        #expect(record.reference != nil)
        #expect(record.reference == PageTranslationMeasurements.checkPageReference(for: .default, repaint: .lamaManga))
        #expect(!FileManager.default.fileExists(atPath: harness.layout.deviceCheckStartURL.path(percentEncoded: false)))
    }

    @Test func aFailingCheckSaysWhyAndKeepsTheModels() async throws {
        let stub = DeviceCheckStub()
        let grade = CheckPageGrade(total: 6, found: 4, read: 4, translated: 4, inPlace: 3, strayPatches: 0)
        let memory: Int64 = 700 * 1_048_576
        // Over the memory limit twice: the second run's figures are kept.
        stub.runs.set([
            .measures(.sample(grade: grade, memory: Int64(720) * 1_048_576)), .measures(.sample(grade: grade, memory: memory)),
        ])
        let harness = try harness(stub)
        let store = harness.store

        await installAndCheck(store)

        let failures: [PageTranslationCheckFailure] = [
            .missedBalloons(found: 4, of: 6), .misread(read: 4, of: 6), .untranslated(translated: 4, of: 6),
            .misplaced(inPlace: 3, of: 6),
            .tooMuchMemory(bytes: memory, limit: PageTranslationDeviceCheckLimits.memory),
        ]
        #expect(store.requiredModelsState == .notCapable(.check(failures)))
        for id in defaultSet { #expect(store.state(of: id) == .installed) }
        #expect(try storedRecord(harness).failures == failures)
        #expect(stub.calls == 2)
    }

    @Test func modelsThatDoNotRunFailTheCheck() async throws {
        let stub = DeviceCheckStub()
        stub.runs.set([.fails])
        let store = try harness(stub).store

        await installAndCheck(store)

        #expect(store.requiredModelsState == .notCapable(.check([.modelsFailed])))
    }

    /// Check again runs with the models in place, whatever the stored result said.
    @Test func checkAgainRunsTheCheckWithTheInstalledModels() async throws {
        let stub = DeviceCheckStub()
        stub.runs.set([.fails])
        let store = try harness(stub).store
        await installAndCheck(store)

        store.checkDeviceAgain()
        #expect(store.requiredModelsState == .checking(.running))
        await store.waitUntilDeviceCheckEnds()

        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 2)
    }

    // MARK: When it runs again

    @Test func theStoredResultHoldsForTheSameInstall() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        await installAndCheck(harness.store)

        let again = harness.makeStore()
        await installAndCheck(again)

        #expect(again.requiredModelsState == .ready)
        #expect(stub.calls == 1)
    }

    /// Core ML builds the models' programs again after an update of the app or of the system,
    /// and after any install of the app: each runs the check again.
    @Test(arguments: [
        PageTranslationInstall(app: "1.1 (11)", folder: "C3D4", system: DeviceCheckStub.install.system),
        PageTranslationInstall(app: DeviceCheckStub.install.app, folder: "C3D4", system: DeviceCheckStub.install.system),
        PageTranslationInstall(app: DeviceCheckStub.install.app, folder: "A1B2", system: "Version 26.4 (Build 23E1)"),
    ])
    func anUpdateRunsTheCheckAgain(update: PageTranslationInstall) async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        await installAndCheck(harness.store)

        harness.deviceCheck = stub.environment(install: update)
        let updated = harness.makeStore()
        await installAndCheck(updated)

        #expect(updated.requiredModelsState == .ready)
        #expect(stub.calls == 2)
        #expect(try storedRecord(harness).install == update)
    }

    /// Other models are checked of their own; the switch for sound effects is not part of it.
    @Test func otherModelsAreCheckedOfTheirOwn() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        try harness.copyIn(.v4s)
        let store = harness.store
        await installAndCheck(store)

        harness.settings.modelSet.translatesSoundEffects = true
        store.checkDeviceIfDue()
        #expect(store.requiredModelsState == .ready)

        harness.settings.modelSet.detector = .v4s
        #expect(store.requiredModelsState == .checking(.running))
        store.checkDeviceIfDue()
        await store.waitUntilDeviceCheckEnds()
        #expect(store.requiredModelsState == .ready)
        #expect(stub.inputs.get().map(\.pipeline.modelSet.detector) == [.k2xl, .v4s])
    }

    // MARK: Waiting

    @Test(arguments: [
        (PageTranslationHeat.serious, false, PageTranslationCheckWait.heat),
        (.critical, false, .heat),
        (.nominal, true, .lowPower),
    ])
    func theCheckWaitsAndDoesNotFail(heat: PageTranslationHeat, lowPower: Bool, wait: PageTranslationCheckWait) async throws {
        let stub = DeviceCheckStub()
        stub.change { $0.heat = heat; $0.isLowPowerModeEnabled = lowPower }
        let store = try harness(stub).store
        await store.refresh()
        await store.waitUntilIdle()

        await waitUntil("the check waits") { store.requiredModelsState == .checking(.waiting(wait)) }
        #expect(stub.calls == 0)

        stub.change { $0.heat = .fair; $0.isLowPowerModeEnabled = false }
        await store.waitUntilDeviceCheckEnds()
        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 1)
    }

    /// A run during which the device turns hot, or the app leaves the foreground, says nothing
    /// about the device: it is stopped, and the check runs again once it may.
    @Test(arguments: [true, false])
    func aRunCutShortStartsAgain(byHeat: Bool) async throws {
        let stub = DeviceCheckStub()
        stub.runs.set([.hangs])
        let harness = try harness(stub)
        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()
        await waitUntil("the first run started") { stub.calls == 1 }
        #expect(FileManager.default.fileExists(atPath: harness.layout.deviceCheckStartURL.path(percentEncoded: false)))

        stub.change { if byHeat { $0.heat = .serious } else { $0.isInForeground = false } }
        let wait: PageTranslationCheckWait = byHeat ? .heat : .background
        await waitUntil("the check waits") { store.requiredModelsState == .checking(.waiting(wait)) }
        // A run that was stopped is not one the app did not survive.
        #expect(!FileManager.default.fileExists(atPath: harness.layout.deviceCheckStartURL.path(percentEncoded: false)))

        stub.change { $0.heat = .nominal; $0.isInForeground = true }
        await store.waitUntilDeviceCheckEnds()
        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 2)
    }

    @Test func aSuspendedRunIsRunAgain() async throws {
        let stub = DeviceCheckStub()
        stub.runs.set([.isSuspended])
        let store = try harness(stub).store

        await installAndCheck(store)

        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 2)
    }

    // MARK: A check the app did not survive

    @Test func aCheckTheAppDidNotSurviveIsNotRunAgain() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        try writeStart(install: DeviceCheckStub.install, in: harness)
        let store = harness.store

        await installAndCheck(store)

        #expect(store.requiredModelsState == .notCapable(.check([.interrupted])))
        #expect(stub.calls == 0)
        #expect(!FileManager.default.fileExists(atPath: harness.layout.deviceCheckStartURL.path(percentEncoded: false)))
        #expect(try storedRecord(harness).failures == [.interrupted])
    }

    /// The mark of a check under an earlier install says nothing about this one.
    @Test func aStartUnderAnotherInstallIsForgotten() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        let earlier = PageTranslationInstall(app: "0.9 (9)", folder: "OLD", system: DeviceCheckStub.install.system)
        try writeStart(install: earlier, in: harness)
        let store = harness.store

        await installAndCheck(store)

        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 1)
    }

    private func writeStart(install: PageTranslationInstall, in harness: StoreHarness) throws {
        let start = PageTranslationCheckStart(install: install, modelSetKey: defaultKey, repaint: .lamaManga, date: .now)
        try FileManager.default.createDirectory(at: harness.root, withIntermediateDirectories: true)
        try JSONEncoder().encode(start).write(to: harness.layout.deviceCheckStartURL)
    }

    // MARK: A chip that is turned down

    @Test func aTurnedDownChipDownloadsNothing() async throws {
        let stub = DeviceCheckStub()
        let harness = StoreHarness()
        harness.publishDefaultSet()
        harness.deviceCheck = stub.environment(modelIdentifier: "iPad8,7")
        let store = harness.store
        await store.refresh()

        #expect(store.requiredModelsState == .notCapable(.chip("A12X")))
        store.downloadRequiredModels()
        await store.waitUntilIdle()

        #expect(harness.transport.requests.isEmpty)
        for id in defaultSet { #expect(store.state(of: id) == .missing) }
        #expect(store.requiredModelsState == .notCapable(.chip("A12X")))
    }

    /// Models that are on such a device stay, and are never checked or loaded.
    @Test func aTurnedDownChipKeepsWhatIsInstalled() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub, modelIdentifier: "iPhone11,8")
        let store = harness.store

        await installAndCheck(store)
        await store.refresh()
        await store.waitUntilIdle()

        for id in defaultSet { #expect(store.state(of: id) == .installed) }
        #expect(store.requiredModelsState == .notCapable(.chip("A12")))
        #expect(stub.calls == 0)
        #expect(harness.compiler.prepared.isEmpty)
    }

    // MARK: Deleting

    @Test func deletingAModelOfTheCheckStopsIt() async throws {
        let stub = DeviceCheckStub()
        stub.runs.set([.hangs])
        let harness = try harness(stub)
        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()
        await waitUntil("the run started") { stub.calls == 1 }

        await store.delete([.k2xl])

        #expect(store.deviceCheckActivity == nil)
        #expect(store.state(of: .k2xl) == .missing)
        if case .missing = store.requiredModelsState {} else { Issue.record("\(store.requiredModelsState)") }
        #expect(!FileManager.default.fileExists(atPath: harness.layout.deviceCheckURL.path(percentEncoded: false)))
        #expect(stub.calls == 1)
    }

    /// Without a check (tests of everything else, the harnesses' stores) installed models are
    /// ready as before.
    @Test func withoutACheckInstalledModelsAreReady() async throws {
        let harness = StoreHarness()
        for id in defaultSet { try harness.copyIn(id) }
        let store = harness.store

        await installAndCheck(store)

        #expect(store.requiredModelsState == .ready)
        #expect(store.turnedDownChip == nil)
    }

    /// A harness launch that measures something else holds the check: it does not start, so
    /// the launch's exit cuts nothing short and leaves no mark.
    @Test func aHeldCheckDoesNotStart() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        let store = harness.store
        store.holdsDeviceCheck = true

        await installAndCheck(store)
        store.checkDeviceIfDue()

        #expect(stub.calls == 0)
        #expect(store.deviceCheckActivity == nil)
        #expect(!FileManager.default.fileExists(atPath: harness.layout.deviceCheckStartURL.path(percentEncoded: false)))
        // Not ready either: the result that would hold for these models is not there.
        #expect(store.requiredModelsState == .checking(.running))
    }
}
