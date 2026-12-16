import EhCore
@testable import EhFeatures
import EhModels
import Foundation
import Testing

/// The detector that is built on the device, in Settings: a choice for someone without a
/// private store, never the default, asked about before anything is downloaded.
@Suite struct PageTranslationSettingsBuiltTests {
    private let detector = PageTranslationChoice.detector(.k2xl)

    private func card(_ choice: PageTranslationChoice, in model: PageTranslationSettingsModel) throws -> PageTranslationChoiceCard {
        try #require(model.cards(for: choice.role).first { $0.choice == choice })
    }

    // MARK: The list

    @Test func itIsAChoiceAndNotTheDefault() async throws {
        let harness = TranslationStoreHarness.withBuiltDetector()
        try await harness.installPublicSet()
        let model = harness.makeModel()
        await model.load()

        let built = try card(detector, in: model)
        #expect(built.canBeChosen)
        #expect(built.isBuiltOnDevice)
        #expect(built.availability == .needs(bytes: BuiltDetectorSamples.downloadSize))
        #expect(!built.isDefault && !built.isSelected && !built.isPending)
        #expect(model.canChoose(detector))
        // The detector everyone may have stays the default and the one in use.
        let everyone = try card(.detector(.v4s), in: model)
        #expect(everyone.isDefault && everyone.isSelected && !everyone.isBuiltOnDevice)
        #expect(model.current(.detector) == .detector(.v4s))
        // A model with no plan is as it was: listed, and not to be had.
        let other = try card(.detector(.yolo26s), in: model)
        #expect(other.availability == .notOffered && !other.isBuiltOnDevice && !other.canBeChosen)
        #expect(model.setState == .ready)
    }

    /// With a private store nothing is different: it is the default, it comes from the
    /// store, and nobody is asked anything.
    @Test func withAPrivateStoreItIsTheDefaultAndNothingIsAsked() async throws {
        let harness = TranslationStoreHarness.withBuiltDetector(privateStore: true)
        try harness.copyIn([.v4s, .cpt2, .jmtFast1, .lamaManga])
        await harness.store.refresh()
        let model = harness.makeModel()
        await model.load()

        let built = try card(detector, in: model)
        #expect(built.isDefault && !built.isBuiltOnDevice)
        guard case .needs(let bytes) = built.availability else {
            Issue.record("\(built.availability)")
            return
        }
        #expect(bytes == BuiltDetectorSamples.artifact.downloadSize)
        #expect(model.credits.first { $0.id == .k2xl }?.buildNotice == nil)
    }

    // MARK: Choosing

