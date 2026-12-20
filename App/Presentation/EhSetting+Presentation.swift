import EhModels

private typealias Strings = L10n.Localizable.Enum.EhSetting

extension EhSetting.LoadThroughHathSetting {
    var localizedName: String {
        switch self {
        case .anyClient: Strings.LoadThroughHathSetting.Value.anyClient
        case .defaultPortOnly: Strings.LoadThroughHathSetting.Value.defaultPortOnly
        case .modernNo: Strings.LoadThroughHathSetting.Value.modernNo
        case .legacyNo: Strings.LoadThroughHathSetting.Value.legacyNo
        }
    }

    var localizedDescription: String {
        switch self {
        case .anyClient: Strings.LoadThroughHathSetting.Description.anyClient
        case .defaultPortOnly: Strings.LoadThroughHathSetting.Description.defaultPortOnly
        case .modernNo: Strings.LoadThroughHathSetting.Description.modernNo
        case .legacyNo: Strings.LoadThroughHathSetting.Description.legacyNo
        }
    }
}

extension EhSetting.ImageResolution {
    var localizedName: String {
        switch self {
        case .auto: Strings.ImageResolution.Value.auto
        case .x780: "780x"
        case .x980: "980x"
        case .x1280: "1280x"
        case .x1600: "1600x"
        case .x2400: "2400x"
        }
    }
}

extension EhSetting.GalleryName {
    var localizedName: String {
        self == .default ? Strings.GalleryName.Value.default : Strings.GalleryName.Value.japanese
    }
}

extension EhSetting.ArchiverBehavior {
    var localizedName: String {
        switch self {
        case .manualSelectManualStart: Strings.ArchiverBehavior.Value.manualSelectManualStart
        case .manualSelectAutoStart: Strings.ArchiverBehavior.Value.manualSelectAutoStart
        case .autoSelectOriginalManualStart: Strings.ArchiverBehavior.Value.autoSelectOriginalManualStart
        case .autoSelectOriginalAutoStart: Strings.ArchiverBehavior.Value.autoSelectOriginalAutoStart
        case .autoSelectResampleManualStart: Strings.ArchiverBehavior.Value.autoSelectResampleManualStart
        case .autoSelectResampleAutoStart: Strings.ArchiverBehavior.Value.autoSelectResampleAutoStart
        }
    }
}

extension EhSetting.DisplayMode {
    var localizedName: String {
        switch self {
        case .compact: Strings.DisplayMode.Value.compact
        case .thumbnail: Strings.DisplayMode.Value.thumbnail
        case .extended: Strings.DisplayMode.Value.extended
        case .minimal: Strings.DisplayMode.Value.minimal
        case .minimalPlus: Strings.DisplayMode.Value.minimalPlus
        }
    }
}

extension EhSetting.FavoritesSortOrder {
    var localizedName: String {
        self == .lastUpdateTime
            ? Strings.FavoritesSortOrder.Value.lastUpdateTime
            : Strings.FavoritesSortOrder.Value.favoritedTime
    }
}

extension EhSetting.ExcludedLanguagesCategory {
    var localizedName: String {
        switch self {
        case .original: Strings.ExcludedLanguagesCategory.Value.original
        case .translated: Strings.ExcludedLanguagesCategory.Value.translated
        case .rewrite: Strings.ExcludedLanguagesCategory.Value.rewrite
        }
    }
}

extension EhSetting.SearchResultCount {
    var localizedName: String {
        switch self {
        case .twentyFive: "25"
        case .fifty: "50"
        case .oneHundred: "100"
        case .twoHundred: "200"
        }
    }
}

extension EhSetting.ThumbnailLoadTiming {
    var localizedName: String {
        self == .onMouseOver
            ? Strings.ThumbnailLoadTiming.Value.onMouseOver
            : Strings.ThumbnailLoadTiming.Value.onPageLoad
    }
}

extension EhSetting.ThumbnailSize {
    var localizedName: String {
        switch self {
        case .normal: Strings.ThumbnailSize.Value.normal
        case .large: Strings.ThumbnailSize.Value.large
        case .small: Strings.ThumbnailSize.Value.small
        case .auto: Strings.ThumbnailSize.Value.auto
        }
    }
}

extension EhSetting.ThumbnailRowCount {
    var localizedName: String {
        switch self {
        case .four: "4"
        // Upstream `tr=1` historically meant 10 rows (so the enum case stayed `.ten`),
        // but E-Hentai now maps `tr=1` to 8 rows on the site.
        case .ten: "8"
        case .twenty: "20"
        case .forty: "40"
        }
    }
}

extension EhSetting.CommentsSortOrder {
    var localizedName: String {
        switch self {
        case .oldest: Strings.CommentsSortOrder.Value.oldest
        case .recent: Strings.CommentsSortOrder.Value.recent
        case .highestScore: Strings.CommentsSortOrder.Value.highestScore
        }
    }
}

extension EhSetting.CommentVotesShowTiming {
    var localizedName: String {
        self == .onHoverOrClick
            ? Strings.CommentsVotesShowTiming.Value.onHoverOrClick
            : Strings.CommentsVotesShowTiming.Value.always
    }
}

extension EhSetting.TagsSortOrder {
    var localizedName: String {
        self == .alphabetical ? Strings.TagsSortOrder.Value.alphabetical : Strings.TagsSortOrder.Value.tagPower
    }
}

extension EhSetting.MultiplePageViewerStyle {
    var localizedName: String {
        switch self {
        case .alignLeftScaleIfOverWidth: Strings.MultiplePageViewerStyle.Value.alignLeftScaleIfOverWidth
        case .alignCenterScaleIfOverWidth: Strings.MultiplePageViewerStyle.Value.alignCenterScaleIfOverWidth
        case .alignCenterAlwaysScale: Strings.MultiplePageViewerStyle.Value.alignCenterAlwaysScale
        }
    }
}

extension EhSetting.GalleryPageNumbering {
    var localizedName: String {
        switch self {
        case .none: Strings.GalleryPageNumbering.Value.none
        case .pageNumberOnly: Strings.GalleryPageNumbering.Value.pageNumberOnly
        case .pageNumberAndName: Strings.GalleryPageNumbering.Value.pageNumberAndName
        }
    }
}
