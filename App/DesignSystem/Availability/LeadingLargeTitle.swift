import SwiftUI

extension EnvironmentValues {
    /// The split view's sidebar button is on this screen's bar, in front of its title: the
    /// root screen of the list column while Ledger's Index is hidden under the tab bar.
    @Entry var titleIsBesideSidebarButton = false

    /// The tab bar floats in this screen's navigation bar row, as an iPad's does at regular
    /// width and height, and the bar keeps no place there for a title of the bar's own row.
    /// Set by the tabs bar on its tabs' stacks (`TabsBarStack`). `leadingLargeTitle(_:)` and
    /// Wall's list title (`WallListChrome`) read it.
    @Entry var titleSharesRowWithTabBar = false
}

extension View {
    /// Marks a split view's detail root whose bar holds the sidebar button.
    func titleBesideSidebarButton(_ isBeside: Bool) -> some View {
        environment(\.titleIsBesideSidebarButton, isBeside)
    }

    /// `title` as the screen's title, large and leading in the bar's own row (`inlineLarge`)
    /// wherever the bar has that row to itself.
    ///
    /// On an iPad the tab bar floats in the navigation bar's top row of the screens in its tabs,
    /// and there the bar draws neither an inline nor an inline large title (the tab view does so
    /// for every tab, the side pane around it or not):
    /// - iOS 26 moves a title item (`ToolbarItemPlacement.title`) to a row of its own under the
    ///   tab bar, leading, and puts it where the inline large title is on a bar of its own. So
    ///   there the title is that item. The system's own large mode would show the title faded
    ///   under the scroll edge effect of a bar pinned under it. Only there: on a bar of its own
    ///   iOS 27 draws its inline large title as well as the item, and a phone showed the title
    ///   twice (I39).
    /// - iOS 18 centres a title item under the tab bar. There the title takes the standard
    ///   large mode wherever the tab bar shares its row (`titleSharesRowWithTabBar`) or a split
    ///   view's sidebar button stands in front of it (`titleBesideSidebarButton`), where an
    ///   inline large title is laid out from the bar's leading edge, under the button; the bar
    ///   draws the large title in a row below.
    func leadingLargeTitle(_ title: String) -> some View {
        modifier(LeadingLargeTitle(title: title))
    }
}

private struct LeadingLargeTitle: ViewModifier {
    let title: String

    @Environment(\.titleIsBesideSidebarButton) private var isBeside
    @Environment(\.titleSharesRowWithTabBar) private var sharesRow

    func body(content: Content) -> some View {
        // The system is the process's, so this `if` never rebuilds the screen; the mode is one
        // modifier with a computed value for the same reason.
        if #available(iOS 26, *) {
            content
                // Under the tab bar the item draws it; the title stays for Back, the app
                // switcher and the bar's accessibility.
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inlineLarge)
                .toolbar {
                    if sharesRow {
                        ToolbarItem(placement: .title) {
                            Text(title)
                                .font(.largeTitle.bold())
                                .lineLimit(1)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
        } else {
            content
                .navigationTitle(title)
                .toolbarTitleDisplayMode(isBeside || sharesRow ? .large : .inlineLarge)
        }
    }
}
