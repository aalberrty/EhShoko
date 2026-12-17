@testable import EhCore
import EhModels
import Foundation
import Observation
import Synchronization

/// Whether reading `read` registers an observation that `change` then triggers.
@MainActor
func changeIsObserved(reading read: () -> Void, after change: () -> Void) -> Bool {
    let fired = Flag()
    withObservationTracking(read) { fired.set() }
    change()
    return fired.value
}

private final class Flag: Sendable {
    private let state = Mutex(false)
    func set() { state.withLock { $0 = true } }
    var value: Bool { state.withLock { $0 } }
}

extension PreferenceStorage {
    func contains(_ key: String) -> Bool {
        defaults.object(forKey: key) != nil
    }

    func contains(_ key: SettingKey) -> Bool {
        contains(key.name)
    }

    /// The setting keys that have a stored value.
    var storedSettingKeys: Set<SettingKey> {
        Set(SettingKey.allCases.filter(contains))
    }
}

extension Setting {
    /// The fields whose one value is the default: the translator, of which there is one.
    static let onlyDefault: Set<SettingKey> = [.pageTranslationTranslator]

    /// Every field differs from `Setting()` but those of `onlyDefault`, and every coupling
    /// rule is satisfied.
    static let nonDefault: Setting = {
        var setting = Setting()
        setting.galleryHost = .exhentai
        setting.showsNewDawnGreeting = true
        setting.enablesTagsExtension = true
        setting.translatesTags = true
        setting.showsTagsSearchSuggestion = true
        setting.showsImagesInTags = true
        setting.redirectsLinksToSelectedHost = true
        setting.detectsLinksFromClipboard = true
        setting.backgroundBlurRadius = 30
        setting.autoLockPolicy = .min5
        setting.preferredColorScheme = .dark
        setting.accentColor = RGBColor(red: 0.1, green: 0.25, blue: 0.3)
        setting.showsTagsInList = true
        setting.listTagsNumberMaximum = 15
        setting.displaysJapaneseTitle = false
        setting.readingDirection = .rightToLeft
        setting.prefetchLimit = 14
        setting.enablesLandscape = true
        setting.enablesDualPageMode = true
        setting.exceptCover = true
        setting.contentDividerHeight = 10
        setting.maximumScaleFactor = 6
        setting.doubleTapScaleFactor = 4.5
        setting.bypassesSNIFiltering = true
        setting.designBar = .command
        setting.designStart = .wall
        setting.designList = .ledger
        setting.designGallery = .wall
        setting.designReader = .ledger
        setting.designSearch = .wall
        setting.designLibrary = .ledger
        setting.designLook = .wall
        setting.designCustom = DesignChoices(
            bar: .tabs, start: .ledger, list: .wall, gallery: .shelf,
            reader: .shelf, search: .ledger, library: .wall, look: .ledger
        )
        setting.wallDensity = .small
        setting.ledgerShowsCovers = false
        setting.lastFavoriteFolder = 7
        setting.lastPlace = .watched
        setting.experienceOfferShown = true
        setting.pageTranslationDetector = .rtmdet2
        setting.pageTranslationReader = .narSmall
        setting.pageTranslationRepaint = .off
        setting.pageTranslationTranslatesSoundEffects = true
        setting.pageTranslationSourceAddress = "https://models.example/store"
        setting.pageTranslationPendingDetector = .v4s
        setting.pageTranslationPendingReader = .cpt2
        setting.pageTranslationPendingTranslator = .jmtFast1
        setting.pageTranslationPendingRepaint = .bigLama
        return setting
    }()
}

func json(_ string: String) -> Data {
    Data(string.utf8)
}
