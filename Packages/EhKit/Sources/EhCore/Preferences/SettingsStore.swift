import EhModels
import Foundation
import Observation

/// The app's own preferences: every field of `Setting`, each observed on its own.
///
/// A view that reads `settings.showsTagsInList` re-renders only when that field changes, and a
/// change writes only that field's `UserDefaults` key (see `SettingField`). The rules that tie
/// settings together run on every change (see `Setting.enforceRules(after:)`), so no view can
/// break them. Create one per process and share it through `\.settings`.
@MainActor @dynamicMemberLookup
public final class SettingsStore: Observable {
    let storage: PreferenceStorage
    /// Every setting as one value. Reading it observes nothing; views read the single fields.
    public private(set) var setting: Setting
    fileprivate let registrar = ObservationRegistrar()

    /// Loads every setting from `defaults`; a missing or invalid key falls back to `Setting()`.
    ///
    /// `nonisolated` so a `DependencyKey` can create the store from any context.
    public nonisolated convenience init(defaults: UserDefaults) {
        self.init(storage: PreferenceStorage(defaults))
    }

    nonisolated init(storage: PreferenceStorage) {
        self.storage = storage
        var setting = Setting()
        for field in SettingField.all { field.load(storage, &setting) }
        self.setting = setting.enforcingRules()
    }

    public subscript<Value: Equatable>(dynamicMember field: WritableKeyPath<Setting, Value>) -> Value {
        get {
            registrar.access(self, keyPath: \.[dynamicMember: field])
            return setting[keyPath: field]
        }
        set {
            update { setting in
                setting[keyPath: field] = newValue
                setting.enforceRules(after: field)
            }
        }
    }

    /// Replaces every setting with `setting`, after making it satisfy the rules.
    public func apply(_ setting: Setting) {
        update { $0 = setting.enforcingRules() }
    }

    /// The detector, reader and translator the settings choose, and the switch for sound
    /// effects. Reading it observes those four.
    public var pageTranslationModelSet: PageTranslationModelSet {
        PageTranslationModelSet(
            detector: self.pageTranslationDetector, reader: self.pageTranslationReader,
            translator: self.pageTranslationTranslator,
            translatesSoundEffects: self.pageTranslationTranslatesSoundEffects
        )
    }

    /// Reads the site in use off the main actor from the same defaults this store writes.
    public nonisolated var galleryHostProvider: GalleryHostProvider {
        GalleryHostProvider(storage: storage)
    }

    /// Notifies the readers of the fields that really differ after `change`, and stores those.
    func update(_ change: (inout Setting) -> Void) {
        let old = setting
        var new = old
        change(&new)
        let fields = SettingField.all.filter { $0.differs(old, new) }
        for field in fields { field.willChange(self) }
        setting = new
        for field in fields {
            field.didChange(self)
            field.store(new, storage)
        }
    }
}

/// One field of `Setting`: where it is stored, and what the store does with it without knowing
/// its type.
struct SettingField: Sendable {
    let key: SettingKey
    let load: @Sendable (PreferenceStorage, inout Setting) -> Void
    let store: @Sendable (Setting, PreferenceStorage) -> Void
    let differs: @Sendable (Setting, Setting) -> Bool
    let willChange: @MainActor (SettingsStore) -> Void
    let didChange: @MainActor (SettingsStore) -> Void

    init<Value: PreferenceValue>(_ key: SettingKey, _ field: WritableKeyPath<Setting, Value> & Sendable) {
        self.key = key
        load = { storage, setting in
            setting[keyPath: field] = storage.value(key, fallback: setting[keyPath: field])
        }
        store = { setting, storage in storage.set(setting[keyPath: field], for: key) }
        differs = { $0[keyPath: field] != $1[keyPath: field] }
        willChange = { $0.registrar.willSet($0, keyPath: \.[dynamicMember: field]) }
        didChange = { $0.registrar.didSet($0, keyPath: \.[dynamicMember: field]) }
    }
}

extension SettingField {
    /// Every field, the tags extension before what depends on it.
    static let all: [SettingField] = [
        // Account
        .init(.galleryHost, \.galleryHost),
        .init(.showsNewDawnGreeting, \.showsNewDawnGreeting),
        // General
        .init(.enablesTagsExtension, \.enablesTagsExtension),
        .init(.translatesTags, \.translatesTags),
        .init(.showsTagsSearchSuggestion, \.showsTagsSearchSuggestion),
        .init(.showsImagesInTags, \.showsImagesInTags),
        .init(.redirectsLinksToSelectedHost, \.redirectsLinksToSelectedHost),
        .init(.detectsLinksFromClipboard, \.detectsLinksFromClipboard),
        .init(.backgroundBlurRadius, \.backgroundBlurRadius),
        .init(.autoLockPolicy, \.autoLockPolicy),
        // Appearance
        .init(.preferredColorScheme, \.preferredColorScheme),
        .init(.accentColor, \.accentColor),
        .init(.appIconType, \.appIconType),
        .init(.showsTagsInList, \.showsTagsInList),
        .init(.listTagsNumberMaximum, \.listTagsNumberMaximum),
        .init(.displaysJapaneseTitle, \.displaysJapaneseTitle),
        // Reading
        .init(.readingDirection, \.readingDirection),
        .init(.prefetchLimit, \.prefetchLimit),
        .init(.enablesLandscape, \.enablesLandscape),
        .init(.enablesDualPageMode, \.enablesDualPageMode),
        .init(.exceptCover, \.exceptCover),
        .init(.contentDividerHeight, \.contentDividerHeight),
        .init(.maximumScaleFactor, \.maximumScaleFactor),
        .init(.doubleTapScaleFactor, \.doubleTapScaleFactor),
        // Laboratory
        .init(.bypassesSNIFiltering, \.bypassesSNIFiltering),
        // Experience
        .init(.designBar, \.designBar),
        .init(.designStart, \.designStart),
        .init(.designList, \.designList),
        .init(.designGallery, \.designGallery),
        .init(.designReader, \.designReader),
        .init(.designSearch, \.designSearch),
        .init(.designLibrary, \.designLibrary),
        .init(.designLook, \.designLook),
        .init(.designCustom, \.designCustom),
        .init(.wallDensity, \.wallDensity),
        .init(.ledgerShowsCovers, \.ledgerShowsCovers),
        .init(.lastFavoriteFolder, \.lastFavoriteFolder),
        .init(.lastPlace, \.lastPlace),
        .init(.experienceOfferShown, \.experienceOfferShown),
        // Page translation
        .init(.pageTranslationDetector, \.pageTranslationDetector),
        .init(.pageTranslationReader, \.pageTranslationReader),
        .init(.pageTranslationTranslator, \.pageTranslationTranslator),
        .init(.pageTranslationRepaint, \.pageTranslationRepaint),
        .init(.pageTranslationTranslatesSoundEffects, \.pageTranslationTranslatesSoundEffects),
        .init(.pageTranslationSourceAddress, \.pageTranslationSourceAddress),
        .init(.pageTranslationPendingDetector, \.pageTranslationPendingDetector),
        .init(.pageTranslationPendingReader, \.pageTranslationPendingReader),
        .init(.pageTranslationPendingTranslator, \.pageTranslationPendingTranslator),
        .init(.pageTranslationPendingRepaint, \.pageTranslationPendingRepaint)
    ]
}
