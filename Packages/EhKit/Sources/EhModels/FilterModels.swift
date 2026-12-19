import Foundation

public enum FilterRange: Int, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case search, global, watched
}

/// A gallery search filter (kept separately per `FilterRange`).
public struct Filter: Codable, Sendable, Equatable {
    public var doujinshi = false, manga = false, artistCG = false, gameCG = false, western = false
    public var nonH = false, imageSet = false, cosplay = false, asianPorn = false, misc = false
    public var advanced = false, galleryName = true, galleryTags = true, galleryDesc = false
    public var torrentFilenames = false, onlyWithTorrents = false, expungedGalleries = false
    // Low-power and downvoted tags are mutually exclusive on the site.
    public var lowPowerTags = false {
        didSet { if lowPowerTags { downvotedTags = false } }
    }
    public var downvotedTags = false {
        didSet { if downvotedTags { lowPowerTags = false } }
    }
    public var minRatingActivated = false, minRating = 2
    public var pageRangeActivated = false, pageLowerBound = "", pageUpperBound = ""
    public var disableLanguage = false, disableUploader = false, disableTags = false

    public init() {}

    /// Bitmask of excluded categories matching the site's `f_cats` query parameter.
    public var categoryMask: Int {
        (doujinshi ? Category.doujinshi.filterValue : 0)
            | (manga ? Category.manga.filterValue : 0)
            | (artistCG ? Category.artistCG.filterValue : 0)
            | (gameCG ? Category.gameCG.filterValue : 0)
            | (western ? Category.western.filterValue : 0)
            | (nonH ? Category.nonH.filterValue : 0)
            | (imageSet ? Category.imageSet.filterValue : 0)
            | (cosplay ? Category.cosplay.filterValue : 0)
            | (asianPorn ? Category.asianPorn.filterValue : 0)
            | (misc ? Category.misc.filterValue : 0)
    }

    /// Bounds the site accepts: both only when they form a valid positive range, or a single positive bound.
    public var effectivePageRange: (min: Int?, max: Int?) {
        switch (Int(pageLowerBound), Int(pageUpperBound)) {
        case let (.some(lower), .some(upper)):
            lower > 0 && upper > 0 && lower <= upper ? (lower, upper) : (nil, nil)
        case let (.some(lower), .none):
            (lower > 0 ? lower : nil, nil)
        case let (.none, .some(upper)):
            (nil, upper > 0 ? upper : nil)
        case (.none, .none):
            (nil, nil)
        }
    }

    public mutating func fixInvalidData() {
        if !pageLowerBound.isEmpty && Int(pageLowerBound) == nil { pageLowerBound = "" }
        if !pageUpperBound.isEmpty && Int(pageUpperBound) == nil { pageUpperBound = "" }
    }
}

extension Filter {
    /// Missing or malformed keys fall back; `galleryName` and `galleryTags` decode as `false`
    /// when absent to preserve legacy decoding behavior.
    public init(from decoder: any Decoder) {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? container?.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        doujinshi = value(.doujinshi, false)
        manga = value(.manga, false)
        artistCG = value(.artistCG, false)
        gameCG = value(.gameCG, false)
        western = value(.western, false)
        nonH = value(.nonH, false)
        imageSet = value(.imageSet, false)
        cosplay = value(.cosplay, false)
        asianPorn = value(.asianPorn, false)
        misc = value(.misc, false)
        advanced = value(.advanced, false)
        galleryName = value(.galleryName, false)
        galleryTags = value(.galleryTags, false)
        galleryDesc = value(.galleryDesc, false)
        torrentFilenames = value(.torrentFilenames, false)
        onlyWithTorrents = value(.onlyWithTorrents, false)
        lowPowerTags = value(.lowPowerTags, false)
        downvotedTags = value(.downvotedTags, false)
        expungedGalleries = value(.expungedGalleries, false)
        minRatingActivated = value(.minRatingActivated, false)
        minRating = value(.minRating, 2)
        pageRangeActivated = value(.pageRangeActivated, false)
        pageLowerBound = value(.pageLowerBound, "")
        pageUpperBound = value(.pageUpperBound, "")
        disableLanguage = value(.disableLanguage, false)
        disableUploader = value(.disableUploader, false)
        disableTags = value(.disableTags, false)
    }
}

/// Summary of what a `Filter` actually narrows, matching `FilterQuery` semantics.
public struct FilterSummary: Sendable, Hashable {
    public static let categoryCount = 10
    public let categoriesShown, advancedOptionCount: Int
    public let minimumRating, minimumPages, maximumPages: Int?

    public init(_ filter: Filter) {
        let excluded = filter.categoryMask.nonzeroBitCount
        // Excluding every category means no category filter on the site.
        categoriesShown = excluded == Self.categoryCount ? Self.categoryCount : Self.categoryCount - excluded
        guard filter.advanced else {
            minimumRating = nil
            minimumPages = nil
            maximumPages = nil
            advancedOptionCount = 0
            return
        }
        minimumRating = filter.minRatingActivated && (2...5).contains(filter.minRating) ? filter.minRating : nil
        let range = filter.pageRangeActivated ? filter.effectivePageRange : (min: nil, max: nil)
        minimumPages = range.min
        maximumPages = range.max
        advancedOptionCount = Self.changedAdvancedCount(filter)
    }

    public var isDefault: Bool {
        categoriesShown == Self.categoryCount && minimumRating == nil
            && minimumPages == nil && maximumPages == nil && advancedOptionCount == 0
    }

    private static func changedAdvancedCount(_ filter: Filter) -> Int {
        bit(!filter.galleryName) + bit(!filter.galleryTags) + bit(filter.galleryDesc)
            + bit(filter.torrentFilenames) + bit(filter.onlyWithTorrents) + bit(filter.lowPowerTags)
            + bit(filter.downvotedTags) + bit(filter.expungedGalleries) + bit(filter.disableLanguage)
            + bit(filter.disableUploader) + bit(filter.disableTags)
    }

    private static func bit(_ flag: Bool) -> Int { flag ? 1 : 0 }
}
