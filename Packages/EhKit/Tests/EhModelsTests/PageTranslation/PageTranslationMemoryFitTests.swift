import EhModels
import Testing

/// Which translators leave no room in memory for the repaint model, on which device.
@Suite struct PageTranslationMemoryFitTests {
    private static let phone: UInt64 = 5_911_085_056

    private func fit(without: Set<TranslatorChoice>, deviceMemory: UInt64) -> PageTranslationMemoryFit {
        PageTranslationMemoryFit(translatorsWithoutRepaint: without, measuredMemory: Self.phone, deviceMemory: deviceMemory)
    }

    @Test func aTranslatorThatDidNotFitOnThePhoneHasNoRepaintOnThatPhone() {
        let fit = fit(without: [.galTransl4B], deviceMemory: Self.phone)
        #expect(!fit.allowsRepaint(with: .galTransl4B))
        #expect(fit.allowsRepaint(with: .jmtFast1))
        #expect(fit.allowsRepaint(with: .sakura1_5B))
    }

    @Test func aDeviceWithLessMemoryThanThePhoneFollowsThePhone() {
        let fit = fit(without: [.galTransl4B, .qwen35_4B], deviceMemory: 3_900_000_000)
        #expect(!fit.allowsRepaint(with: .galTransl4B))
        #expect(!fit.allowsRepaint(with: .qwen35_4B))
        #expect(fit.allowsRepaint(with: .hyMT2))
    }

    /// The measurement says nothing about a device with more memory than the phone it was
    /// made on, so the choices are left alone there.
    @Test func aDeviceWithMoreMemoryThanThePhoneIsLeftAlone() {
        let fit = fit(without: [.galTransl4B], deviceMemory: 7_600_000_000)
        #expect(fit.allowsRepaint(with: .galTransl4B))
    }

    /// The same phone reports a little more or less memory under another system version.
    @Test func aPhoneOfTheSameSizeThatReportsALittleMoreFollowsThePhone() {
        let fit = fit(without: [.galTransl4B], deviceMemory: Self.phone + 40_000_000)
        #expect(!fit.allowsRepaint(with: .galTransl4B))
        let larger = self.fit(without: [.galTransl4B], deviceMemory: Self.phone + PageTranslationMemoryFit.sameSizeMargin + 1)
        #expect(larger.allowsRepaint(with: .galTransl4B))
    }

    /// No sum of the two can overflow, whatever a test or a sample state passes.
    @Test func theLargestValuesAreCompared() {
        let none = PageTranslationMemoryFit(translatorsWithoutRepaint: [.hyMT2], measuredMemory: .max, deviceMemory: 0)
        #expect(!none.allowsRepaint(with: .hyMT2))
        let all = PageTranslationMemoryFit(translatorsWithoutRepaint: [.hyMT2], measuredMemory: 0, deviceMemory: .max)
        #expect(all.allowsRepaint(with: .hyMT2))
    }

    @Test func withNothingMeasuredEveryTranslatorKeepsItsRepaint() {
        let fit = fit(without: [], deviceMemory: 1)
        for translator in TranslatorChoice.allCases {
            #expect(fit.allowsRepaint(with: translator))
        }
    }

    /// The app's rule is the measurements' list, on the phone they were made on.
    @Test func theMeasuredRuleIsTheMeasurementsList() {
        let fit = PageTranslationMemoryFit.measured(deviceMemory: PageTranslationMeasurements.phoneMemory)
        #expect(fit.translatorsWithoutRepaint == PageTranslationMeasurements.translatorsWithoutRepaint)
        #expect(fit.measuredMemory == PageTranslationMeasurements.phoneMemory)
        for translator in TranslatorChoice.allCases {
            let isListed = PageTranslationMeasurements.translatorsWithoutRepaint.contains(translator)
            #expect(fit.allowsRepaint(with: translator) == !isListed)
        }
        // The default translator runs on Core ML beside the repaint model: 446 to 458 MB.
        #expect(fit.allowsRepaint(with: .jmtFast1))
    }
}
