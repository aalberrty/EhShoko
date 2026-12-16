@testable import EhCore
import EhModels
import Foundation
import Testing

@MainActor @Suite struct SettingsStorePageTranslationTests {
    @Test func defaultsWriteNothing() {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        #expect(store.pageTranslationModelSet == .default)
        #expect(store.pageTranslationRepaint == .lamaManga)
        #expect(!store.pageTranslationTranslatesSoundEffects)
        #expect(store.pageTranslationSourceAddress.isEmpty)
        #expect(storage.storedSettingKeys.isEmpty)
    }

    @Test func theSwitchForSoundEffectsIsStoredAndJoinsTheModelSet() {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        store.pageTranslationTranslatesSoundEffects = true
        #expect(storage.defaults.object(forKey: "settings.pageTranslationTranslatesSoundEffects") as? Bool == true)
        #expect(store.pageTranslationModelSet == PageTranslationModelSet(translatesSoundEffects: true))
        let reloaded = SettingsStore(storage: storage)
        #expect(reloaded.pageTranslationTranslatesSoundEffects)
        #expect(reloaded.pageTranslationModelSet.key == "k2xl768.cpt2.jmt1.t1.sfx")
    }

    @Test func storedRepresentations() {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        store.pageTranslationDetector = .yolo26s
        store.pageTranslationReader = .narSmall
        store.pageTranslationRepaint = .off
        store.pageTranslationSourceAddress = "https://models.example"
        let defaults = storage.defaults
        #expect(defaults.string(forKey: "settings.pageTranslationDetector") == "yolo26s")
        #expect(defaults.string(forKey: "settings.pageTranslationReader") == "narSmall")
        #expect(defaults.string(forKey: "settings.pageTranslationRepaint") == "off")
        #expect(defaults.string(forKey: "settings.pageTranslationSourceAddress") == "https://models.example")
        let reloaded = SettingsStore(storage: storage)
        #expect(reloaded.pageTranslationModelSet == PageTranslationModelSet(detector: .yolo26s, reader: .narSmall))
        #expect(reloaded.pageTranslationRepaint == .off)
    }

    @Test func unknownStoredChoicesFallBackToDefaults() {
        let storage = PreferenceStorage.ephemeral()
        storage.defaults.set("someFutureDetector", forKey: "settings.pageTranslationDetector")
        storage.defaults.set("mangaOCRARExperimental", forKey: "settings.pageTranslationReader")
        storage.defaults.set("translateGemma4B", forKey: "settings.pageTranslationTranslator")
        storage.defaults.set(true, forKey: "settings.pageTranslationRepaint")
        storage.defaults.set(42, forKey: "settings.pageTranslationSourceAddress")
        let store = SettingsStore(storage: storage)
        #expect(store.pageTranslationModelSet == .default)
        #expect(store.pageTranslationRepaint == .lamaManga)
        #expect(store.pageTranslationSourceAddress.isEmpty)
    }

    /// The language models the app once offered: a translator or a pending one an earlier
    /// version stored reads as the one translator, and the pending one as none.
    @Test(arguments: ["galTransl4B", "sakura1_5B", "hyMT2", "qwen35_4B"])
    func aRemovedTranslatorReadsAsTheDefault(stored: String) {
        let storage = PreferenceStorage.ephemeral()
        storage.defaults.set(stored, forKey: "settings.pageTranslationTranslator")
        storage.defaults.set(stored, forKey: "settings.pageTranslationPendingTranslator")
        let store = SettingsStore(storage: storage)
        #expect(store.pageTranslationTranslator == .jmtFast1)
        #expect(store.pageTranslationModelSet == .default)
        #expect(store.pageTranslationPendingTranslator == nil)
    }

    @Test func pendingChoicesAreStoredAndRemoved() {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        store.pageTranslationPendingDetector = .v4s
        store.pageTranslationPendingTranslator = .jmtFast1
        #expect(storage.defaults.string(forKey: "settings.pageTranslationPendingDetector") == "v4s")
        #expect(storage.defaults.string(forKey: "settings.pageTranslationPendingTranslator") == "jmtFast1")
        let reloaded = SettingsStore(storage: storage)
        #expect(reloaded.pageTranslationPendingDetector == .v4s)
        #expect(reloaded.pageTranslationPendingReader == nil)
        #expect(reloaded.pageTranslationPendingTranslator == .jmtFast1)
        reloaded.pageTranslationPendingDetector = nil
        #expect(!storage.contains(.pageTranslationPendingDetector))
        #expect(SettingsStore(storage: storage).pageTranslationPendingDetector == nil)
    }

    @Test func anUnknownPendingChoiceIsDropped() {
        let storage = PreferenceStorage.ephemeral()
        storage.defaults.set("someFutureTranslator", forKey: "settings.pageTranslationPendingTranslator")
        #expect(SettingsStore(storage: storage).pageTranslationPendingTranslator == nil)
    }

    @Test func modelSetObservesOnlyTheModelSettings() {
        let store = SettingsStore(storage: .ephemeral())
        let read = { _ = store.pageTranslationModelSet }
        #expect(changeIsObserved(reading: read, after: { store.pageTranslationDetector = .rtmdet2 }))
        #expect(changeIsObserved(reading: read, after: { store.pageTranslationReader = .narSmall }))
        #expect(changeIsObserved(reading: read, after: { store.pageTranslationTranslatesSoundEffects = true }))
        #expect(!changeIsObserved(reading: read, after: { store.pageTranslationRepaint = .bigLama }))
        #expect(!changeIsObserved(reading: read, after: { store.pageTranslationSourceAddress = "x" }))
    }
}
