import EhModels
import EhPageTranslation
import Foundation
import Testing
@testable import EhCore

/// The device check where it meets the rest of the store's life: a wake in the background,
/// a run that is thrown away, a run over the memory limit, a model deleted, a device that
/// turns hot, and a later look at the folder.
@MainActor
@Suite struct PageTranslationModelStoreDeviceCheckRecoveryTests {
    private let defaultSet: [ModelArtifactID] = [.k2xl, .cpt2, .jmtFast1, .lamaManga]

    private func harness(_ stub: DeviceCheckStub) throws -> StoreHarness {
        let harness = StoreHarness()
        for id in defaultSet { try harness.copyIn(id) }
        harness.deviceCheck = stub.environment()
        return harness
    }

    private func installAndCheck(_ store: PageTranslationModelStore) async {
        await store.refresh()
        await store.waitUntilIdle()
        await store.waitUntilDeviceCheckEnds()
    }

    private func hasStart(_ harness: StoreHarness) -> Bool {
        FileManager.default.fileExists(atPath: harness.layout.deviceCheckStartURL.path(percentEncoded: false))
    }

    private func hasRecord(_ harness: StoreHarness) -> Bool {
        FileManager.default.fileExists(atPath: harness.layout.deviceCheckURL.path(percentEncoded: false))
    }

    // MARK: A wake in the background

