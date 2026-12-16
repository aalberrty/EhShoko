import EhModels

extension AppIconType {
    var localizedName: String {
        switch self {
        case .default: L10n.Localizable.Enum.AppIconType.Value.default
        }
    }

    var iconSetName: String { alternateIconName ?? "AppIcon" }
}
