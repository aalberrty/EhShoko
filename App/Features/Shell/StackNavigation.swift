import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Route Destination

/// Maps a `Route` to its unprefixed part switch wrapper so routing never names a per-design view.
struct RouteDestination: View {
    let route: Route

    var body: some View {
        switch route {
        case .galleryList(.favorites):
            LibraryScreen()
        case .galleryList(let kind):
            GalleryListScreen(context: .place(kind))
        case .search(let keyword):
            GalleryListScreen(
                context: ListContext(kind: .search(keyword: keyword, recordsHistory: false), title: keyword)
            )
        case .typedSearch(let keyword):
            GalleryListScreen(
                context: ListContext(kind: .search(keyword: keyword, recordsHistory: true), title: keyword)
            )
        case .listSearch(let scope, let keyword):
            GalleryListScreen(context: ListContext(kind: .scopedSearch(scope, keyword: keyword), title: keyword))
        case .favoritesFolder(let route):
            LibraryFolderScreen(route: route)
        case .detail(let gallery, let intent, let origin):
            GalleryPage(gallery: gallery, intent: intent)
                .zoomDestination(origin.zoomID(gid: gallery.gid))
        case .detailChild(let route):
            GalleryChildScreen(route: route)
        case .settings(let route):
            SettingsDestination(route: route)
        }
    }
}

// MARK: - Routed & Place-Rooted Stacks

struct RoutedStack<Root: View>: View {
    @Bindable var router: StackRouter
    @ViewBuilder var root: Root

    var body: some View {
        NavigationStack(path: $router.path) {
            root
                .stackScreen(nil, on: router)
                .navigationDestination(for: Route.self) { route in
                    RouteDestination(route: route)
                        .stackScreen(route, on: router)
                }
                .hidesTabBarOnGalleries(router)
        }
        .environment(router)
    }
}

/// Detail column stack for Ledger's split view; shares the same `StackRouter` path across
/// collapsed and expanded states (`ListColumnRoot`) so rotation never rebuilds or pops screens.
struct PlaceRootedStack: View {
    let router: StackRouter
    let isCollapsed: Bool
    var rootBesideSidebarButton = false
    let fallback: Route
    let columnWidth: (CGFloat) -> Void

    @State private var root = ListColumnRoot()

