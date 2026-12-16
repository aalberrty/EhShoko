import EhCore
import EhFeatures
import EhModels
import EhPageTranslation
import Foundation
import Synchronization
import Testing

/// What the reader and Settings › Translation do when the device check runs, fails, or turns
/// the chip down.
@Suite struct PageTranslationDeviceCheckFeatureTests {
    // MARK: The reader

    /// The chip is known without the store's folder: Translate is dimmed from the first page
    /// on, and a press shows the note at once and asks for nothing.
    @Test func onATurnedDownChipTranslateIsDimmedAndAPressShowsTheNote() async throws {
        let harness = try ReaderTranslationHarness()
        harness.models.deviceCheck = FeatureDeviceCheck().environment(modelIdentifier: "iPad8,7")
        let model = await harness.openedModel()

        await readerEventually { model.translationAvailability == .notCapable(.chip("A12X")) }
        model.toggleTranslation()

        #expect(model.translationNote == .chip("A12X"))
        #expect(model.destination == nil)
        #expect(!model.translation.isOn)
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.service.opened.isEmpty)
        #expect(harness.models.transport.requests.isEmpty)
    }

    @Test func aPressWhileTheCheckRunsWaitsAndTurnsOnWhenItPasses() async throws {
        let check = FeatureDeviceCheck()
        check.holds()
        let harness = try ReaderTranslationHarness()
        try await harness.storeImageURLs()
        try await harness.models.installCheckableSet(check: check.environment())
        let model = await harness.openedModel()

        model.toggleTranslation()
        await readerEventually { model.destination == .translationDownload }
        #expect(model.translationAvailability == .installing(nil))
        #expect(!model.translation.isOn)

        check.release()
        await readerEventually { model.translation.isOn }
        #expect(harness.service.opened == [harness.gid])
    }

    @Test func aPressAfterAFailedCheckShowsTheNote() async throws {
        let check = FeatureDeviceCheck()
        check.fails()
        let harness = try ReaderTranslationHarness()
        try await harness.models.installCheckableSet(check: check.environment())
        let store = harness.models.store
        await waitFor("the check failed") { store.requiredModelsState == .notCapable(.check([.modelsFailed])) }
        let model = await harness.openedModel()

        model.toggleTranslation()
        await readerEventually { model.translationNote != nil }

        #expect(model.translationNote == .check([.modelsFailed]))
        #expect(harness.service.opened.isEmpty)
    }

    /// A failed check kept from an earlier launch dims Translate after the first page, before
    /// the folder is read. A press reads the folder first: with the models deleted since, it
    /// offers them again and not the note.
    @Test func aFailedCheckKeptFromBeforeDimsTranslateBeforeAPress() async throws {
        let harness = try ReaderTranslationHarness()
        let models = harness.models
        models.deviceCheck = FeatureDeviceCheck().environment()
        let store = models.store
        // Under the choices as made: before the folder is read they cannot be resolved.
        let record = PageTranslationDeviceCheckRecord(
            install: FeatureDeviceCheck.install,
            modelSetKey: PageTranslationModelStore.deviceCheckKey(models.settings.pageTranslationModelSet),
            repaint: models.settings.pageTranslationRepaint, date: .now, measurement: nil, reference: nil,
            failures: [.modelsFailed]
        )
        let url = ModelStoreLayout(root: models.root).deviceCheckURL
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(record).write(to: url)
        let model = await harness.openedModel()

        await readerEventually { model.translationAvailability == .notCapable(.check([.modelsFailed])) }
        #expect(!store.isLoaded)

        model.toggleTranslation()
        await readerEventually { model.destination == .translationDownload }
        #expect(model.translationNote == nil)
    }

    // MARK: Settings

    @Test func aTurnedDownChipOffersNoDownloadInSettings() async throws {
        let harness = TranslationStoreHarness()
        harness.deviceCheck = FeatureDeviceCheck().environment(modelIdentifier: "iPhone11,2")
        try harness.copyIn([.v4s])
        let model = harness.makeModel()
        await model.load()
        await waitFor("the detector copied in is installed") { harness.store.state(of: .v4s) == .installed }

        #expect(model.setState == .notCapable(.chip("A12")))
        #expect(model.topAction == nil)
        #expect(!model.canCheckAgain)
        // What is installed can still be chosen; nothing else can.
        #expect(model.canChoose(.detector(.v4s)))
        #expect(!model.canChoose(.translator(.galTransl4B)))
        #expect(model.canChoose(.repaint(.off)))
        let before = harness.transport.requests.count
        model.performTopAction()
        harness.store.downloadRequiredModels()
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.transport.requests.count == before)
    }

    @Test func aFailedCheckOffersCheckAgain() async throws {
        let check = FeatureDeviceCheck()
        check.fails()
        let harness = TranslationStoreHarness()
        try await harness.installCheckableSet(check: check.environment())
        let model = harness.makeModel()
        await model.load()
        await waitFor("the check failed") { model.setState == .notCapable(.check([.modelsFailed])) }

        #expect(model.canCheckAgain)
        #expect(model.topAction == nil)

        model.checkAgain()
        await waitFor("the check passed") { model.setState == .ready }
        #expect(!model.canCheckAgain)
        #expect(check.calls == 2)
    }

    /// Installed files that make no pipeline fail the check at once, without a run: the
    /// models are never left at "checking" with nothing to run.
    @Test func installedFilesThatMakeNoPipelineFailTheCheck() async throws {
        let check = FeatureDeviceCheck()
        let harness = TranslationStoreHarness()
        harness.deviceCheck = check.environment()
        try await harness.installDefaultSet()
        let model = harness.makeModel()
        await model.load()

        await waitFor("the check failed") { model.setState == .notCapable(.check([.modelsFailed])) }
        #expect(check.calls == 0)
        #expect(model.canCheckAgain)
    }
}

