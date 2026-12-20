import EhModels
@testable import EhPageTranslation
import Foundation
import Testing
@testable import EhCore

/// The chip table, the three checks with their limits, and what the check waits for.
@Suite struct PageTranslationDeviceCheckTests {
    // MARK: The chip table

    @Test func theTableListsTheTwentyFourDevicesOfTheA12GenerationAndOlder() {
        let table = PageTranslationDeviceChip.turnedDown
        #expect(table.count == 24)
        let iPhones = ["iPhone11,2", "iPhone11,4", "iPhone11,6", "iPhone11,8"]
        #expect(iPhones.allSatisfy { table[$0] == "A12" })
        #expect(["iPad7,11", "iPad7,12"].allSatisfy { table[$0] == "A10" })
        #expect(["iPad11,1", "iPad11,2", "iPad11,3", "iPad11,4", "iPad11,6", "iPad11,7"].allSatisfy { table[$0] == "A12" })
        #expect((1...8).allSatisfy { table["iPad8,\($0)"] == "A12X" })
        #expect((9...12).allSatisfy { table["iPad8,\($0)"] == "A12Z" })
    }

    /// Every other identifier goes on to the check: newer devices, and ones not made yet.
    @Test(arguments: [
        "iPhone12,1", "iPhone15,3", "iPhone17,1", "iPhone99,9", "iPad13,8", "iPad11,8", "iPad8,13", "iPad7,13",
        "arm64", "",
    ])
    func everyOtherDeviceGoesOnToTheCheck(identifier: String) {
        #expect(PageTranslationDeviceChip.turnedDownChip(modelIdentifier: identifier) == nil)
    }

    @Test func theSimulatorNamesTheDeviceItSimulates() {
        let simulated = PageTranslationDeviceChip.currentModelIdentifier(environment: ["SIMULATOR_MODEL_IDENTIFIER": "iPad8,7"])
        #expect(simulated == "iPad8,7")
        #expect(!PageTranslationDeviceChip.currentModelIdentifier(environment: [:]).isEmpty)
    }

    // MARK: Right

    @Test func aPerfectPageFastAndSmallPasses() {
        #expect(PageTranslationDeviceCheckRecord.failures(of: .sample(), reference: 1.0).isEmpty)
    }

