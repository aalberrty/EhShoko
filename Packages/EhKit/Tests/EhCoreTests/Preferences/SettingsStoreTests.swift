@testable import EhCore
import EhModels
import Foundation
import Testing

@MainActor @Suite struct SettingsStoreTests {
    @Test func emptyDefaultsLoadSettingDefaults() {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        #expect(store.setting == Setting())
        #expect(storage.storedSettingKeys.isEmpty)
    }

    @Test func everyPropertyPersistsAndReloads() {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        store.apply(.nonDefault)
        #expect(store.setting == .nonDefault)
        #expect(storage.storedSettingKeys == Set(SettingKey.allCases).subtracting(SettingKey.singleValued))
        #expect(SettingsStore(storage: storage).setting == .nonDefault)
    }

    @Test(arguments: SettingKey.allCases.filter { !SettingKey.singleValued.contains($0) })
    func eachPropertyWritesOnlyItsOwnKey(key: SettingKey) throws {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        var expectedKeys: Set = [key]
        if [.translatesTags, .showsTagsSearchSuggestion, .showsImagesInTags].contains(key) {
            // These only stick while the tags extension is on (see the coupling rules).
            store.enablesTagsExtension = true
            expectedKeys.insert(.enablesTagsExtension)
        }
        let field = try #require(SettingField.all.first { $0.key == key })
        let nonDefault = PreferenceStorage.ephemeral()
        SettingsStore(storage: nonDefault).apply(.nonDefault)
        var setting = store.setting
        field.load(nonDefault, &setting)
        store.apply(setting)

        #expect(storage.storedSettingKeys == expectedKeys)
        #expect(changedFields(of: store.setting) == Set(expectedKeys.map(\.rawValue)))
        #expect(SettingsStore(storage: storage).setting == store.setting)
    }

    /// The names of the fields that differ from the defaults.
    private func changedFields(of setting: Setting) -> Set<String> {
        let fields = zip(Mirror(reflecting: setting).children, Mirror(reflecting: Setting()).children)
        return Set(fields.filter { "\($0.value)" != "\($1.value)" }.compactMap(\.0.label))
    }

    @Test func everyKeyHasItsField() {
        #expect(SettingField.all.map(\.key) == SettingKey.allCases)
    }

    @Test func assigningTheSameValueWritesNothing() {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        store.apply(Setting())
        store.prefetchLimit = 10
        #expect(storage.storedSettingKeys.isEmpty)
    }

    @Test func keySchemeAndPropertyListRepresentations() {
        let storage = PreferenceStorage.ephemeral()
        SettingsStore(storage: storage).apply(.nonDefault)
        let defaults = storage.defaults
        #expect(defaults.string(forKey: "galleryHost") == "ExHentai")
        #expect(defaults.object(forKey: "settings.autoLockPolicy") as? Int == 300)
        #expect(defaults.object(forKey: "settings.readingDirection") as? Int == 1)
        #expect(defaults.object(forKey: "settings.showsTagsInList") as? Bool == true)
        #expect(defaults.object(forKey: "settings.backgroundBlurRadius") as? Double == 30)
        #expect(defaults.object(forKey: "settings.accentColor") as? [Double] == [0.1, 0.25, 0.3])
    }

    @Test func invalidStoredValuesFallBackToDefaults() {
        let storage = PreferenceStorage.ephemeral()
        storage.defaults.set("Nope", forKey: "galleryHost")
        storage.defaults.set("ten", forKey: "settings.prefetchLimit")
        storage.defaults.set(42, forKey: "settings.readingDirection")
        storage.defaults.set([0.5], forKey: "settings.accentColor")
        storage.defaults.set(7, forKey: "settings.listTagsNumberMaximum")
        let store = SettingsStore(storage: storage)
        #expect(store.galleryHost == .ehentai)
        #expect(store.prefetchLimit == 10)
        #expect(store.readingDirection == .vertical)
        #expect(store.accentColor == .systemBlue)
        #expect(store.listTagsNumberMaximum == 7)
    }

    @Test(arguments: 1...4)
    func aRemovedAppIconReadsAsTheDefault(rawValue: Int) {
        let storage = PreferenceStorage.ephemeral()
        storage.defaults.set(rawValue, forKey: "settings.appIconType")
        #expect(SettingsStore(storage: storage).appIconType == .default)
    }

    /// Installs from before the list display mode went still hold its value; it is skipped,
    /// and the settings around it read as stored.
    @Test func aRemovedSettingsStoredValueIsSkipped() {
        let storage = PreferenceStorage.ephemeral()
        storage.defaults.set(1, forKey: "settings.listDisplayMode")
        storage.defaults.set(2, forKey: "settings.preferredColorScheme")
        var expected = Setting()
        expected.preferredColorScheme = .dark
        let store = SettingsStore(storage: storage)
        #expect(store.setting == expected)
        #expect(storage.storedSettingKeys == [.preferredColorScheme])
    }

    // MARK: Gallery host

    @Test func hostProviderReadsWhatTheStoreWrote() {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        let provider = store.galleryHostProvider
        #expect(provider.current == .ehentai)
        store.galleryHost = .exhentai
        #expect(provider.current == .exhentai)
        #expect(GalleryHostProvider(defaults: storage.defaults).currentHost() == .exhentai)
        store.galleryHost = .ehentai
        #expect(provider.current == .ehentai)
    }

    @Test func readsTheHostTheLegacyAppMirrored() {
        let storage = PreferenceStorage.ephemeral()
        storage.defaults.set("ExHentai", forKey: "galleryHost")
        #expect(SettingsStore(storage: storage).galleryHost == .exhentai)
    }

    @Test func providerReadsFromAnotherThread() async {
        let storage = PreferenceStorage.ephemeral()
        let store = SettingsStore(storage: storage)
        store.galleryHost = .exhentai
        let provider = store.galleryHostProvider
        let host = await Task.detached { provider.current }.value
        #expect(host == .exhentai)
    }

    // MARK: Snapshot and apply

    @Test func applyAndSnapshotRoundTrip() {
        let store = SettingsStore(storage: .ephemeral())
        store.apply(.nonDefault)
        #expect(store.setting == .nonDefault)
        store.apply(Setting())
        #expect(store.setting == Setting())
    }

    // MARK: Observation

    @Test func observationFiresForTheChangedPropertyOnly() {
        let store = SettingsStore(storage: .ephemeral())
        #expect(!changeIsObserved(reading: { _ = store.showsTagsInList }, after: { store.translatesTags = true }))
        #expect(!changeIsObserved(reading: { _ = store.showsTagsInList }, after: { store.prefetchLimit = 18 }))
        #expect(changeIsObserved(reading: { _ = store.showsTagsInList }, after: { store.showsTagsInList = true }))
        #expect(changeIsObserved(reading: { _ = store.accentColor }, after: {
            store.accentColor = RGBColor(red: 1, green: 0, blue: 0)
        }))
    }

    @Test func aRuleThatChangesNothingDoesNotNotify() {
        let store = SettingsStore(storage: .ephemeral())
        // The extension is already off, so turning it "off" again leaves dependents untouched.
        #expect(!changeIsObserved(reading: { _ = store.translatesTags }, after: {
            store.enablesTagsExtension = false
        }))
    }
}
