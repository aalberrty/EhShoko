import EhModels

extension EhSetting.HahRegion {
    var localizedName: String {
        switch self {
        case .autoDetect: L10n.Localizable.Enum.HahRegion.Name.autoDetect
        case .europe: L10n.Localizable.Enum.HahRegion.Name.europe
        case .northAmerica: L10n.Localizable.Enum.HahRegion.Name.northAmerica
        case .southAmerica: L10n.Localizable.Enum.HahRegion.Name.southAmerica
        case .asia: L10n.Localizable.Enum.HahRegion.Name.asia
        case .oceania: L10n.Localizable.Enum.HahRegion.Name.oceania
        case .chineseDominion: L10n.Localizable.Enum.HahRegion.Name.chineseDominion
        }
    }
}
