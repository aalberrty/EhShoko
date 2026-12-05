import EhModels
import Foundation
import Testing
@testable import EhCore

/// A translator that does not fit in memory beside the repaint model is used with Repaint
/// artwork off: the store's answer to "what is drawn with", which the service and the
/// download both follow, while the setting keeps its repaint model.
@MainActor
@Suite struct PageTranslationModelStoreMemoryFitTests {
    /// The language model of the samples leaves no room for the repaint model on this device.
    private func harness() -> StoreHarness {
        let harness = StoreHarness()
        harness.memoryFit = PageTranslationMemoryFit(
            translatorsWithoutRepaint: [.galTransl4B], measuredMemory: 6_000_000_000, deviceMemory: 6_000_000_000
        )
        return harness
    }

    @Test func withThatTranslatorRepaintIsOffAndItsModelIsNotNeeded() async {
        let harness = harness()
        harness.settings.modelSet.translator = .galTransl4B
        let store = harness.store
        await store.refresh()

        #expect(store.translatorWithoutRepaint == .galTransl4B)
        #expect(store.resolvedRepaint == .off)
        // The setting is not touched: it is what another translator draws with.
        #expect(harness.settings.repaint == .lamaManga)
        #expect(store.requiredArtifacts == [.k2xl, .cpt2, .galTransl4B])
    }

    @Test func withAnotherTranslatorTheChosenRepaintModelIsUsed() async {
        let harness = harness()
        let store = harness.store
        await store.refresh()

        #expect(store.translatorWithoutRepaint == nil)
        #expect(store.resolvedRepaint == .lamaManga)
        #expect(store.requiredArtifacts == [.k2xl, .cpt2, .jmtFast1, .lamaManga])

        harness.settings.modelSet.translator = .galTransl4B
        #expect(store.resolvedRepaint == .off)
        harness.settings.modelSet.translator = .jmtFast1
        #expect(store.resolvedRepaint == .lamaManga)
    }

    @Test func onADeviceWithMoreMemoryNothingChanges() async {
        let harness = harness()
        harness.memoryFit.deviceMemory = 8_000_000_000
        harness.settings.modelSet.translator = .galTransl4B
        let store = harness.store
        await store.refresh()

        #expect(store.translatorWithoutRepaint == nil)
        #expect(store.resolvedRepaint == .lamaManga)
        #expect(store.requiredArtifacts == [.k2xl, .cpt2, .galTransl4B, .lamaManga])
    }

    /// The set is ready without the repaint model, and what the service is handed loads none
    /// although the model is installed.
    @Test func theSetIsReadyWithoutTheRepaintModelAndPagesAreFilled() async throws {
        let harness = harness()
        harness.settings.modelSet.translator = .galTransl4B
        for id in [ModelArtifactID.k2xl, .cpt2, .galTransl4B] { try harness.copyIn(id) }
        let store = harness.store
        await store.refresh()
        await store.waitUntilIdle()

        #expect(store.requiredModelsState == .ready)

        try harness.copyIn(.lamaManga)
        await store.refresh()
        await store.waitUntilIdle()
        #expect(store.state(of: .lamaManga) == .installed)

        let modelSet = try #require(store.resolvedModelSet)
        let setup = PageTranslationSetup.resolve(modelSet: modelSet, repaint: store.resolvedRepaint) {
            store.installedFiles(of: $0)
        }
        #expect(setup.repaint == .off)
        #expect(setup.repaintModel == nil)
        #expect(!setup.artifacts.contains(.lamaManga))
        #expect(setup.variant.repaint == .off)
    }

    /// A translator that cannot be had falls back to one that can, and the rule follows the
    /// translator that is used, not the one the setting names.
    @Test func theRuleFollowsTheTranslatorThatIsUsed() async {
        let harness = StoreHarness(privateStore: false)
        harness.memoryFit = PageTranslationMemoryFit(
            translatorsWithoutRepaint: [.galTransl4B], measuredMemory: 1, deviceMemory: 1
        )
        // With no public store the language model cannot be had; the default translator can.
        harness.settings.modelSet.translator = .galTransl4B
        let store = harness.store
        await store.refresh()

        #expect(store.resolvedTranslator == .jmtFast1)
        #expect(store.translatorWithoutRepaint == nil)
    }
}
