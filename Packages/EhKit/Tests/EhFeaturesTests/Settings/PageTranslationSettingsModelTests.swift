import EhCore
import EhFeatures
@testable import EhModels
import Foundation
import Testing

@Suite struct PageTranslationSettingsModelTests {
    // MARK: Choosing

    @Test func choosingAnInstalledModelAppliesAtOnce() async throws {
        let harness = TranslationStoreHarness()
        try harness.copyIn([.v4s])
        try await harness.installDefaultSet()
        let model = harness.makeModel()
        await model.load()
        let before = harness.transport.requests.count

        await model.choose(.detector(.v4s))

        #expect(harness.settings.pageTranslationDetector == .v4s)
        #expect(model.current(.detector) == .detector(.v4s))
        #expect(model.pending.isEmpty)
        #expect(harness.transport.requests.count == before)
        #expect(model.setState == .ready)
    }

    @Test func choosingAMissingModelDownloadsItAndAppliesOnceInstalled() async throws {
        let harness = TranslationStoreHarness()
        let model = try await harness.loadedModel(holding: .narSmall)

        await model.choose(.reader(.narSmall))

        // The current reader keeps working while the other one downloads.
        #expect(harness.settings.pageTranslationReader == .cpt2)
        #expect(model.pending[.reader] == .reader(.narSmall))
        #expect(model.setState == .ready)
        await eventually("the second reader is being fetched") { harness.isWaiting(.narSmall) }
        let card = try #require(model.cards(for: .reader).first { $0.choice == .reader(.narSmall) })
        #expect(card.isPending)
        #expect(!card.isSelected)
        guard case .downloading = card.availability else {
            Issue.record("A pending model's card shows its download, not \(card.availability)")
            return
        }

        harness.release(.narSmall)
        await eventually("the second reader is chosen") { harness.settings.pageTranslationReader == .narSmall }
        #expect(harness.store.state(of: .narSmall) == .installed)
        #expect(model.pending.isEmpty)
        #expect(model.cards(for: .reader).first { $0.isSelected }?.choice == .reader(.narSmall))
    }

    @Test func aChoiceAppliesWhenItsInstallFinishesAfterTheScreenClosed() async throws {
        let harness = TranslationStoreHarness()
        try await harness.installDefaultSet()
        harness.hold(.v4s)
        weak var released: PageTranslationSettingsModel?
        do {
            let model = harness.makeModel()
            released = model
            await model.load()
            await model.choose(.detector(.v4s))
        }
        await eventually("the detector is being fetched") { harness.isWaiting(.v4s) }
        // The watch keeps the model while its choice waits.
        #expect(released != nil)

        harness.release(.v4s)
        await eventually("the detector is chosen") { harness.settings.pageTranslationDetector == .v4s }
        await eventually("the model is released once nothing waits") { released == nil }
    }

    @Test func choosingWhileNothingIsInstalledAppliesAtOnceAndFetchesNothing() async {
        let harness = TranslationStoreHarness()
        let model = harness.makeModel()
        await model.load()

        await model.choose(.detector(.v4s))

        #expect(harness.settings.pageTranslationDetector == .v4s)
        #expect(model.pending.isEmpty)
        #expect(harness.transport.requests.isEmpty)
        let set: [ModelArtifactID] = [.v4s, .cpt2, .jmtFast1, .hayaiNano]
        #expect(model.topAction == .download(bytes: set.reduce(0) { $0 + TranslationSamples.size(of: $1) }))
    }

    @Test func aModelChosenWhileTheSetDownloadsJoinsTheDownload() async {
        let harness = TranslationStoreHarness()
        harness.hold(.highRes)
        harness.hold(.cpt2)
        let model = harness.makeModel()
        await model.load()
        model.performTopAction()
        await eventually("the detector and the reader are being fetched") {
            harness.isWaiting(.highRes) && harness.isWaiting(.cpt2)
        }

        await model.choose(.detector(.v4s))

        #expect(harness.settings.pageTranslationDetector == .v4s)
        harness.release(.cpt2)
        await eventually("the new set is ready") { model.setState == .ready }
        // The detector it replaced was not kept.
        #expect(harness.store.state(of: .highRes) == .missing)
        #expect(!harness.folderExists(of: .highRes))
    }

    @Test func choosingTheCurrentModelAgainGivesUpTheOneThatWaited() async throws {
        let harness = TranslationStoreHarness()
        let model = try await harness.loadedModel(holding: .narSmall)
        await model.choose(.reader(.narSmall))
        await eventually("the second reader is being fetched") { harness.isWaiting(.narSmall) }

        await model.choose(.reader(.cpt2))

        #expect(model.pending.isEmpty)
        #expect(harness.settings.pageTranslationReader == .cpt2)
        #expect(harness.store.state(of: .narSmall) == .missing)
        #expect(!harness.folderExists(of: .narSmall))
    }

