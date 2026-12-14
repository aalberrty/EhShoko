import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// A browse stack with what goes around it, in the order the spikes found: the stack, the
/// bottom chrome's host around it, the side pane around the host. `TabsShell` puts one in
/// every tab, and the side pane around the tab view instead; `CommandShell` has one, with the
/// command bar.
struct StackHost<Root: View, Bar: View>: View {
    let router: StackRouter
    let hasBar: Bool
    /// Something is drawn over the stack: the command bar's search surface.
    var isCovered = false
    @ViewBuilder var root: Root
    @ViewBuilder var bar: (BarControl?, @escaping (BarAction) -> Void) -> Bar

    var body: some View {
        BottomChrome(
            router: router, hasBar: hasBar, isCovered: isCovered,
            content: { RoutedStack(router: router) { root } },
            bar: bar
        )
        .opensGalleries(on: router)
    }
}

extension StackHost where Bar == EmptyView {
    /// A stack with no bar of its own: a tab's.
    init(router: StackRouter, @ViewBuilder root: () -> Root) {
        self.init(router: router, hasBar: false, root: root) { _, _ in EmptyView() }
    }
}

/// The `home` stack, whose root is the first screen: under `tabs` the Home tab, under
/// `command` the only stack.
///
/// The first screen decides whether there is a leading column (`README.md` section 5.8,
/// rule 2). Ledger's Index is the system sidebar of a split view, and then the chrome's host
/// and the side pane go around the whole split view (`spikes/S5.md`). That host is the same
/// in every container: where the columns have no room the split view is collapsed, the Index
/// is the stack's root and the list is pushed over it, as on a phone. Which host it is never
/// follows the size class: a host that is replaced when the width class changes takes every
/// screen of the stack with it, and whatever one of them presents (a large phone turned on its
/// side under the reader lost the reader).
struct HomeStackHost<Bar: View>: View {
    let router: StackRouter
    let hasBar: Bool
    /// Something is drawn over the stack: the command bar's search surface.
    var isCovered = false
    @ViewBuilder var bar: (BarControl?, @escaping (BarAction) -> Void) -> Bar

    @Environment(SettingsStore.self) private var settings

    var body: some View {
        if StartStructure.hasLeadingColumn(settings) {
            LeadingColumnHost(router: router, hasBar: hasBar, isCovered: isCovered, bar: bar)
        } else {
            StackHost(
                router: router, hasBar: hasBar, isCovered: isCovered,
                root: { StartScreen().tabsAccountButton() },
                bar: bar
            )
        }
    }
}

extension HomeStackHost where Bar == EmptyView {
    init(router: StackRouter) {
        self.init(router: router, hasBar: false) { _, _ in EmptyView() }
    }
}

/// The first screen as the sidebar column of a split view, the list of the current place
/// beside it, and the gallery's side pane beside that: Ledger's three columns. Where they have
/// no room (`StartStructure.leadingColumnFits`) the split view is collapsed and shows one
/// column at a time: the Index, and the list's stack over it.
///
/// The split view keeps the screens of both columns, with their state and whatever they
/// present, when it collapses and when it expands; only what the two forms draw differently
/// follows `isCollapsed`, and none of it with an `if` around a column's content.
private struct LeadingColumnHost<Bar: View>: View {
    let router: StackRouter
    let hasBar: Bool
    let isCovered: Bool
    let bar: (BarControl?, @escaping (BarAction) -> Void) -> Bar

    @State private var visibility = NavigationSplitViewVisibility.all
    /// Where the list column starts, and the column's visibility when the list loses the room
    /// beside it (`LeadingColumnLayout`, in the package with its tests).
    @State private var layout = LeadingColumnLayout()
    /// The split view's width, known while it is collapsed too.
    @State private var splitWidth: CGFloat = 0
    @Environment(\.chrome) private var chrome
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass

    /// The split view shows one column at a time. The size classes say so, never the width
    /// (which changes continuously while a window is dragged) nor the column's visibility
    /// (which stays "shown" while collapsed).
    private var isCollapsed: Bool { !StartStructure.leadingColumnFits(width: sizeClass, height: heightClass) }

    var body: some View {
        BottomChrome(
            router: router, hasBar: hasBar,
            leadingInset: isCollapsed ? 0 : layout.listInset,
            // The column lies over the list, and the list's chrome would show through its glass.
            isCovered: isCovered || (!isCollapsed && layout.isColumnOverList),
            content: { columns },
            bar: bar
        )
        .opensGalleries(on: router)
        .environment(\.chrome, columnChrome(isLeadingColumn: false))
        .onChange(of: !isCollapsed && visibility == .detailOnly, initial: true) { _, isHidden in
            router.isLeadingColumnHidden = isHidden
        }
        // Each time the columns come to stand side by side they start as at launch: the Index
        // shown, nothing measured but the split view. What was measured before belongs to
        // another window size.
        .onChange(of: isCollapsed) { _, isCollapsed in
            if isCollapsed {
                layout = LeadingColumnLayout()
                visibility = .all
            } else {
                apply(layout.measured(split: splitWidth))
            }
        }
        .onDisappear { router.isLeadingColumnHidden = false }
    }

