import EhModels
import Foundation
import Observation
import Testing
@testable import EhCore

/// Which models the choices of the settings mean for a user, given what their sources
/// offer: the default is resolved to the best model they can have.
@MainActor
@Suite struct PageTranslationModelStoreChoicesTests {
    // MARK: The owner

    @Test func withAPrivateStoreTheChoicesAreTakenAsTheyAre() async {
        let harness = StoreHarness()
        let store = await harness.loadedStore()

        #expect(store.privateStoreAddress == StoreSamples.privateStore)
        #expect(store.resolvedDetector == .highRes)
        #expect(store.resolvedModelSet == .default)
        #expect(store.resolvedRepaint == .hayaiNano)
        #expect(store.requiredArtifacts == [.highRes, .cpt2, .jmtFast1, .hayaiNano])
        #expect(StoreSamples.catalog.artifacts.allSatisfy { store.isAvailable($0.id) })
        #expect(store.requiredModelsIncludeNonCommercial)
    }

    // MARK: Everyone else

    /// Without a private store the default detector is the best one a public store may
    /// hold; the setting itself is not touched.
    @Test func withAPublicStoreTheDefaultDetectorIsTheOneEveryoneMayHave() async {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        let store = await harness.loadedStore()

        #expect(harness.settings.modelSet.detector == .highRes)
        #expect(store.resolvedDetector == .v4s)
        #expect(store.resolvedModelSet == PageTranslationModelSet(detector: .v4s, reader: .cpt2, translator: .jmtFast1))
        #expect(store.requiredArtifacts == [.v4s, .cpt2, .jmtFast1, .hayaiNano])
        #expect(!store.isAvailable(.highRes))
        #expect(store.isAvailable(.v4s))
        #expect(store.requiredModelsState == .missing(bytes: [ModelArtifactID.v4s, .cpt2, .jmtFast1, .hayaiNano]
            .reduce(0) { $0 + StoreSamples.artifact($1).downloadSize }))
    }

    @Test func thePublicSetDownloadsWithNoTokenAndNothingToSetUp() async {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        for id in [ModelArtifactID.v4s, .cpt2, .hayaiNano] { harness.publish(id, at: StoreSamples.publicStore) }
        harness.publish(.jmtFast1, atPublisher: StoreSamples.publisher)
        let store = await harness.loadedStore()

        store.downloadRequiredModels()
        await store.waitUntilIdle()

        #expect(store.requiredModelsState == .ready)
        #expect(harness.transport.requests.allSatisfy { $0.token == nil })
        #expect(harness.transport.requests(to: "private.example").isEmpty)
    }

    /// Until a public store exists, someone without a private one has no detector at all:
    /// the screens say a source is needed.
    @Test func withNoStoreAtAllASourceIsNeeded() async {
        let harness = StoreHarness(privateStore: false)
        let store = await harness.loadedStore()

        #expect(store.privateStoreAddress == nil)
        #expect(store.resolvedDetector == nil)
        #expect(store.resolvedReader == nil)
        // The translator comes from its author, whatever stores there are.
        #expect(store.resolvedTranslator == .jmtFast1)
        #expect(store.resolvedModelSet == nil)
        #expect(store.resolvedRepaint == .off)
        #expect(store.requiredModelsState == .unavailable)
        #expect(store.requiredArtifacts == [.jmtFast1])
    }

    /// The better detector is theirs from the moment their own copy is on the device.
    @Test func aModelThatIsInstalledCanBeChosenWhateverTheSourcesOffer() async throws {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        try harness.copyIn(.highRes)
        let store = harness.store
        #expect(store.resolvedDetector == .v4s)

        await store.refresh()
        await store.waitUntilIdle()

        #expect(store.isAvailable(.highRes))
        #expect(store.resolvedDetector == .highRes)
        #expect(store.requiredArtifacts.first == .highRes)
    }

    // MARK: Choices

    @Test func aChosenModelIsKeptWhenItCanBeHad() async {
        let harness = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        harness.settings.modelSet = PageTranslationModelSet(detector: .v4s, reader: .cpt2, translator: .jmtFast1)
        harness.settings.repaint = .off
        let store = await harness.loadedStore()

        #expect(store.resolvedModelSet == harness.settings.modelSet)
        #expect(store.resolvedRepaint == .off)
        #expect(store.requiredArtifacts == [.v4s, .cpt2, .jmtFast1])
    }

    /// The switch for sound effects is part of the resolved set, so the reader's count of
    /// pages translated before and the service's setup both follow it. With a detector that
    /// has no sound-effect class it names nothing.
    @Test func theResolvedSetCarriesTheSwitchForSoundEffects() async {
        let harness = StoreHarness()
        harness.settings.modelSet = PageTranslationModelSet(translatesSoundEffects: true)
        let store = await harness.loadedStore()
        #expect(store.resolvedModelSet == PageTranslationModelSet(translatesSoundEffects: true))
        #expect(store.resolvedModelSet?.key == "highres768.cpt2.jmt1.t1.sfx")
        #expect(store.requiredArtifacts == [.highRes, .cpt2, .jmtFast1, .hayaiNano])

        let everyone = StoreHarness(privateStore: false, publicStore: StoreSamples.publicStore)
        everyone.settings.modelSet = PageTranslationModelSet(translatesSoundEffects: true)
        await everyone.store.refresh()
        #expect(everyone.store.resolvedModelSet?.detector == .v4s)
        #expect(everyone.store.resolvedModelSet?.key == PageTranslationModelSet(detector: .v4s).key)
    }

    /// A model is offered once it has an entry in the catalog. Until then a choice of it
    /// falls back to the first of its kind that has one.
    @Test func aChoiceWithoutACatalogEntryFallsBack() async {
        let harness = StoreHarness()
        harness.settings.modelSet.detector = .rtmdet2
        harness.settings.modelSet.reader = .narSmall
        harness.settings.repaint = .bigLama
        let store = await harness.loadedStore()

        #expect(!store.isAvailable(.rtmdet2))
        #expect(store.resolvedDetector == .highRes)
        #expect(store.resolvedReader == .cpt2)
        #expect(store.resolvedRepaint == .hayaiNano)
    }

    @Test func aPrivateStoreAddressThatIsNotOneCountsAsNone() async {
        let harness = StoreHarness(privateStore: false)
        harness.settings.sourceAddress = "not an address"
        let store = await harness.loadedStore()

        #expect(store.privateStoreAddress == nil)
        #expect(store.resolvedDetector == nil)

        harness.settings.sourceAddress = "  https://huggingface.co/someone/models/resolve/main/ "
        #expect(store.privateStoreAddress?.absoluteString == "https://huggingface.co/someone/models/resolve/main")
        #expect(store.resolvedDetector == .highRes)
    }

    // MARK: Where the set stands

    @Test func theSetShowsItsDownloadAsOneProgress() async {
        let harness = StoreHarness()
        harness.publishDefaultSet()
        harness.transport.hang(harness.address(of: "Nano.mlpackage/Data/com.apple.CoreML/weights/weight.bin", in: .hayaiNano))
        let store = await harness.loadedStore()
        let total = [ModelArtifactID.highRes, .cpt2, .jmtFast1, .hayaiNano].reduce(Int64(0)) {
            $0 + StoreSamples.artifact($1).downloadSize
        }

        store.downloadRequiredModels()
        await waitUntil("three of the four models are installed") {
            [ModelArtifactID.highRes, .cpt2, .jmtFast1].allSatisfy { store.state(of: $0) == .installed }
        }
        await waitUntil("everything but the held file has arrived") {
            store.requiredModelsState == .downloading(ModelTransferProgress(completedBytes: total - 2048, totalBytes: total))
        }

        await store.deleteAll()
    }

    @Test func theSetIsPreparingWhileModelsAreCheckedAndCompiled() async throws {
        let harness = StoreHarness()
        for id in StoreSamples.defaultSet { try harness.copyIn(id) }
        let compiling = harness.compiler.holdCompiling()
        let store = harness.store

        await store.refresh()
        await waitUntil("a package is being compiled") { !harness.compiler.compiled.isEmpty }
        #expect(store.requiredModelsState == .preparing)
        compiling.finish()
        await store.waitUntilIdle()

        #expect(store.requiredModelsState == .ready)
        #expect(harness.transport.requests.isEmpty)
    }

    /// A screen that shows the set is told when it changes, and by nothing else.
    @Test func theSetsStateIsObservable() async {
        let harness = StoreHarness()
        harness.publishDefaultSet()
        let store = await harness.loadedStore()
        let changed = Shared(false)
        withObservationTracking {
            _ = store.requiredModelsState
        } onChange: {
            changed.set(true)
        }
        #expect(!changed.get())

        store.downloadRequiredModels()

        #expect(changed.get())
        await store.waitUntilIdle()
    }
}
