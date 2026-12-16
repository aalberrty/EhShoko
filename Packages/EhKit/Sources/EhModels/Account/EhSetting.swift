import Foundation

/// The user's settings on the site (`uconfig.php`), as parsed from and submitted to it.
///
/// The `capable…` members describe what the user's account level allows; the rest are
/// the current values.
public struct EhSetting: Sendable, Equatable {
    public var ehProfiles: [EhProfile] = []
    public var isCapableOfCreatingNewProfile: Bool = true
    public var capableLoadThroughHathSetting: LoadThroughHathSetting = .anyClient
    public var capableImageResolution: ImageResolution = .auto
    public var capableSearchResultCount: SearchResultCount = .fifty
    public var capableThumbnailConfigRowCount: ThumbnailRowCount = .forty
    public var capableThumbnailConfigSizes: [ThumbnailSize] = []

    public var loadThroughHathSetting: LoadThroughHathSetting = .anyClient
    /// Where images load from (the form's `co`): the value of the selected option, sent back
    /// as the page gave it.
    public var hahRegion: String = ""
    /// The options the page offers for `hahRegion`: H@H regions on the page since mid-2026,
    /// countries on older ones.
    public var hahRegions: [SiteOption] = []
    /// The country the site detected (the paragraph's first bold text), or empty.
    public var detectedCountry: String = ""
    /// The H@H region the site loads images from for `detectedCountry` (the paragraph's second
    /// bold text, since mid-2026), or empty.
    public var detectedRegion: String = ""
    public var imageResolution: ImageResolution = .auto
    public var imageSizeWidth: Float = 0
    public var imageSizeHeight: Float = 0
    public var galleryName: GalleryName = .default
    public var archiverBehavior: ArchiverBehavior = .autoSelectOriginalAutoStart
    public var displayMode: DisplayMode = .compact
    public var showSearchRangeIndicator: Bool = true
    public var enableGalleryThumbnailSelector: Bool = false
    public var disabledCategories: [Bool] = Array(repeating: false, count: 10)
    public var favoriteCategories: [String] = Array(repeating: "", count: 10)
    public var favoritesSortOrder: FavoritesSortOrder = .favoritedTime
    public var ratingsColor: String = ""
    public var tagFilteringThreshold: Float = 0
    public var tagWatchingThreshold: Float = 0
    public var showFilteredRemovalCount: Bool = true
    public var excludedLanguages: [Bool] = Array(repeating: false, count: 50)
    public var excludedUploaders: String = ""
    public var searchResultCount: SearchResultCount = .fifty
    public var thumbnailLoadTiming: ThumbnailLoadTiming = .onPageLoad
    public var thumbnailConfigSize: ThumbnailSize = .normal
    public var thumbnailConfigRows: ThumbnailRowCount = .ten
    public var coverScaleFactor: Float = 0
    public var viewportVirtualWidth: Float = 0
    public var commentsSortOrder: CommentsSortOrder = .recent
    public var commentVotesShowTiming: CommentVotesShowTiming = .always
    public var tagsSortOrder: TagsSortOrder = .alphabetical
    public var galleryPageNumbering: GalleryPageNumbering = .none
    public var useOriginalImages: Bool?
    public var useMultiplePageViewer: Bool?
    public var multiplePageViewerStyle: MultiplePageViewerStyle?
    public var multiplePageViewerShowThumbnailPane: Bool?

    /// Placeholder values: the parser reads every option from the page.
    public init() {}
}

extension EhSetting {
    /// The site's form names for the category checkboxes, in `Category.allFiltersCases` order.
    public static let categoryNames = Category.allFiltersCases.map(\.rawValue).map { value in
        value.lowercased().replacingOccurrences(of: " ", with: "")
    }

    /// The site's form values for the excluded-language checkboxes: original, translated
    /// and rewrite for each language in `Language.allExcludedCases` order, except that
    /// Japanese has no "original" box. Indices match `excludedLanguages`.
    public static let languageValues = [
        1024, 2048, 1, 1025, 2049, 10, 1034, 2058,
        20, 1044, 2068, 30, 1054, 2078, 40, 1064, 2088,
        50, 1074, 2098, 60, 1084, 2108, 70, 1094, 2118,
        80, 1104, 2128, 90, 1114, 2138, 100, 1124, 2148,
        110, 1134, 2158, 120, 1144, 2168, 130, 1154, 2178,
        254, 1278, 2302, 255, 1279, 2303
    ]

    /// Whether `name` is one of the names the app gives its own profile.
    public static func verifyAppProfileName(with name: String?) -> Bool {
        ["EhShoko", "EhShoko (Default)"].contains(name ?? "")
    }

    /// The profile the app created for itself, if any.
    public var appProfile: EhProfile? {
        ehProfiles.first(where: { EhSetting.verifyAppProfileName(with: $0.name) })
    }

    public var capableLoadThroughHathSettings: [LoadThroughHathSetting] {
        LoadThroughHathSetting.allCases.filter { $0 <= capableLoadThroughHathSetting }
    }
    public var capableImageResolutions: [ImageResolution] {
        ImageResolution.allCases.filter { $0 <= capableImageResolution }
    }
    public var capableSearchResultCounts: [SearchResultCount] {
        SearchResultCount.allCases.filter { $0 <= capableSearchResultCount }
    }
    public var capableThumbnailConfigRowCounts: [ThumbnailRowCount] {
        ThumbnailRowCount.allCases.filter { $0 <= capableThumbnailConfigRowCount }
    }

    /// The country the site detected, matched against `BrowsingCountry.englishName`.
    public var detectedCountryValue: BrowsingCountry? {
        BrowsingCountry(englishName: detectedCountry)
    }
}

public typealias FavoritesSortOrder = EhSetting.FavoritesSortOrder

extension EhSetting {
    /// One option of a list on the settings page, as the site sends it.
    public struct SiteOption: Sendable, Hashable, Identifiable {
        /// What the form sends.
        public let value: String
        /// The site's own (English) name for it.
        public let text: String

        public var id: String { value }

        public init(value: String, text: String) {
            self.value = value
            self.text = text
        }
    }
}
