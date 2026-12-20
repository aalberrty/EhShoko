import EhModels
import Foundation
import Testing

@Suite struct PageTranslationSettingTests {
    @Test func defaultsAreTheDefaultModelsWithRepaintOn() {
        let setting = Setting()
        #expect(setting.pageTranslationDetector == .highRes)
        #expect(setting.pageTranslationReader == .cpt2)
        #expect(setting.pageTranslationTranslator == .jmtFast1)
        #expect(setting.pageTranslationRepaint == .hayaiNano)
        #expect(!setting.pageTranslationTranslatesSoundEffects)
        #expect(setting.pageTranslationSourceAddress.isEmpty)
    }
}
