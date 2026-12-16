import EhModels
import Foundation
import Testing

@Suite struct PageTranslationSettingTests {
    @Test func defaultsAreTheDefaultModelsWithRepaintOn() {
        let setting = Setting()
        #expect(setting.pageTranslationDetector == .k2xl)
        #expect(setting.pageTranslationReader == .cpt2)
        #expect(setting.pageTranslationTranslator == .jmtFast1)
        #expect(setting.pageTranslationRepaint == .lamaManga)
        #expect(!setting.pageTranslationTranslatesSoundEffects)
        #expect(setting.pageTranslationSourceAddress.isEmpty)
    }
}