    @Test func eachMissOfTheGradeIsAFailureOfItsOwn() {
        let grade = CheckPageGrade(total: 6, found: 5, read: 4, translated: 3, inPlace: 2, strayPatches: 1)
        let failures = PageTranslationDeviceCheckRecord.failures(of: .sample(grade: grade), reference: nil)
        #expect(failures == [
            .missedBalloons(found: 5, of: 6), .misread(read: 4, of: 6), .untranslated(translated: 3, of: 6),
            .misplaced(inPlace: 2, of: 6),
        ])
    }

    // MARK: Fast enough

    @Test func aRunAtThreeTimesTheReferencePasses() {
        let factor = Double(PageTranslationDeviceCheckLimits.speedFactor)
        #expect(PageTranslationDeviceCheckLimits.speedFactor == 3)
        #expect(PageTranslationDeviceCheckRecord.failures(of: .sample(seconds: 2 * factor), reference: 2).isEmpty)
    }

    @Test func aRunSlowerThanThreeTimesTheReferenceFails() {
        let failures = PageTranslationDeviceCheckRecord.failures(of: .sample(seconds: 6.1), reference: 2)
        #expect(failures == [.tooSlow(seconds: 6.1, reference: 2, factor: 3)])
    }

    /// While a stage of the set was not measured on the iPhone there is no reference, and the
    /// speed is not judged: nothing is guessed.
    @Test func withoutAReferenceTheSpeedIsNotJudged() {
        #expect(PageTranslationDeviceCheckRecord.failures(of: .sample(seconds: 600), reference: nil).isEmpty)
    }

    /// The sittings against the reference the measured rows make: the phone's timed runs of
    /// ogkalu v4-s with the default reader and translator, with lama_large_512px and without a
    /// repaint model, pass, and the A12X iPad's run of the same set does not. The default set's
    /// timed runs in MT39's app sitting pass too, with Hayai OCR as the reader as well.
    @Test func theSittingsTimedRunsAgainstTheReference() throws {
        func failures(_ seconds: Double, _ modelSet: PageTranslationModelSet, _ repaint: RepaintChoice) -> [PageTranslationCheckFailure] {
            let reference = PageTranslationMeasurements.checkPageReference(for: modelSet, repaint: repaint)
            return PageTranslationDeviceCheckRecord.failures(of: .sample(seconds: seconds), reference: reference)
        }
        let measuredSet = PageTranslationModelSet(detector: .v4s)
        let reference = try #require(PageTranslationMeasurements.checkPageReference(for: measuredSet, repaint: .lamaManga))
        #expect(abs(reference - 0.905) < 0.000_001)
        for seconds in [0.917, 0.909, 0.909] { #expect(failures(seconds, measuredSet, .lamaManga).isEmpty) }
        for seconds in [0.386, 0.393, 0.399] { #expect(failures(seconds, measuredSet, .off).isEmpty) }
        #expect(failures(14.42, measuredSet, .lamaManga).contains { if case .tooSlow = $0 { true } else { false } })
        let defaultReference = try #require(PageTranslationMeasurements.checkPageReference(for: .default, repaint: .default))
        #expect(abs(defaultReference - 0.797) < 0.000_001)
        for seconds in [0.88, 0.79, 0.78, 0.78] { #expect(failures(seconds, .default, .default).isEmpty) }
        #expect(failures(2.4, .default, .default).contains { if case .tooSlow = $0 { true } else { false } })
        let hayaiSet = PageTranslationModelSet(reader: .hayai)
        let hayaiReference = try #require(PageTranslationMeasurements.checkPageReference(for: hayaiSet, repaint: .default))
        #expect(abs(hayaiReference - 2.526) < 0.000_001)
        for seconds in [2.76, 2.60, 2.45] { #expect(failures(seconds, hayaiSet, .default).isEmpty) }
        // A stage that was not measured leaves its sets unjudged.
        let yolo = PageTranslationModelSet(detector: .yolo26s)
        #expect(PageTranslationMeasurements.checkPageReference(for: yolo, repaint: .off) == nil)
        #expect(PageTranslationMeasurements.checkPageReference(for: PageTranslationModelSet(reader: .narSmall), repaint: .default) == nil)
        #expect(PageTranslationMeasurements.checkPageReference(for: measuredSet, repaint: .bigLama) == nil)
        #expect(failures(600, yolo, .default).isEmpty)
    }

    // MARK: Fits

    @Test func theMemoryLimitIsTheBudgetOfReadingWithTheRepaintModel() {
        #expect(PageTranslationDeviceCheckLimits.memory == 480 * 1_048_576)
        let atLimit = PageTranslationDeviceCheckLimits.memory
        #expect(PageTranslationDeviceCheckRecord.failures(of: .sample(memory: atLimit), reference: nil).isEmpty)
        let failures = PageTranslationDeviceCheckRecord.failures(of: .sample(memory: atLimit + 1), reference: nil)
        #expect(failures == [.tooMuchMemory(bytes: atLimit + 1, limit: atLimit)])
    }

    // MARK: Waiting

    @Test func theCheckWaitsForCoolLowPowerOffAndTheForeground() {
        func wait(_ heat: PageTranslationHeat, lowPower: Bool = false, foreground: Bool = true) -> PageTranslationCheckWait? {
            PageTranslationCheckConditions(heat: heat, isLowPowerModeEnabled: lowPower, isInForeground: foreground).wait
        }
        #expect(wait(.nominal) == nil)
        #expect(wait(.fair) == nil)
        #expect(wait(.serious) == .heat)
        #expect(wait(.critical) == .heat)
        #expect(wait(.nominal, lowPower: true) == .lowPower)
        #expect(wait(.nominal, foreground: false) == .background)
    }

    // MARK: After a run

    @Test func aRunOverTheMemoryLimitIsRunAgainOnce() {
        var attempts = DeviceCheckAttempts(reference: nil)
        let over = PageTranslationCheckMeasurement.sample(memory: Int64(500) * 1_048_576)
        #expect(attempts.next(after: .measured(over), wait: nil) == .runAgain)
        let failure = PageTranslationCheckFailure.tooMuchMemory(bytes: Int64(500) * 1_048_576, limit: PageTranslationDeviceCheckLimits.memory)
        #expect(attempts.next(after: .measured(over), wait: nil) == .record(over, [failure]))

        var passing = DeviceCheckAttempts(reference: nil)
        #expect(passing.next(after: .measured(over), wait: nil) == .runAgain)
        #expect(passing.next(after: .measured(.passing), wait: nil) == .record(.passing, []))
    }

    /// Only heat is counted: the background and Low Power Mode end when the user acts.
    @Test func theThirdRunCutShortByHeatEndsTheCheck() {
        var attempts = DeviceCheckAttempts(reference: nil)
        for _ in 0..<10 {
            #expect(attempts.next(after: .interrupted, wait: .background) == .runAgain)
            #expect(attempts.next(after: .interrupted, wait: .lowPower) == .runAgain)
        }
        #expect(attempts.next(after: .interrupted, wait: .heat) == .runAgain)
        // A run that was measured and ended hot counts the same.
        #expect(attempts.next(after: .measured(.passing), wait: .heat) == .runAgain)
        #expect(attempts.next(after: .interrupted, wait: .heat) == .record(nil, [.interrupted]))
        #expect(attempts.hotRuns == DeviceCheckAttempts.hotRunLimit)
    }

    @Test func modelsThatDidNotRunEndTheCheck() {
        struct Failed: Error {}
        var attempts = DeviceCheckAttempts(reference: 1)
        #expect(attempts.next(after: .failed(Failed()), wait: nil) == .record(nil, [.modelsFailed]))
    }

    // MARK: The record

    /// The system is named by values meant for code: its version's numbers and its build, not
    /// the localized version string.
    @Test func theInstallNamesTheSystemsVersionAndBuild() throws {
        let build = try #require(PageTranslationInstall.systemBuild)
        #expect(build.wholeMatch(of: /[0-9A-Za-z]+/) != nil)
        #expect(PageTranslationInstall.systemVersion.wholeMatch(of: /\d+\.\d+\.\d+ \([0-9A-Za-z]+\)/) != nil)
        #expect(PageTranslationInstall.current.system == PageTranslationInstall.systemVersion)
    }

    @Test func aRecordHoldsForItsInstallModelsAndRepaintOnly() throws {
        let install = PageTranslationInstall(app: "1.0 (1)", folder: "F", system: "S")
        let record = PageTranslationDeviceCheckRecord(
            install: install, modelSetKey: "k", repaint: .hayaiNano, date: .now, measurement: .passing,
            reference: nil, failures: []
        )
        #expect(record.holds(for: install, modelSetKey: "k", repaint: .hayaiNano))
        #expect(!record.holds(for: install, modelSetKey: "other", repaint: .hayaiNano))
        #expect(!record.holds(for: install, modelSetKey: "k", repaint: .off))
        var other = install
        other.system = "S2"
        #expect(!record.holds(for: other, modelSetKey: "k", repaint: .hayaiNano))
        let decoded = try JSONDecoder().decode(
            PageTranslationDeviceCheckRecord.self, from: JSONEncoder().encode(record)
        )
        #expect(decoded == record)
    }

    // MARK: The memory readings

    @Test func theSamplerReadsTheFootprintAndItsPeak() throws {
        let sampler = ProcessFootprintSampler(interval: .milliseconds(5))
        let bytes = 64 * 1_048_576
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: bytes, alignment: 16)
        defer { buffer.deallocate() }
        buffer.initializeMemory(as: UInt8.self, repeating: 1)
        Thread.sleep(forTimeInterval: 0.05)
        let summary = sampler.stop()
        #expect(summary.start > 0)
        #expect(summary.peak - summary.start >= Int64(bytes) / 2)
        #expect(summary.longestGap < PageTranslationDeviceCheckEnvironment.suspensionGap)
    }
}
