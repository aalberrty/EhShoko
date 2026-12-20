import EhFeatures
import SwiftUI

/// The accessory and when it is on. Its own modifier, so that a push or a pop in the selected
/// stack runs this body and not the tab view's.
///
/// The modifier is always applied and only switched: adding or removing it with an `if`
/// rebuilds every tab.
struct TabsBarAccessoryHost: ViewModifier {
    let router: AppRouter
    let hasLeadingColumn: Bool

    @Environment(ContinueModel.self) private var continueModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass

    func body(content: Content) -> some View {
        content.tabAccessory(isEnabled: isEnabled) {
            TabsBarAccessory()
        }
    }

    private var isEnabled: Bool {
        TabAccessoryKind.usesSystemAccessory && continueModel.first != nil && router.showsContinue(
            in: router.selectedTab,
            hasLeadingColumn: hasLeadingColumn
                && StartStructure.leadingColumnFits(width: sizeClass, height: heightClass)
        )
    }
}

extension AppRouter {
    /// Whether the screen on top in `tab` has room for Continue above the tab bar. Hiding the
    /// bar does not hide its accessory, so a gallery page switches it off here. Off beside a
    /// side gallery, and while the Index column shows, which has Continue itself.
    ///
    /// Off on the search surface too, the Search tab's root: its field bar is already a bar
    /// above the tab bar, and a third row between the two takes the room the suggestions
    /// have. Results pushed over the surface are a list like any other and have it.
    func showsContinue(in tab: AppTab, hasLeadingColumn: Bool) -> Bool {
        let stack = stack(for: tab)
        guard !stack.hidesBrowseChrome, stack.sideGallery == nil else { return false }
        return switch tab {
        case .home: !hasLeadingColumn || stack.isLeadingColumnHidden
        case .search: !stack.isAtRoot
        case .watched, .top, .library: true
        }
    }
}
