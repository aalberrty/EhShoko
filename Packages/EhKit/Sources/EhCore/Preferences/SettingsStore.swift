import EhModels
import Foundation
import Observation

/// Per-field observable app preferences backed by `UserDefaults`, enforcing cross-field rules on write.
@MainActor @dynamicMemberLookup
public final class SettingsStore: Observable {
    let storage: PreferenceStorage
    public private(set) var setting: Setting
    fileprivate let registrar = ObservationRegistrar()

    private static let fieldIndex: [PartialKeyPath<Setting>: Int] = Dictionary(
        uniqueKeysWithValues: SettingField.all.enumerated().map { ($1.keyPath as PartialKeyPath<Setting>, $0) }
    )
    private static let ruleFields: Set<PartialKeyPath<Setting>> = [
        \.enablesTagsExtension, \.autoLockPolicy, \.backgroundBlurRadius,
        \.maximumScaleFactor, \.doubleTapScaleFactor, \.lastFavoriteFolder
    ]

    public nonisolated convenience init(defaults: UserDefaults) { self.init(storage: PreferenceStorage(defaults)) }

    nonisolated init(storage: PreferenceStorage) {
        self.storage = storage
        var loaded = Setting()
        if let snapshot = storage.snapshot() {
            for field in SettingField.all {
                if let raw = snapshot[field.key.name] { field.loadRaw(raw, &loaded) }
            }
        } else {
            for field in SettingField.all { field.load(storage, &loaded) }
        }
        self.setting = loaded.enforcingRules()
    }

    public subscript<Value: Equatable>(dynamicMember field: WritableKeyPath<Setting, Value>) -> Value {
        get {
            registrar.access(self, keyPath: \.[dynamicMember: field])
            return setting[keyPath: field]
        }
        set {
            // O(1) fast path for uncoupled fields: skip scanning all 50 fields when only one changes.
            if !Self.ruleFields.contains(field), let index = Self.fieldIndex[field] {
                guard setting[keyPath: field] != newValue else { return }
                let entry = SettingField.all[index]
                registrar.willSet(self, keyPath: \.[dynamicMember: field])
                setting[keyPath: field] = newValue
                registrar.didSet(self, keyPath: \.[dynamicMember: field])
                entry.store(setting, storage)
                return
            }
            update { setting in setting[keyPath: field] = newValue; setting.enforceRules(after: field) }
        }
    }

    public func apply(_ setting: Setting) { update { $0 = setting.enforcingRules() } }

    public var pageTranslationModelSet: PageTranslationModelSet {
        PageTranslationModelSet(
            detector: self.pageTranslationDetector, reader: self.pageTranslationReader,
            translator: self.pageTranslationTranslator,
            translatesSoundEffects: self.pageTranslationTranslatesSoundEffects
        )
    }

    public nonisolated var galleryHostProvider: GalleryHostProvider { GalleryHostProvider(storage: storage) }

    func update(_ change: (inout Setting) -> Void) {
        let old = setting
        var new = old
        change(&new)
        let fields = SettingField.all.filter { $0.differs(old, new) }
        guard !fields.isEmpty else { return }
        for field in fields { field.willChange(self) }
        setting = new
        for field in fields { field.didChange(self); field.store(new, storage) }
    }
}

extension SettingsStore {
    public var look: DesignStyle { self.designLook }

    public var designChoices: DesignChoices {
        get {
            DesignChoices(
                bar: self.designBar, start: self.designStart, list: self.designList, gallery: self.designGallery,
                reader: self.designReader, search: self.designSearch, library: self.designLibrary, look: self.designLook
            )
        }
        set {
            update { setting in
                setting.assign(newValue)
                if newValue.preset == nil { setting.designCustom = newValue }
            }
        }
    }

    public func applyDesignPreset(_ preset: DesignStyle) { update { $0.assign(DesignChoices(preset: preset)) } }

    public func setDesign(_ option: DesignOption, for part: DesignPart) {
        var choices = designChoices
        choices[part] = option
        designChoices = choices
    }

    public func restoreCustomDesign() {
        guard let custom = self.designCustom else { return }
        update { $0.assign(custom) }
    }
}

/// Thread-safe reader of the persisted `"galleryHost"` setting for non-main-actor callers.
public struct GalleryHostProvider: Sendable {
    private let storage: PreferenceStorage

    public init(defaults: UserDefaults) { self.init(storage: PreferenceStorage(defaults)) }
    init(storage: PreferenceStorage) { self.storage = storage }

    public var current: GalleryHost { storage.value(.galleryHost, fallback: Setting().galleryHost) }
    public var currentHost: @Sendable () -> GalleryHost { { [self] in current } }
}

let autoLockBlurRadius: Double = 10
let favoriteFolders = 0...9