    @Test func choosingAnotherMissingModelGivesUpTheFirst() async throws {
        let harness = TranslationStoreHarness()
        let model = try await harness.loadedModel(holding: .v4s, .yolo26s)
        await model.choose(.detector(.v4s))
        await eventually("the first detector is being fetched") { harness.isWaiting(.v4s) }

        await model.choose(.detector(.yolo26s))

        #expect(model.pending[.detector] == .detector(.yolo26s))
        #expect(harness.store.state(of: .v4s) == .missing)
        harness.release(.yolo26s)
        await eventually("the second detector is chosen") { harness.settings.pageTranslationDetector == .yolo26s }
    }

    @Test func aDownloadUnderWayWhenTheScreenOpensIsTakenAsThatChoice() async throws {
        let harness = TranslationStoreHarness()
        try await harness.installDefaultSet()
        harness.hold(.narSmall)
        // Asked for on a screen that has closed: the store goes on with it.
        harness.store.download([.narSmall])
        await eventually("the second reader is being fetched") { harness.isWaiting(.narSmall) }

        let model = harness.makeModel()
        await model.load()

        #expect(model.pending[.reader] == .reader(.narSmall))
        harness.release(.narSmall)
        await eventually("the second reader is chosen") { harness.settings.pageTranslationReader == .narSmall }
    }

    @Test func aChoiceTheSourcesCannotProvideIsListedAndCannotBeChosen() async {
        let harness = TranslationStoreHarness(privateStore: false)
        let model = harness.makeModel()
        await model.load()

        let cards = model.cards(for: .detector)
        #expect(cards.map(\.choice) == [.detector(.highRes), .detector(.yolo26s), .detector(.v4s)])
        let koharu = cards[0]
        #expect(koharu.availability == .notOffered)
        #expect(!koharu.canBeChosen)
        #expect(koharu.isPrivateOnly)
        // The public detector is missing only because there is no public store: its licence
        // is not the reason.
        #expect(cards[2].availability == .notOffered)
        #expect(!cards[2].isPrivateOnly)
        #expect(koharu.figureGroups.flatMap(\.figures) == PageTranslationMeasurements.figures(for: .highRes))

        await model.choose(.detector(.highRes))
        await model.choose(.detector(.yolo26s))

        #expect(harness.settings.pageTranslationDetector == .highRes)
        #expect(harness.transport.requests.isEmpty)
        // Without any source nothing can be had, and the screen says a source is needed.
        #expect(model.setState == .unavailable)
        #expect(model.topAction == nil)
    }

    @Test func defaultIsTheBestModelTheSourcesOffer() async throws {
        // Without a private store, only the public detector can be had once it is installed.
        let harness = TranslationStoreHarness(privateStore: false)
        try harness.copyIn([.v4s])
        let model = harness.makeModel()
        await model.load()
        await eventually("the copied detector is installed") { harness.store.state(of: .v4s) == .installed }

        let cards = model.cards(for: .detector)
        #expect(cards.filter(\.isDefault).map(\.choice) == [.detector(.v4s)])
        #expect(cards.filter(\.isSelected).map(\.choice) == [.detector(.v4s)])
        #expect(model.current(.detector) == .detector(.v4s))
    }

    // MARK: The four kinds

    @Test func everyKindListsTheChoicesOfTheCatalog() async {
        let harness = TranslationStoreHarness()
        let model = harness.makeModel()
        await model.load()

        #expect(model.cards(for: .reader).map(\.choice) == [.reader(.cpt2), .reader(.narSmall)])
        #expect(model.cards(for: .translator).map(\.choice) == [.translator(.jmtFast1)])
        // Off needs no model, so it is always there.
        #expect(model.cards(for: .repaint).map(\.choice) == [.repaint(.off), .repaint(.hayaiNano)])
        #expect(model.cards(for: .repaint).first?.availability == .noDownload)
        for role in ModelRole.allCases {
            let cards = model.cards(for: role)
            #expect(cards.filter(\.isSelected).count == 1)
            #expect(cards.filter(\.isDefault).count == 1)
            for card in cards {
                #expect(card.figureGroups == MeasuredFigureGroup.grouping(card.choice.figures))
            }
        }
        let needs = model.cards(for: .reader).first?.availability
        #expect(needs == .needs(bytes: TranslationSamples.size(of: .cpt2)))
    }

    @Test func eachKindChoosesItsOwnSetting() async throws {
        let harness = TranslationStoreHarness()
        try harness.copyIn([.yolo26s, .narSmall])
        try await harness.installDefaultSet()
        let model = harness.makeModel()
        await model.load()

        await model.choose(.detector(.yolo26s))
        await model.choose(.reader(.narSmall))
        await model.choose(.repaint(.off))
        await model.choose(.translator(.jmtFast1))

        #expect(harness.settings.pageTranslationModelSet == PageTranslationModelSet(detector: .yolo26s, reader: .narSmall))
        #expect(harness.settings.pageTranslationRepaint == .off)
        #expect(harness.store.requiredArtifacts == [.yolo26s, .narSmall, .jmtFast1])
    }

