extension EhSetting {
    /// The H@H regions the settings page offers for image loading since mid-2026, by the value
    /// its form sends. A value or name the app does not know stays the site's own.
    public enum HahRegion: String, CaseIterable, Sendable {
        case autoDetect = ""
        case europe = "NL"
        case northAmerica = "US"
        case southAmerica = "BR"
        case asia = "JP"
        case oceania = "AU"
        case chineseDominion = "CN"

        /// The region the site calls `englishName` in the paragraph above the list.
        public init?(englishName: String) {
            guard let region = Self.allCases.first(where: { $0.englishName == englishName }) else { return nil }
            self = region
        }

        public var englishName: String {
            switch self {
            case .autoDetect: "Auto-Detect"
            case .europe: "Europe"
            case .northAmerica: "North America"
            case .southAmerica: "South America"
            case .asia: "Asia"
            case .oceania: "Oceania"
            case .chineseDominion: "Chinese Dominion"
            }
        }
    }
}

extension EhSetting.SiteOption {
    /// The H@H region this option is, when its value and name are one the app knows.
    public var hahRegion: EhSetting.HahRegion? {
        EhSetting.HahRegion(rawValue: value).flatMap { $0.englishName == text ? $0 : nil }
    }
}

extension EhSetting {
    /// The detected region, matched by its name.
    public var detectedRegionValue: HahRegion? {
        HahRegion(englishName: detectedRegion)
    }
}