extension Setting {
    mutating func enforceRules(after field: PartialKeyPath<Setting>) {
        switch field {
        case \.autoLockPolicy where autoLockPolicy != .never && backgroundBlurRadius == 0:
            backgroundBlurRadius = autoLockBlurRadius
        case \.backgroundBlurRadius where backgroundBlurRadius == 0:
            autoLockPolicy = .never
        case \.maximumScaleFactor:
            doubleTapScaleFactor = min(doubleTapScaleFactor, maximumScaleFactor)
        case \.doubleTapScaleFactor:
            maximumScaleFactor = max(maximumScaleFactor, doubleTapScaleFactor)
        case \.lastFavoriteFolder:
            keepFavoriteFolderInRange()
        default: break
        }
    }

    func enforcingRules() -> Setting {
        var setting = self
        setting.enablesTagsExtension = enablesTagsExtension
        setting.enforceRules(after: \.autoLockPolicy)
        setting.enforceRules(after: \.maximumScaleFactor)
        setting.keepFavoriteFolderInRange()
        return setting
    }

    fileprivate mutating func assign(_ choices: DesignChoices) {
        designBar = choices.bar; designStart = choices.start
        designList = choices.list; designGallery = choices.gallery
        designReader = choices.reader; designSearch = choices.search
        designLibrary = choices.library; designLook = choices.look
    }

    private mutating func keepFavoriteFolderInRange() {
        lastFavoriteFolder = min(max(lastFavoriteFolder, favoriteFolders.lowerBound), favoriteFolders.upperBound)
    }
}

enum SettingKey: String, CaseIterable, Sendable {
    case galleryHost, showsNewDawnGreeting
    case enablesTagsExtension, translatesTags, showsTagsSearchSuggestion, showsImagesInTags
    case redirectsLinksToSelectedHost, detectsLinksFromClipboard, backgroundBlurRadius, autoLockPolicy
    case preferredColorScheme, accentColor, showsTagsInList, listTagsNumberMaximum, displaysJapaneseTitle
    case readingDirection, prefetchLimit, enablesLandscape, enablesDualPageMode, exceptCover
    case contentDividerHeight, maximumScaleFactor, doubleTapScaleFactor, bypassesSNIFiltering
    case designBar, designStart, designList, designGallery, designReader, designSearch
    case designLibrary, designLook, designCustom
    case wallDensity, ledgerShowsCovers, lastFavoriteFolder, lastPlace, experienceOfferShown
    case pageTranslationDetector, pageTranslationReader, pageTranslationTranslator, pageTranslationRepaint
    case pageTranslationTranslatesSoundEffects, pageTranslationSourceAddress
    case pageTranslationPendingDetector, pageTranslationPendingReader, pageTranslationPendingTranslator
    case pageTranslationPendingRepaint

    var name: String { self == .galleryHost ? "galleryHost" : "settings.\(rawValue)" }
}

struct SettingField: Sendable {
    let key: SettingKey
    let keyPath: PartialKeyPath<Setting> & Sendable
    let loadRaw: @Sendable (Any, inout Setting) -> Void
    let store: @Sendable (Setting, PreferenceStorage) -> Void
    let differs: @Sendable (Setting, Setting) -> Bool
    let willChange: @MainActor (SettingsStore) -> Void
    let didChange: @MainActor (SettingsStore) -> Void

    init<Value: PreferenceValue>(_ key: SettingKey, _ field: WritableKeyPath<Setting, Value> & Sendable) {
        self.key = key; self.keyPath = field
        loadRaw = { raw, setting in if let value = Value(propertyListValue: raw) { setting[keyPath: field] = value } }
        store = { setting, storage in storage.set(setting[keyPath: field], for: key) }
        differs = { $0[keyPath: field] != $1[keyPath: field] }
        willChange = { $0.registrar.willSet($0, keyPath: \.[dynamicMember: field]) }
        didChange = { $0.registrar.didSet($0, keyPath: \.[dynamicMember: field]) }
    }

    func load(_ storage: PreferenceStorage, _ setting: inout Setting) {
        if let raw = storage.defaults.object(forKey: key.name) { loadRaw(raw, &setting) }
    }