    var body: some View {
        let base = root.root(of: router.path, isCollapsed: isCollapsed)
        let shown = base ?? (root.holdsFallback(under: router.path, isCollapsed: isCollapsed) ? fallback : nil)
        NavigationStack(path: pushed(over: base)) {
            Group {
                if let shown {
                    RouteDestination(route: shown)
                        .stackScreen(base, on: router)
                        .id(shown)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { columnWidth($0) }
            .titleBesideSidebarButton(rootBesideSidebarButton)
            .navigationDestination(for: Route.self) { route in
                RouteDestination(route: route)
                    .stackScreen(route, on: router)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { columnWidth($0) }
            }
            .hidesTabBarOnGalleries(router)
        }
        .environment(router)
        .onChange(of: RootForm(first: router.path.first, isCollapsed: isCollapsed), initial: true) {
            if isCollapsed, let path = root.pathAfterCollapse(router.path, fallback: fallback) {
                router.path = path
            }
            root.settle(path: router.path, isCollapsed: isCollapsed)
        }
    }

    private func pushed(over base: Route?) -> Binding<[Route]> {
        Binding(
            get: { base == nil ? router.path : Array(router.path.dropFirst()) },
            set: { router.path = (base.map { [$0] } ?? []) + $0 }
        )
    }
}

private nonisolated struct RootForm: Equatable {
    let first: Route?
    let isCollapsed: Bool
}

extension View {
    /// Wraps Ledger's Index in the split-view sidebar without altering view identity on collapse/expand.
    func leadingColumnScreen(on router: StackRouter, isStackRoot: Bool) -> some View {
        modifier(LeadingColumnScreen(router: router, isStackRoot: isStackRoot))
    }

    func tabsAccountButton() -> some View {
        modifier(AccountButtonItem(bar: .tabs))
    }

    func startAccountButton() -> some View {
        modifier(AccountButtonItem(bar: .command))
    }
}

private struct LeadingColumnScreen: ViewModifier {
    let router: StackRouter
    let isStackRoot: Bool

    func body(content: Content) -> some View {
        content
            .chromeScreen(nil)
            .transformEnvironment(\.chromeReserve) { if !isStackRoot { $0 = 0 } }
            .transformPreference(ChromeKey.self) { if !isStackRoot { $0 = [] } }
            .modifier(TabsBarLegacyAccessory(isAllowed: isStackRoot))
            .environment(router)
    }
}

private extension View {
    func stackScreen(_ route: Route?, on router: StackRouter) -> some View {
        modifier(StackScreen(route: route, router: router))
    }

    /// Always hides the tab bar from the stack root (never destinations) so bar + accessory
    /// return together in one frame after Back.
    func hidesTabBarOnGalleries(_ router: StackRouter) -> some View {
        toolbarVisibility(router.hidesBrowseChrome ? .hidden : .automatic, for: .tabBar)
    }
}

private struct StackScreen: ViewModifier {
    let route: Route?
    let router: StackRouter

    func body(content: Content) -> some View {
        content
            .chromeScreen(route)
            .modifier(TabsBarLegacyAccessory(isAllowed: route?.hidesBrowseChrome != true))
            // Re-inject `router` on every screen: NavigationSplitView hosts pushed destinations
            // outside the wrapper around NavigationStack.
            .environment(router)
    }
}

// MARK: - Stack Hosts & Leading Column

struct StackHost<Root: View, Bar: View>: View {
    let router: StackRouter
    let hasBar: Bool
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
    init(router: StackRouter, @ViewBuilder root: () -> Root) {
        self.init(router: router, hasBar: false, root: root) { _, _ in EmptyView() }
    }
}

/// Home stack host. Chooses `LeadingColumnHost` strictly from `StartStructure.hasLeadingColumn`,
/// NEVER from size class — swapping hosts on rotation tears down the stack and any open reader.
struct HomeStackHost<Bar: View>: View {
    let router: StackRouter
    let hasBar: Bool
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

/// Ledger's split view (`NavigationSplitView`) wrapped in `BottomChrome` so chrome stays
/// inset past the Index column and survives collapse/expand without recreating screens.
private struct LeadingColumnHost<Bar: View>: View {
    let router: StackRouter
    let hasBar: Bool
    let isCovered: Bool
    let bar: (BarControl?, @escaping (BarAction) -> Void) -> Bar

    @State private var visibility = NavigationSplitViewVisibility.all
    @State private var box = LeadingColumnBox()
    @State private var output = LeadingColumnOutput()
    @Environment(\.chrome) private var chrome
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass

    /// Collapsed unless regular×regular; large phones in landscape stay collapsed.
    private var isCollapsed: Bool {
        !StartStructure.leadingColumnFits(width: sizeClass, height: heightClass)
    }

    var body: some View {
        BottomChrome(
            router: router, hasBar: hasBar,
            leadingInset: isCollapsed ? 0 : output.listInset,
            isCovered: isCovered || (!isCollapsed && output.isColumnOverList),
            content: { columns },
            bar: bar
        )
        .opensGalleries(on: router)
        .environment(\.chrome, columnChrome(isLeadingColumn: false))
        .onChange(of: !isCollapsed && visibility == .detailOnly, initial: true) { _, isHidden in
            router.isLeadingColumnHidden = isHidden
        }
        .onChange(of: isCollapsed) { _, isCollapsed in
            if isCollapsed {
                box.layout = LeadingColumnLayout()
                syncOutput()
                visibility = .all
            } else {
                let change = box.layout.measured(split: box.splitWidth)
                syncOutput()
                apply(change)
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
            PlaceRootedStack(
                router: router,
                isCollapsed: isCollapsed,
                rootBesideSidebarButton: !isCollapsed && chrome.bar == .tabs && visibility == .detailOnly,
                fallback: .galleryList(.frontpage),
                columnWidth: { width in measure(width) { $0.measured(list: $1) } }
            )
        }
        // Force `.compact` when collapsed so large phones in landscape stay single-column.
        .environment(\.horizontalSizeClass, isCollapsed ? .compact : sizeClass)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            box.splitWidth = width
            measure(width) { $0.measured(split: $1) }
        }
        .onSidePaneWidthChange { width in
            measure(width) { $0.sidePane(width: $1) }
        }
    }

    private func measure(
        _ width: CGFloat, _ change: (inout LeadingColumnLayout, CGFloat) -> LeadingColumnVisibility?
    ) {
        guard !isCollapsed else { return }
        let visibilityChange = change(&box.layout, width)
        syncOutput()
        apply(visibilityChange)
    }

    private func syncOutput() {
        let next = LeadingColumnOutput(box.layout)
        if next != output { output = next }
    }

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

    private var userVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { visibility },
            set: { new in
                guard !isCollapsed, new != visibility else { return }
                visibility = new
                box.layout.userChose(isShown: new == .all || new == .doubleColumn)
                syncOutput()
            }
        )
    }

    private func columnChrome(isLeadingColumn: Bool) -> ChromeContext {
        guard !isCollapsed else { return chrome }
        let continueIsInChrome = !isLeadingColumn && chrome.bar == .tabs && visibility == .detailOnly
        return ChromeContext(bar: chrome.bar, continueIsInChrome: continueIsInChrome, isLeadingColumn: isLeadingColumn)
    }
}

/// Non-observable layout box so `LeadingColumnHost.body` only invalidates when derived output changes.
private final class LeadingColumnBox {
    var layout = LeadingColumnLayout()
    var splitWidth: CGFloat = 0
}

private nonisolated struct LeadingColumnOutput: Equatable {
    var listInset: CGFloat = 0
    var isColumnOverList = false

    init(_ layout: LeadingColumnLayout = LeadingColumnLayout()) {
        listInset = layout.listInset
        isColumnOverList = layout.isColumnOverList
    }
}

private struct AccountButtonItem: ViewModifier {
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