/// A device check whose runs pass, fail or wait for the test.
nonisolated final class FeatureDeviceCheck: Sendable {
    private struct State {
        var failsNext = false
        var gate: AsyncStream<Void>?
        var release: AsyncStream<Void>.Continuation?
        var calls = 0
    }

    private let state = Mutex(State())

    var calls: Int { state.withLock { $0.calls } }

    /// The next run fails.
    func fails() {
        state.withLock { $0.failsNext = true }
    }

    /// Runs wait until `release()`.
    func holds() {
        let (gate, release) = AsyncStream<Void>.makeStream()
        state.withLock {
            $0.gate = gate
            $0.release = release
        }
    }

    /// Lets the waiting run go on; later runs do not wait.
    func release() {
        let release = state.withLock { state in
            defer {
                state.gate = nil
                state.release = nil
            }
            return state.release
        }
        release?.finish()
    }

    struct ModelsDidNotLoad: Error {}

    static let install = PageTranslationInstall(app: "1.0 (1)", folder: "F", system: "S")

    func environment(modelIdentifier: String = "iPhone15,3") -> PageTranslationDeviceCheckEnvironment {
        PageTranslationDeviceCheckEnvironment(
            modelIdentifier: modelIdentifier,
            install: Self.install,
            conditions: { PageTranslationCheckConditions(heat: .nominal, isLowPowerModeEnabled: false, isInForeground: true) },
            conditionChanges: { AsyncStream { _ in } },
            measure: { [self] _ in
                let (fails, gate) = state.withLock { state in
                    state.calls += 1
                    defer { state.failsNext = false }
                    return (state.failsNext, state.gate)
                }
                if let gate { for await _ in gate {} }
                if fails { throw ModelsDidNotLoad() }
                let times = CheckPageTimes(total: 1, detection: 0.2, reading: 0.3, translating: 0.3, drawing: 0.2)
                return PageTranslationCheckMeasurement(
                    grade: CheckPageGrade(total: 6, found: 6, read: 6, translated: 6, inPlace: 6, strayPatches: 0),
                    warmUp: times, timed: times, loadSeconds: 1, memoryAdded: 200 * 1_048_576,
                    translatorIsLanguageModel: false
                )
            },
            now: { .now }
        )
    }
}