    private var columns: some View {
        NavigationSplitView(columnVisibility: userVisibility, preferredCompactColumn: compactColumn) {
            StartScreen()
                .tabsAccountButton()
                .environment(\.chrome, columnChrome(isLeadingColumn: true))
                .leadingColumnScreen(on: router, isStackRoot: isCollapsed)
                .navigationSplitViewColumnWidth(StartStructure.leadingColumnWidth)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    measure(width) { $0.measured(column: $1) }
                }
        } detail: {
            // Widths, not positions: the system moves a column without a new layout of what is
            // in it, but a column that changes width lays out its top screen again.
            PlaceRootedStack(
                router: router,
                isCollapsed: isCollapsed,
                rootBesideSidebarButton: !isCollapsed && chrome.bar == .tabs && visibility == .detailOnly,
                fallback: .galleryList(.frontpage),
                columnWidth: { width in measure(width) { $0.measured(list: $1) } }
            )
        }
        // The system collapses a split view by the width class alone; a large phone on its
        // side stays collapsed.
        .environment(\.horizontalSizeClass, isCollapsed ? .compact : sizeClass)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            splitWidth = width
            measure(width) { $0.measured(split: $1) }
        }
        // Before the pane takes its room: hidden in the update that opens the pane, the Index
        // is never laid over the list for a layout.
        .onSidePaneWidthChange { width in measure(width) { $0.sidePane(width: $1) } }
    }

    /// A width handed to the columns' layout rules, which hold only while the columns stand
    /// side by side: collapsed, the one column is as wide as the split view, which those rules
    /// would take for the Index laid over the list.
    private func measure(
        _ width: CGFloat, _ change: (inout LeadingColumnLayout, CGFloat) -> LeadingColumnVisibility?
    ) {
        guard !isCollapsed else { return }
        apply(change(&layout, width))
    }

    /// Which column is on top while the split view is collapsed: the Index until something is
    /// on the path, as the stack's root is on a phone. The system writes it when the user goes
    /// back from the list to the Index, by the button or the swipe.
    private var compactColumn: Binding<NavigationSplitViewColumn> {
        Binding(
            get: { router.path.isEmpty ? .sidebar : .detail },
            set: { column in
                if isCollapsed, column == .sidebar, !router.path.isEmpty { router.popToRoot() }
            }
        )
    }

    private func apply(_ change: LeadingColumnVisibility?) {
        switch change {
        case .shown: visibility = .all
        case .hidden: visibility = .detailOnly
        case nil: break
        }
    }

    /// The column's visibility, as the user changes it with the sidebar button or by
    /// dismissing the column laid over the list.
    private var userVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { visibility },
            set: { new in
                // Collapsed, there is no column to show or hide, and no choice of the user's.
                guard !isCollapsed, new != visibility else { return }
                visibility = new
                layout.userChose(isShown: new == .all || new == .doubleColumn)
            }
        )
    }

    /// The column keeps Continue while it shows; while it is hidden, the tab bar's Continue is
    /// on for the list beside it, as for any other first screen. Collapsed, both columns are
    /// screens of one stack, in the surroundings the shell gave it.
    private func columnChrome(isLeadingColumn: Bool) -> ChromeContext {
        guard !isCollapsed else { return chrome }
        let continueIsInChrome = !isLeadingColumn && chrome.bar == .tabs && visibility == .detailOnly
        return ChromeContext(bar: chrome.bar, continueIsInChrome: continueIsInChrome, isLeadingColumn: isLeadingColumn)
    }
}

// MARK: The account button

extension View {
    /// The entry to Settings on a root screen under `tabs`: Home, Watched and Library. The
    /// shell adds it around whatever part draws the root, so it is there for every design.
    /// Under `command` it adds nothing: Settings is in the place menu.
    func tabsAccountButton() -> some View {
        modifier(AccountButtonItem(bar: .tabs))
    }

    /// For a first screen that keeps an account button of its own under `command`: Shelf's
    /// Home and Ledger's Index. Under `tabs` it adds nothing: the shell has added one.
    func startAccountButton() -> some View {
        modifier(AccountButtonItem(bar: .command))
    }
}

private struct AccountButtonItem: ViewModifier {
    /// The bar under which this adds the button.
    let bar: BarStyle

    @Environment(\.chrome) private var chrome
    @Environment(AppRouter.self) private var appRouter

    func body(content: Content) -> some View {
        if chrome.bar == bar {
            content.toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.Localizable.Shell.Account.button, systemImage: "person.crop.circle") {
                        appRouter.presentSettings()
                    }
                }
            }
        } else {
            content
        }
    }
}