    @Test func figuresAreGroupedByWhatTheyWereMeasuredOn() {
        let detector = MeasuredFigureGroup.grouping(PageTranslationMeasurements.figures(for: TextDetectorChoice.rtmdet2))
        #expect(detector.map(\.basis) == [.pagesMac, .phone])
        #expect(detector.map(\.figures.count) == [2, 3])
        let translator = MeasuredFigureGroup.grouping(PageTranslationMeasurements.figures(for: TranslatorChoice.jmtFast1))
        #expect(translator.map(\.basis) == [.pagesMac, .phone])
        let off = MeasuredFigureGroup.grouping(PageTranslationMeasurements.figures(for: RepaintChoice.off))
        #expect(off.map(\.basis) == [.phone])
        #expect(off[0].figures.map(\.value) == [.notMeasured])

        // A basis that comes back starts a group of its own: the table's order stays.
        let mixed = [
            MeasuredFigure(kind: .memory, value: .megabytes(1), basis: .phone),
            MeasuredFigure(kind: .linesReadExactly, value: .tally(1, of: 2), basis: .pagesMac),
            MeasuredFigure(kind: .firstLoad, value: .seconds(1), basis: .phone)
        ]
        #expect(MeasuredFigureGroup.grouping(mixed).map(\.basis) == [.phone, .pagesMac, .phone])
        #expect(MeasuredFigureGroup.grouping([]).isEmpty)
    }

    // MARK: The top card

    @Test func thePairLineIsTheCurrentDetectorAndReader() async throws {
        let harness = TranslationStoreHarness()
        try harness.copyIn([.v4s])
        try await harness.installDefaultSet()
        let model = harness.makeModel()
        await model.load()
        #expect(model.pair == PageTranslationMeasurements.linesReadExactly(detector: .highRes, reader: .cpt2))
        #expect(model.pair.value == .tally(88, of: 130))

        await model.choose(.detector(.v4s))

        #expect(model.pair == PageTranslationMeasurements.linesReadExactly(detector: .v4s, reader: .cpt2))
    }

    // MARK: Drawn sound effects

    @Test func theSwitchForSoundEffectsIsTheSettingAndThePairLineFollowsIt() async throws {
        let harness = TranslationStoreHarness()
        try await harness.installDefaultSet()
        let model = harness.makeModel()
        await model.load()
        #expect(!model.translatesSoundEffects && model.soundEffectsCanBeTranslated)
        let before = harness.transport.requests.count

        model.translatesSoundEffects = true

        #expect(harness.settings.pageTranslationTranslatesSoundEffects)
        #expect(harness.store.resolvedModelSet?.key == "highres768.cpt2.jmt1.t1.sfx")
        #expect(model.pair == PageTranslationMeasurements.linesReadExactly(detector: .highRes, reader: .cpt2, withSoundEffects: true))
        #expect(model.pair != PageTranslationMeasurements.linesReadExactly(detector: .highRes, reader: .cpt2))
        // Nothing to download, nothing pending: it is no model.
        #expect(harness.transport.requests.count == before && model.pending.isEmpty && model.setState == .ready)

        model.translatesSoundEffects = false
        #expect(!harness.settings.pageTranslationTranslatesSoundEffects)
        #expect(model.pair == PageTranslationMeasurements.linesReadExactly(detector: .highRes, reader: .cpt2))
    }

    /// ogkalu v4-s has no sound-effect class: the switch changes nothing, and the screen
    /// disables it. What it was set to is kept for another detector.
    @Test func withADetectorWithoutSoundEffectsTheSwitchChangesNothing() async throws {
        let harness = TranslationStoreHarness()
        try harness.copyIn([.v4s])
        try await harness.installDefaultSet()
        let model = harness.makeModel()
        await model.load()
        model.translatesSoundEffects = true

        await model.choose(.detector(.v4s))

        #expect(!model.soundEffectsCanBeTranslated)
        #expect(model.translatesSoundEffects)
        #expect(model.pair == PageTranslationMeasurements.linesReadExactly(detector: .v4s, reader: .cpt2))
        #expect(harness.store.resolvedModelSet?.key == PageTranslationModelSet(detector: .v4s).key)

        await model.choose(.detector(.highRes))
        #expect(model.soundEffectsCanBeTranslated)
        #expect(harness.store.resolvedModelSet?.readsSoundEffects == true)
    }

    @Test func theTopCardDownloadsPausesAndResumesTheSet() async {
        let harness = TranslationStoreHarness()
        harness.hold(.jmtFast1)
        let model = harness.makeModel()
        await model.load()
        let total: Int64 = [ModelArtifactID.highRes, .cpt2, .jmtFast1, .hayaiNano]
            .reduce(0) { $0 + TranslationSamples.size(of: $1) }
        #expect(model.setState == .missing(bytes: total))
        #expect(model.topAction == .download(bytes: total))

        #expect(!model.canDeleteAll)
        model.performTopAction()
        await eventually("the translator is being fetched") { harness.isWaiting(.jmtFast1) }
        #expect(model.topAction == .pause)
        #expect(model.canDeleteAll)

        model.performTopAction()
        await eventually("the download is paused") { model.topAction == .resume }
        guard case .paused = model.setState else {
            Issue.record("Expected a paused set, got \(model.setState)")
            return
        }

        harness.release(.jmtFast1)
        model.performTopAction()
        await eventually("the set is ready") { model.setState == .ready }
        #expect(model.topAction == nil)
    }
}