    static let all: [SettingField] = [
        .init(.galleryHost, \.galleryHost), .init(.showsNewDawnGreeting, \.showsNewDawnGreeting),
        .init(.enablesTagsExtension, \.enablesTagsExtension), .init(.translatesTags, \.translatesTags),
        .init(.showsTagsSearchSuggestion, \.showsTagsSearchSuggestion), .init(.showsImagesInTags, \.showsImagesInTags),
        .init(.redirectsLinksToSelectedHost, \.redirectsLinksToSelectedHost),
        .init(.detectsLinksFromClipboard, \.detectsLinksFromClipboard),
        .init(.backgroundBlurRadius, \.backgroundBlurRadius), .init(.autoLockPolicy, \.autoLockPolicy),
        .init(.preferredColorScheme, \.preferredColorScheme), .init(.accentColor, \.accentColor),
        .init(.showsTagsInList, \.showsTagsInList), .init(.listTagsNumberMaximum, \.listTagsNumberMaximum),
        .init(.displaysJapaneseTitle, \.displaysJapaneseTitle), .init(.readingDirection, \.readingDirection),
        .init(.prefetchLimit, \.prefetchLimit), .init(.enablesLandscape, \.enablesLandscape),
        .init(.enablesDualPageMode, \.enablesDualPageMode), .init(.exceptCover, \.exceptCover),
        .init(.contentDividerHeight, \.contentDividerHeight), .init(.maximumScaleFactor, \.maximumScaleFactor),
        .init(.doubleTapScaleFactor, \.doubleTapScaleFactor), .init(.bypassesSNIFiltering, \.bypassesSNIFiltering),
        .init(.designBar, \.designBar), .init(.designStart, \.designStart),
        .init(.designList, \.designList), .init(.designGallery, \.designGallery),
        .init(.designReader, \.designReader), .init(.designSearch, \.designSearch),
        .init(.designLibrary, \.designLibrary), .init(.designLook, \.designLook),
        .init(.designCustom, \.designCustom), .init(.wallDensity, \.wallDensity),
        .init(.ledgerShowsCovers, \.ledgerShowsCovers), .init(.lastFavoriteFolder, \.lastFavoriteFolder),
        .init(.lastPlace, \.lastPlace), .init(.experienceOfferShown, \.experienceOfferShown),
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

protocol PreferenceValue: Equatable, Sendable {
    init?(propertyListValue: Any)
    var propertyListValue: Any? { get }
}

extension Bool: PreferenceValue {
    init?(propertyListValue: Any) { guard let value = propertyListValue as? Bool else { return nil }; self = value }
    var propertyListValue: Any? { self }
}
extension Int: PreferenceValue {
    init?(propertyListValue: Any) { guard let value = propertyListValue as? Int else { return nil }; self = value }
    var propertyListValue: Any? { self }
}
extension Double: PreferenceValue {
    init?(propertyListValue: Any) {
        guard let value = propertyListValue as? Double, value.isFinite else { return nil }
        self = value
    }
    var propertyListValue: Any? { self }
}
extension String: PreferenceValue {
    init?(propertyListValue: Any) { guard let value = propertyListValue as? String else { return nil }; self = value }
    var propertyListValue: Any? { self }
}
extension PreferenceValue where Self: RawRepresentable, RawValue: PreferenceValue {
    init?(propertyListValue: Any) {
        guard let rawValue = RawValue(propertyListValue: propertyListValue) else { return nil }
        self.init(rawValue: rawValue)
    }
    var propertyListValue: Any? { rawValue.propertyListValue }
}

extension GalleryHost: PreferenceValue {}
extension AutoLockPolicy: PreferenceValue {}
extension PreferredColorScheme: PreferenceValue {}
extension ReadingDirection: PreferenceValue {}
extension BarStyle: PreferenceValue {}
extension DesignStyle: PreferenceValue {}
extension WallDensity: PreferenceValue {}
extension GalleryListKind: PreferenceValue {}
extension TextDetectorChoice: PreferenceValue {}
extension TextReaderChoice: PreferenceValue {}
extension TranslatorChoice: PreferenceValue {}
extension RepaintChoice: PreferenceValue {}

extension DesignChoices: PreferenceValue {
    init?(propertyListValue: Any) {
        guard let raw = propertyListValue as? [String: String] else { return nil }
        var choices = DesignChoices(preset: .shelf)
        for part in DesignPart.allCases {
            guard let value = raw[part.rawValue] else { return nil }
            let option: DesignOption? = part == .bar
                ? BarStyle(rawValue: value).map(DesignOption.bar)
                : DesignStyle(rawValue: value).map(DesignOption.style)
            guard let option else { return nil }
            choices[part] = option
        }
        self = choices
    }
    var propertyListValue: Any? {
        var raw = [String: String](minimumCapacity: DesignPart.allCases.count)
        for part in DesignPart.allCases {
            switch self[part] {
            case .bar(let style): raw[part.rawValue] = style.rawValue
            case .style(let style): raw[part.rawValue] = style.rawValue
            }
        }
        return raw
    }
}

extension RGBColor: PreferenceValue {
    init?(propertyListValue: Any) {
        guard let comps = propertyListValue as? [Double], comps.count == 3, comps.allSatisfy(\.isFinite)
        else { return nil }
        self.init(red: comps[0], green: comps[1], blue: comps[2])
    }
    var propertyListValue: Any? { [red, green, blue] }
}

extension Optional: PreferenceValue where Wrapped: PreferenceValue {
    init?(propertyListValue: Any) {
        guard let value = Wrapped(propertyListValue: propertyListValue) else { return nil }
        self = value
    }
    var propertyListValue: Any? { flatMap(\.propertyListValue) }
}

extension PreferenceStorage {
    func value<Value: PreferenceValue>(_ key: SettingKey, fallback: Value) -> Value {
        defaults.object(forKey: key.name).flatMap(Value.init(propertyListValue:)) ?? fallback
    }
    func set(_ value: some PreferenceValue, for key: SettingKey) {
        defaults.set(value.propertyListValue, forKey: key.name)
    }
}
