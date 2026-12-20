import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

/// More, the cluster's trailing circle: everything the reader offers besides scrubbing. From
/// the button upwards: Auto-play, the reading direction and the reading settings; Live Text
/// and, where two pages can show, the two-page settings; "Retry failed pages" and "Reload all
/// pages"; then the actions of the page on screen.
struct WallReaderMoreMenu: View {
    let model: ReaderModel
    let offersDualPage: Bool

    @Environment(SettingsStore.self) private var settings

    var body: some View {
        // The menu opens upwards from the bottom of the screen. Its order is kept as written,
        // so what is used most is nearest the thumb whichever way the system would sort it.
        ReaderMoreButton(
            size: WallReaderMetrics.clusterHeight, weight: .semibold, maximumTextSize: .accessibilityMedium,
            order: .fixed
        ) { [model, settings, offersDualPage] in
            let groups = ReaderMenuGroups(model: model, settings: settings, offersDualPage: offersDualPage)
            return [
                groups.page(), groups.group([groups.reloadAll, groups.retryFailed]), groups.options(),
                Self.reading(groups)
            ]
        }
    }

    /// The reading settings, the reading direction and Auto-play, each of the last two a menu
    /// of its choices with the current one marked.
    private static func reading(_ groups: ReaderMenuGroups) -> UIMenu {
        let settings = groups.action(
            L10n.Localizable.ReadingView.ToolbarItem.Button.readingSetting, symbol: "gearshape"
        ) { model, _ in model.showSettings() }
        let direction = groups.settings.readingDirection
        // No subtitle naming the current one: with two-line rows the system sized the menu a
        // row short and cut the entry nearest the button.
        let directions = UIMenu(
            title: L10n.Localizable.ReadingSettingView.Title.direction,
            image: UIImage(systemName: direction.symbolName), options: .singleSelection,
            children: ReadingDirection.allCases.map { choice in
                groups.action(choice.localizedName, symbol: choice.symbolName, isOn: choice == direction) { _, settings in
                    settings.readingDirection = choice
                }
            }
        )
        let policy = groups.model.autoPlay
        let autoPlay = UIMenu(
            title: L10n.Localizable.Reader.autoplay, image: UIImage(systemName: "timer"), options: .singleSelection,
            children: ReaderAutoPlayPolicy.allCases.map { choice in
                groups.action(choice.localizedName, isOn: choice == policy) { model, _ in model.setAutoPlay(choice) }
            }
        )
        return groups.group([settings, directions, autoPlay])
    }
}
