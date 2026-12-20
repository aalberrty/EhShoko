import Foundation

/// The user's settings on `uconfig.php`; `capable…` members describe account-level limits.
public struct EhSetting: Sendable, Equatable {
    public var ehProfiles: [EhProfile] = []
    public var isCapableOfCreatingNewProfile = true
    public var capableLoadThroughHathSetting: LoadThroughHathSetting = .anyClient
    public var capableImageResolution: ImageResolution = .auto
    public var capableSearchResultCount: SearchResultCount = .fifty
    public var capableThumbnailConfigRowCount: ThumbnailRowCount = .forty
    public var capableThumbnailConfigSizes: [ThumbnailSize] = []

    public var loadThroughHathSetting: LoadThroughHathSetting = .anyClient
    public var hahRegion = "", detectedCountry = "", detectedRegion = ""
    public var hahRegions: [SiteOption] = []
    public var imageResolution: ImageResolution = .auto
    public var imageSizeWidth: Float = 0, imageSizeHeight: Float = 0
    public var galleryName: GalleryName = .default
    public var archiverBehavior: ArchiverBehavior = .autoSelectOriginalAutoStart
    public var displayMode: DisplayMode = .compact
    public var showSearchRangeIndicator = true, enableGalleryThumbnailSelector = false
    public var disabledCategories = Array(repeating: false, count: 10)
    public var favoriteCategories = Array(repeating: "", count: 10)
    public var favoritesSortOrder: FavoritesSortOrder = .favoritedTime
    public var ratingsColor = "", excludedUploaders = ""
    public var tagFilteringThreshold: Float = 0, tagWatchingThreshold: Float = 0
    public var showFilteredRemovalCount = true
    public var excludedLanguages = Array(repeating: false, count: 50)
    public var searchResultCount: SearchResultCount = .fifty
    public var thumbnailLoadTiming: ThumbnailLoadTiming = .onPageLoad
    public var thumbnailConfigSize: ThumbnailSize = .normal
    public var thumbnailConfigRows: ThumbnailRowCount = .ten
    public var coverScaleFactor: Float = 0, viewportVirtualWidth: Float = 0
    public var commentsSortOrder: CommentsSortOrder = .recent
    public var commentVotesShowTiming: CommentVotesShowTiming = .always
    public var tagsSortOrder: TagsSortOrder = .alphabetical
    public var galleryPageNumbering: GalleryPageNumbering = .none
    public var useOriginalImages, useMultiplePageViewer, multiplePageViewerShowThumbnailPane: Bool?
    public var multiplePageViewerStyle: MultiplePageViewerStyle?

    public init() {}
}

public typealias FavoritesSortOrder = EhSetting.FavoritesSortOrder

extension EhSetting {
    /// Form names for category checkboxes in `Category.allFiltersCases` order.
    public static let categoryNames = Category.allFiltersCases.map {
        $0.rawValue.lowercased().replacingOccurrences(of: " ", with: "")
    }

    /// Form values for excluded-language checkboxes matching `excludedLanguages` indices
    /// (original/translated/rewrite per `Language.allExcludedCases`, except Japanese has no original box).
    public static let languageValues = [
        1024, 2048, 1, 1025, 2049, 10, 1034, 2058,
        20, 1044, 2068, 30, 1054, 2078, 40, 1064, 2088,
        50, 1074, 2098, 60, 1084, 2108, 70, 1094, 2118,
        80, 1104, 2128, 90, 1114, 2138, 100, 1124, 2148,
        110, 1134, 2158, 120, 1144, 2168, 130, 1154, 2178,
        254, 1278, 2302, 255, 1279, 2303
    ]

    public static func verifyAppProfileName(with name: String?) -> Bool {
        name == "EhShoko" || name == "EhShoko (Default)"
    }

    public var appProfile: EhProfile? {
        ehProfiles.first { EhSetting.verifyAppProfileName(with: $0.name) }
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

    public struct SiteOption: Sendable, Hashable, Identifiable {
        public let value, text: String
        public var id: String { value }

        public init(value: String, text: String) {
            self.value = value
            self.text = text
        }
    }

    // Raw values are the form values `uconfig.php` expects.
    public enum LoadThroughHathSetting: Int, Sendable, CaseIterable, Identifiable, Comparable {
        case anyClient, defaultPortOnly, modernNo, legacyNo
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum ImageResolution: Int, Sendable, CaseIterable, Identifiable, Comparable {
        case auto, x780, x980, x1280, x1600, x2400
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum GalleryName: Int, Sendable, CaseIterable, Identifiable { case `default`, japanese }

    public enum ArchiverBehavior: Int, Sendable, CaseIterable, Identifiable {
        case manualSelectManualStart, manualSelectAutoStart
        case autoSelectOriginalManualStart, autoSelectOriginalAutoStart
        case autoSelectResampleManualStart, autoSelectResampleAutoStart
    }

    public enum DisplayMode: Int, Sendable, CaseIterable, Identifiable {
        case compact, thumbnail, extended, minimal, minimalPlus
    }

    public enum FavoritesSortOrder: Int, Sendable, Codable, CaseIterable, Identifiable {
        case lastUpdateTime, favoritedTime
    }

    public enum ExcludedLanguagesCategory: Int, Sendable, CaseIterable, Identifiable {
        case original, translated, rewrite
    }

    public enum SearchResultCount: Int, Sendable, CaseIterable, Identifiable, Comparable {
        case twentyFive, fifty, oneHundred, twoHundred
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum ThumbnailLoadTiming: Int, Sendable, CaseIterable, Identifiable { case onMouseOver, onPageLoad }

    public enum ThumbnailSize: Int, Sendable, CaseIterable, Identifiable, Comparable {
        case auto, small, normal, large
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum ThumbnailRowCount: Int, Sendable, CaseIterable, Identifiable, Comparable {
        case four, ten, twenty, forty
        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public enum CommentsSortOrder: Int, Sendable, CaseIterable, Identifiable { case oldest, recent, highestScore }
    public enum CommentVotesShowTiming: Int, Sendable, CaseIterable, Identifiable { case onHoverOrClick, always }
    public enum TagsSortOrder: Int, Sendable, CaseIterable, Identifiable { case alphabetical, tagPower }

    public enum MultiplePageViewerStyle: Int, Sendable, CaseIterable, Identifiable {
        case alignLeftScaleIfOverWidth, alignCenterScaleIfOverWidth, alignCenterAlwaysScale
    }

    public enum GalleryPageNumbering: Int, Sendable, CaseIterable, Identifiable {
        case none, pageNumberOnly, pageNumberAndName
    }
}
