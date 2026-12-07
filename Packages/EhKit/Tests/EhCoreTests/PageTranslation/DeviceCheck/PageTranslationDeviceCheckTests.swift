import EhModels
import EhPageTranslation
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

    // MARK: Fits

    @Test func theMemoryLimitIsTheBudgetOfReadingWithTheRepaintModel() {
        #expect(PageTranslationDeviceCheckLimits.memory == 480 * 1_048_576)
        let atLimit = PageTranslationDeviceCheckLimits.memory
        #expect(PageTranslationDeviceCheckRecord.failures(of: .sample(memory: atLimit), reference: nil).isEmpty)
        let failures = PageTranslationDeviceCheckRecord.failures(of: .sample(memory: atLimit + 1), reference: nil)
        #expect(failures == [.tooMuchMemory(bytes: atLimit + 1, limit: atLimit)])
    }

    /// No budget covers a language model's memory (README section 12 measures it, nothing more).
    @Test func aLanguageModelsMemoryIsNotJudged() {
        let measurement = PageTranslationCheckMeasurement.sample(memory: 2_000 * 1_048_576, languageModel: true)
        #expect(PageTranslationDeviceCheckRecord.failures(of: measurement, reference: nil).isEmpty)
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

    // MARK: The record

    @Test func aRecordHoldsForItsInstallModelsAndRepaintOnly() throws {
        let install = PageTranslationInstall(app: "1.0 (1)", folder: "F", system: "S")
        let record = PageTranslationDeviceCheckRecord(
            install: install, modelSetKey: "k", repaint: .lamaManga, date: .now, measurement: .passing,
            reference: nil, failures: []
        )
        #expect(record.holds(for: install, modelSetKey: "k", repaint: .lamaManga))
        #expect(!record.holds(for: install, modelSetKey: "other", repaint: .lamaManga))
        #expect(!record.holds(for: install, modelSetKey: "k", repaint: .off))
        var other = install
        other.system = "S2"
        #expect(!record.holds(for: other, modelSetKey: "k", repaint: .lamaManga))
        let decoded = try JSONDecoder().decode(
            PageTranslationDeviceCheckRecord.self, from: JSONEncoder().encode(record)
        )
        #expect(decoded == record)
    }

    @Test func theRefusalsFirstFailureIsWhatTheNoteNames() {
        #expect(PageTranslationDeviceRefusal.chip("A12X").firstFailure == nil)
        #expect(PageTranslationDeviceRefusal.check([.interrupted, .modelsFailed]).firstFailure == .interrupted)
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