    @Test func choosingItAsksFirstAndDownloadsNothing() async throws {
        let harness = TranslationStoreHarness.withBuiltDetector()
        try await harness.installPublicSet()
        let model = harness.makeModel()
        await model.load()
        let before = harness.transport.requests.count

        await model.choose(detector)

        #expect(model.builtOffer == BuiltModelOffer(
            choice: detector, bytes: BuiltDetectorSamples.downloadSize, authorsTerms: BuiltDetectorSamples.authorsTerms
        ))
        #expect(model.pending.isEmpty)
        #expect(harness.store.state(of: .k2xl) == .missing)
        #expect(harness.transport.requests.count == before)
        #expect(model.current(.detector) == .detector(.v4s))

        // Saying no leaves everything as it was.
        model.builtOffer = nil
        #expect(model.pending.isEmpty)
        #expect(harness.transport.requests.count == before)
    }

    @Test func sayingYesBuildsItAndUsesItOnceItIsInstalled() async throws {
        let harness = TranslationStoreHarness.withBuiltDetector()
        try await harness.installPublicSet()
        harness.transport.hold(BuiltDetectorSamples.sourceAddress)
        let model = harness.makeModel()
        await model.load()
        await model.choose(detector)
        let offer = try #require(model.builtOffer)

        await model.accept(offer)

        #expect(model.builtOffer == nil)
        #expect(model.pending[.detector] == detector)
        await eventually("the author's file is being fetched") {
            harness.transport.isWaiting(at: BuiltDetectorSamples.sourceAddress)
        }
        // The detector in use keeps working until the built one is installed.
        #expect(model.current(.detector) == .detector(.v4s))
        let waiting = try card(detector, in: model)
        #expect(waiting.isPending && waiting.isBuiltOnDevice)
        guard case .downloading(let progress) = waiting.availability else {
            Issue.record("\(waiting.availability)")
            return
        }
        #expect(progress.totalBytes == BuiltDetectorSamples.downloadSize)
        // Tapping it again while it is under way does not ask again.
        await model.choose(detector)
        #expect(model.builtOffer == nil)

        harness.transport.release(BuiltDetectorSamples.sourceAddress)
        await eventually("the built detector is in use") {
            model.current(.detector) == self.detector && model.pending.isEmpty
        }

        #expect(harness.store.state(of: .k2xl) == .installed)
        #expect(harness.store.isInstalledBuilt(.k2xl))
        let installed = try card(detector, in: model)
        #expect(installed.isSelected && installed.isBuiltOnDevice && installed.availability == .installed)
        // Installed, it still is not the default.
        #expect(!installed.isDefault)
        #expect(try card(.detector(.v4s), in: model).isDefault)
        // Nothing was asked of a private store, and no request carried a token.
        #expect(harness.transport.requests.allSatisfy { $0.host() != "private.example" })
    }

    /// With nothing installed a choice applies at once and joins the set's download. The
    /// built one does not: until it is installed, the set is the one without it.
    @Test func withNothingInstalledItStillWaitsForItsInstall() async throws {
        let harness = TranslationStoreHarness.withBuiltDetector()
        harness.transport.hold(BuiltDetectorSamples.sourceAddress)
        let model = harness.makeModel()
        await model.load()
        await model.choose(detector)
        let offer = try #require(model.builtOffer)

        await model.accept(offer)

        #expect(model.pending[.detector] == detector)
        #expect(model.current(.detector) == .detector(.v4s))
        #expect(!harness.store.requiredArtifacts.contains(.k2xl))
        harness.transport.release(BuiltDetectorSamples.sourceAddress)
        await eventually("the built detector is in use") { model.current(.detector) == self.detector }
        #expect(harness.store.requiredArtifacts.contains(.k2xl))
    }

    /// Choosing another detector while the built one downloads gives the download up.
    @Test func choosingAnotherGivesItsDownloadUp() async throws {
        let harness = TranslationStoreHarness.withBuiltDetector()
        try await harness.installPublicSet()
        harness.transport.hold(BuiltDetectorSamples.sourceAddress)
        let model = harness.makeModel()
        await model.load()
        await model.choose(detector)
        await model.accept(try #require(model.builtOffer))
        await eventually("the author's file is being fetched") {
            harness.transport.isWaiting(at: BuiltDetectorSamples.sourceAddress)
        }

        await model.choose(.detector(.v4s))

        #expect(model.pending.isEmpty)
        #expect(harness.store.state(of: .k2xl) == .missing)
        #expect(!harness.folderExists(of: .k2xl))
        #expect(try card(detector, in: model).availability == .needs(bytes: BuiltDetectorSamples.downloadSize))
    }

    // MARK: Models and licences

    @Test func modelsAndLicencesSaysItIsBuiltAndShowsTheNoticesOnceInstalled() async throws {
        let harness = TranslationStoreHarness.withBuiltDetector()
        try await harness.installPublicSet()
        let model = harness.makeModel()
        await model.load()

        var credit = try #require(model.credits.first { $0.id == .k2xl })
        #expect(credit.buildNotice == BuiltDetectorSamples.noticeName)
        #expect(!credit.hasBuildNoticeFiles && !credit.hasLicenceFile)
        #expect(model.credits.filter { $0.id != .k2xl }.allSatisfy { $0.buildNotice == nil && !$0.hasBuildNoticeFiles })
        // Nothing to show before the files are there.
        await model.showBuildNotices(of: .k2xl)
        #expect(model.licence == nil)

        await model.choose(detector)
        await model.accept(try #require(model.builtOffer))
        await eventually("the built detector is in use") { model.current(.detector) == self.detector }

        credit = try #require(model.credits.first { $0.id == .k2xl })
        #expect(credit.buildNotice == BuiltDetectorSamples.noticeName)
        #expect(credit.hasBuildNoticeFiles && credit.hasLicenceFile)
        await model.showBuildNotices(of: .k2xl)
        #expect(model.licence?.text == "A made-up notice.\n\nThe made-up software's licence.")
        #expect(model.licence?.name == "Detector A")
        // The model's own licence is another file.
        await model.showLicence(of: .k2xl)
        #expect(model.licence?.text == "The detector's licence.")
        // A model that was not built has no such notices.
        await model.showBuildNotices(of: .v4s)
        #expect(model.licence?.text == "The detector's licence.")
    }
}