    /// The download ends while the app is in the background: the system wakes it to install.
    /// Back in the foreground the check runs, with no screen reading the folder again.
    @Test func aCheckDueAfterAWakeInTheBackgroundRunsInTheForeground() async throws {
        let stub = DeviceCheckStub()
        stub.change { $0.isInForeground = false }
        let harness = try harness(stub)
        harness.transport.own(session: "the.session")
        let store = harness.store
        let completed = Shared(0)

        store.handleBackgroundSessionEvents(identifier: "the.session") { completed.update { $0 += 1 } }
        await waitUntil("the models are installed") { defaultSet.allSatisfy { store.state(of: $0) == .installed } }
        harness.transport.deliverEvents()
        await waitUntil("the system is told") { completed.get() == 1 }
        await waitUntil("the check waits for the foreground") {
            store.requiredModelsState == .checking(.waiting(.background))
        }
        #expect(stub.calls == 0)

        // Back in the foreground, a press of Translate.
        stub.change { $0.isInForeground = true }
        store.checkDeviceIfDue()
        await store.waitUntilDeviceCheckEnds()

        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 1)
    }

    /// Models installed in the background have had no first load. A look at the folder while
    /// the check runs leaves it for later: the two would hold the models' memory together.
    @Test func firstLoadsWaitForARunningCheck() async throws {
        let stub = DeviceCheckStub()
        stub.change { $0.isInForeground = false }
        stub.runs.set([.hangs])
        let harness = try harness(stub)
        harness.transport.own(session: "the.session")
        let store = harness.store
        store.handleBackgroundSessionEvents(identifier: "the.session") {}
        await waitUntil("the check waits") { store.requiredModelsState == .checking(.waiting(.background)) }
        harness.transport.deliverEvents()
        stub.change { $0.isInForeground = true }
        await waitUntil("the run started") { stub.calls == 1 }
        // Without a run the hanging one would wait for the next check, and the test with it.
        guard stub.calls == 1 else { return }

        await store.refresh()
        #expect(harness.compiler.prepared.isEmpty)

        await store.stopDeviceCheck()
        await store.refresh()
        await store.waitUntilIdle()
        await store.waitUntilDeviceCheckEnds()
        #expect(!harness.compiler.prepared.isEmpty)
    }

    // MARK: A run that is thrown away

    /// The app leaves the foreground during the load: the run is thrown away, and its mark
    /// goes at once, so a system that ends the app while the load unwinds leaves none.
    @Test func aRunCutShortLosesItsMarkBeforeItsLoadEnds() async throws {
        let stub = DeviceCheckStub()
        stub.runs.set([.unwindsLate])
        let harness = try harness(stub)
        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()
        await waitUntil("the run started") { stub.isHoldingLateRun }
        #expect(hasStart(harness))

        stub.change { $0.isInForeground = false }
        await waitUntil("the mark is gone") { !hasStart(harness) }
        #expect(stub.isHoldingLateRun)

        stub.releaseLateRun()
        await waitUntil("the check waits") { store.requiredModelsState == .checking(.waiting(.background)) }
        stub.change { $0.isInForeground = true }
        await store.waitUntilDeviceCheckEnds()
        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 2)
    }

    @Test func aStoppedRunLosesItsMarkBeforeItsLoadEnds() async throws {
        let stub = DeviceCheckStub()
        stub.runs.set([.unwindsLate])
        let harness = try harness(stub)
        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()
        await waitUntil("the run started") { stub.isHoldingLateRun }

        let deleting = Task { await store.delete([.k2xl]) }
        await waitUntil("the mark is gone") { !hasStart(harness) }
        #expect(stub.isHoldingLateRun)

        stub.releaseLateRun()
        await deleting.value
        #expect(store.deviceCheckActivity == nil)
        #expect(!hasRecord(harness))
    }

    // MARK: Over the memory limit

    /// The footprint is the whole app's: a run over the limit is run again at once, and the
    /// second run's figures are what is kept.
    @Test func aSecondRunWithinTheLimitPasses() async throws {
        let stub = DeviceCheckStub()
        let second = PageTranslationCheckMeasurement.sample(memory: Int64(430) * 1_048_576)
        stub.runs.set([.measures(.sample(memory: Int64(530) * 1_048_576)), .measures(second)])
        let harness = try harness(stub)
        let store = harness.store

        await installAndCheck(store)

        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 2)
        #expect(store.deviceCheckRecord?.measurement == second)
    }

    @Test func aSecondRunOverTheLimitFails() async throws {
        let stub = DeviceCheckStub()
        let second = PageTranslationCheckMeasurement.sample(memory: Int64(510) * 1_048_576)
        stub.runs.set([.measures(.sample(memory: Int64(530) * 1_048_576)), .measures(second)])
        let harness = try harness(stub)
        let store = harness.store

        await installAndCheck(store)

        let failure = PageTranslationCheckFailure.tooMuchMemory(
            bytes: Int64(510) * 1_048_576, limit: PageTranslationDeviceCheckLimits.memory
        )
        #expect(store.requiredModelsState == .notCapable(.check([failure])))
        #expect(stub.calls == 2)
        #expect(store.deviceCheckRecord?.measurement == second)
    }

    // MARK: Deleting a model of the result

    /// A result says nothing about the next download of a model it was measured with: deleting
    /// the model removes it, and the check runs again after the download, also after a failure.
    @Test(arguments: [true, false])
    func deletingAModelOfTheResultRemovesIt(passed: Bool) async throws {
        let stub = DeviceCheckStub()
        if !passed { stub.runs.set([.fails]) }
        let harness = try harness(stub)
        let store = harness.store
        await installAndCheck(store)
        #expect(store.deviceCheckRecord?.passed == passed)

        await store.delete([.cpt2])
        #expect(store.deviceCheckRecord == nil)
        #expect(!hasRecord(harness))

        try harness.copyIn(.cpt2)
        await installAndCheck(store)
        #expect(stub.calls == 2)
        #expect(store.requiredModelsState == .ready)
    }

    @Test func deletingAnotherModelKeepsTheResult() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        try harness.copyIn(.v4s)
        let store = harness.store
        await installAndCheck(store)

        await store.delete([.v4s])

        #expect(store.deviceCheckRecord?.passed == true)
        #expect(hasRecord(harness))
        #expect(store.requiredModelsState == .ready)
        #expect(stub.calls == 1)
    }

    @Test func aResultsModelsAreReadFromItsKey() {
        let record = PageTranslationDeviceCheckRecord(
            install: DeviceCheckStub.install, modelSetKey: PageTranslationModelStore.deviceCheckKey(.default),
            repaint: .lamaManga, date: .now, measurement: nil, reference: nil, failures: []
        )
        #expect(PageTranslationModelStore.artifacts(measuredBy: record) == Set(defaultSet))
        var unknown = record
        unknown.modelSetKey = "made.up.key"
        #expect(PageTranslationModelStore.artifacts(measuredBy: unknown) == nil)
    }

    // MARK: A device that turns hot in every run

    /// Each run cut short by heat waits until the device has cooled; the third ends the check
    /// as one that did not finish, so a device that turns hot in every run does not load the
    /// models without end.
    @Test func theThirdRunCutShortByHeatEndsTheCheck() async throws {
        let stub = DeviceCheckStub()
        stub.runs.set([.hangs, .hangs, .hangs])
        let harness = try harness(stub)
        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()

        for run in 1...DeviceCheckAttempts.hotRunLimit {
            await waitUntil("run \(run) started") { stub.calls == run && store.deviceCheckActivity == .running }
            stub.change { $0.heat = .serious }
            if run < DeviceCheckAttempts.hotRunLimit {
                await waitUntil("the check waits") { store.requiredModelsState == .checking(.waiting(.heat)) }
                stub.change { $0.heat = .nominal }
            }
        }
        await store.waitUntilDeviceCheckEnds()

        #expect(store.requiredModelsState == .notCapable(.check([.interrupted])))
        #expect(store.deviceCheckActivity == nil)
        #expect(stub.calls == DeviceCheckAttempts.hotRunLimit)
        #expect(!hasStart(harness))
    }

    // MARK: A later look at the folder

    /// Only the folder's first read looks for the mark of a run the app did not survive. A
    /// later read may meet the mark of a check that started during it, which is this launch's
    /// own, and leaves it alone.
    @Test func aLaterReadLeavesTheMarkToItsCheck() async throws {
        let stub = DeviceCheckStub()
        let harness = try harness(stub)
        let store = harness.store
        await installAndCheck(store)

        let start = PageTranslationCheckStart(
            install: DeviceCheckStub.install, modelSetKey: PageTranslationModelStore.deviceCheckKey(.default),
            repaint: .lamaManga, date: .now
        )
        try JSONEncoder().encode(start).write(to: harness.layout.deviceCheckStartURL)
        await store.refresh()

        #expect(store.requiredModelsState == .ready)
        #expect(store.deviceCheckRecord?.passed == true)
        #expect(hasStart(harness))
    }
}
