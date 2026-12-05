import EhCore
import EhFeatures
import EhModels
import Foundation
import Testing

/// Settings › Translation with a translator that does not fit in memory beside the repaint
/// model: Repaint artwork is off and says why, no repaint model can be chosen, and the one
/// that was chosen comes back with another translator.
@Suite struct PageTranslationSettingsMemoryFitTests {
    /// The default set and the samples' language model installed; the language model leaves
    /// no room for the repaint model on this device.
    private func harness() async throws -> TranslationStoreHarness {
        let harness = TranslationStoreHarness()
        harness.memoryFit = PageTranslationMemoryFit(
            translatorsWithoutRepaint: [.galTransl4B], measuredMemory: 6_000_000_000, deviceMemory: 6_000_000_000
        )
        try harness.copyIn([.galTransl4B])
        try await harness.installDefaultSet()
        return harness
    }

    @Test func choosingThatTranslatorTurnsRepaintOffAndKeepsTheSetting() async throws {
        let harness = try await harness()
        let model = harness.makeModel()
        await model.load()
        #expect(model.translatorKeepingRepaintOff == nil)
        #expect(model.repaint == .lamaManga)

        await model.choose(.translator(.galTransl4B))

        #expect(model.translatorKeepingRepaintOff == .galTransl4B)
        #expect(model.repaint == .off)
        #expect(model.current(.repaint) == .repaint(.off))
        #expect(harness.settings.pageTranslationRepaint == .lamaManga)
        // The set works without the repaint model.
        #expect(model.setState == .ready)
        #expect(harness.store.requiredArtifacts == [.k2xl, .cpt2, .galTransl4B])
    }

    @Test func theRepaintCardsSayWhyAndCannotBeChosen() async throws {
        let harness = try await harness()
        let model = harness.makeModel()
        await model.load()
        await model.choose(.translator(.galTransl4B))

        let cards = model.cards(for: .repaint)
        #expect(cards.map(\.choice) == [.repaint(.off), .repaint(.lamaManga)])
        let off = cards[0]
        let lama = cards[1]
        #expect(off.isSelected)
        #expect(off.availability == .noDownload)
        #expect(!lama.isSelected)
        #expect(lama.availability == .offForTranslator(.galTransl4B))
        #expect(!lama.canBeChosen)
        #expect(!model.canChoose(.repaint(.lamaManga)))
        #expect(model.canChoose(.repaint(.off)))
        // Its figures are still shown.
        #expect(lama.figureGroups.flatMap(\.figures) == PageTranslationMeasurements.figures(for: .lamaManga))
        // The cards of the other kinds are as they were.
        #expect(model.cards(for: .translator).allSatisfy { $0.canBeChosen })
    }

    /// A tap on either card changes nothing: Off is not a choice here, and taking it as one
    /// would lose the repaint model the setting keeps.
    @Test func tappingARepaintCardChangesNothing() async throws {
        let harness = try await harness()
        let model = harness.makeModel()
        await model.load()
        await model.choose(.translator(.galTransl4B))
        let before = harness.transport.requests.count

        await model.choose(.repaint(.lamaManga))
        await model.choose(.repaint(.off))

        #expect(harness.settings.pageTranslationRepaint == .lamaManga)
        #expect(model.repaint == .off)
        #expect(model.pending.isEmpty)
        #expect(harness.transport.requests.count == before)
    }

    @Test func anotherTranslatorBringsTheChosenRepaintModelBack() async throws {
        let harness = try await harness()
        let model = harness.makeModel()
        await model.load()
        await model.choose(.translator(.galTransl4B))
        #expect(model.repaint == .off)

        await model.choose(.translator(.jmtFast1))

        #expect(model.translatorKeepingRepaintOff == nil)
        #expect(model.repaint == .lamaManga)
        let lama = model.cards(for: .repaint)[1]
        #expect(lama.isSelected)
        #expect(lama.availability == .installed)
        #expect(lama.canBeChosen)
    }

    /// Someone who had Repaint artwork off keeps it off, and is still told why no repaint
    /// model can be chosen.
    @Test func withRepaintAlreadyOffTheModelsStillCannotBeChosen() async throws {
        let harness = try await harness()
        let model = harness.makeModel()
        await model.load()
        await model.choose(.repaint(.off))
        await model.choose(.translator(.galTransl4B))

        #expect(harness.settings.pageTranslationRepaint == .off)
        #expect(model.cards(for: .repaint)[1].availability == .offForTranslator(.galTransl4B))

        await model.choose(.translator(.jmtFast1))
        #expect(model.repaint == .off)
        #expect(model.cards(for: .repaint)[1].canBeChosen)
    }

    @Test func onADeviceWithMoreMemoryTheScreenIsAsBefore() async throws {
        let harness = TranslationStoreHarness()
        harness.memoryFit = PageTranslationMemoryFit(
            translatorsWithoutRepaint: [.galTransl4B], measuredMemory: 6_000_000_000, deviceMemory: 8_000_000_000
        )
        try harness.copyIn([.galTransl4B])
        try await harness.installDefaultSet()
        let model = harness.makeModel()
        await model.load()

        await model.choose(.translator(.galTransl4B))

        #expect(model.translatorKeepingRepaintOff == nil)
        #expect(model.repaint == .lamaManga)
        #expect(model.cards(for: .repaint).allSatisfy { $0.canBeChosen })
    }
}
