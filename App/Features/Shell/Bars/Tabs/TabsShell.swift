import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// The `tabs` bar shell: system `TabView` with five stacks, Continue accessory, and an outer
/// `SidePane` wrapping the entire `TabView` (never inside a tab).
struct TabsShell: View {
    let model: AppModel

    @State private var searchScope = TabsBarSearchScope()
    /// Owned strictly by `TabsShell` and passed directly (never via `EnvironmentValues`, which
    /// outlives a destroyed `TabView` when switching bars and would leak `TabsBar*` objects).
    @State private var library = TabsBarLibrarySwitch()
    @Environment(AccountSession.self) private var accountSession
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let router = model.router
        let hasLeadingColumn = StartStructure.hasLeadingColumn(settings)
        TabView(selection: selection) {
            Tab(L10n.Localizable.TabItem.Title.home, systemImage: "house", value: AppTab.home) {
                HomeStackHost(router: router.home)
                    .modifier(TabsBarStack(tab: .home))
            }
            Tab(L10n.Localizable.Shell.Tab.watched, systemImage: "eye", value: AppTab.watched) {
                StackHost(router: router.watched) {
                    GalleryListScreen(context: .place(.watched)).tabsAccountButton()
                }
                .modifier(TabsBarStack(tab: .watched))
            }
            Tab(L10n.Localizable.Shell.Tab.top, systemImage: "chart.bar", value: AppTab.top) {
                StackHost(router: router.top) {
                    GalleryListScreen(context: .top).tabsAccountButton()
                }
                .modifier(TabsBarStack(tab: .top))
            }
            Tab(L10n.Localizable.Shell.Tab.library, systemImage: "books.vertical", value: AppTab.library) {
                StackHost(router: router.library) {
                    TabsBarLibraryTab(library: library).tabsAccountButton()
                }
                .modifier(TabsBarStack(tab: .library))
            }
            Tab(value: AppTab.search, role: .search) {
                StackHost(router: router.search) {
                    TabsBarSearchTab(scopeBox: searchScope)
                }
                .modifier(TabsBarStack(tab: .search))
                .environment(\.tabsBarHoldsSearchSurface, true)
            }
        }
        .modifier(TabsBarStyle(hasLeadingColumn: hasLeadingColumn))
        .modifier(TabsBarAccessoryHost(router: router, hasLeadingColumn: hasLeadingColumn))
        .tabBarMinimizesOnScroll()
        .modifier(TabsBarSidePane(router: router))
        .environment(\.tabsBarKeepsLegacyAccessory, true)
        .environment(\.showLibraryHistory, TabsBarHistoryOpener(router: router, library: library))
        .background { TabsBarReselectionFeedback(model: model) }
    }

    private var selection: Binding<AppTab> {
        Binding(
            get: { model.router.selectedTab },
            set: { tab in
                let current = model.router.selectedTab
                if tab == .search, current != .search {
                    searchScope.scope = scope(from: current)
                }
                model.selectTab(tab)
            }
        )
    }

    private func scope(from tab: AppTab) -> SearchScope {
        guard accountSession.isLoggedIn else { return .everywhere }
        return switch tab {
        case .library: library.segment == .favorites ? .favorites : .everywhere
        case .watched: .watched
        case .home, .top, .search: .everywhere
        }
    }
}

/// Isolated observable box so switching to Search never rebuilds all 5 `Tab` definitions in `TabsShell`.
@Observable
private final class TabsBarSearchScope {
    var scope: SearchScope = .everywhere
}

private struct TabsBarSearchTab: View {
    let scopeBox: TabsBarSearchScope
    @Environment(AccountSession.self) private var accountSession

    var body: some View {
        SearchSurface(scope: accountSession.isLoggedIn ? scopeBox.scope : .everywhere)
            .onChange(of: accountSession.isLoggedIn) { _, isLoggedIn in
                if !isLoggedIn { scopeBox.scope = .everywhere }
            }
    }
}

private struct TabsBarReselectionFeedback: View {
    let model: AppModel

    var body: some View {
        Color.clear
            .sensoryFeedback(.impact(flexibility: .soft), trigger: model.tabReselectionFeedback)
    }
}

/// Separate modifier around `TabView` so tab switches do not re-evaluate `TabsShell.body`.
private struct TabsBarSidePane: ViewModifier {
    let router: AppRouter

    func body(content: Content) -> some View {
        content.holdsSidePane(of: router.selectedStack)
    }
}

/// Chosen strictly from settings (never width) because switching tab view styles rebuilds every tab.
private struct TabsBarStyle: ViewModifier {
    let hasLeadingColumn: Bool

    func body(content: Content) -> some View {
        if hasLeadingColumn {
            content.tabViewStyle(.tabBarOnly)
        } else {
            content.tabViewStyle(.sidebarAdaptable)
        }
    }
}

// MARK: - Per-Tab Stack Modifiers

extension EnvironmentValues {
    @Entry var tabsBarRootReselections = 0
}

struct TabsBarStack: ViewModifier {
    let tab: AppTab
    @Environment(AppRouter.self) private var appRouter

    func body(content: Content) -> some View {
        content
            .environment(\.tabsBarRootReselections, appRouter.rootReselectionCount(for: tab))
            .modifier(TabsBarHiding(tab: tab))
            .modifier(TabsBarLegacyEdgeReader(tab: tab))
            .modifier(TabsBarTitleRow())
    }
}

private struct TabsBarTitleRow: ViewModifier {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height

    func body(content: Content) -> some View {
        content.environment(\.titleSharesRowWithTabBar, width == .regular && height == .regular)
    }
}

/// Hides the tab bar from the tab root on iOS 26.0 ONLY where `RoutedStack`'s inner request can be
/// dropped; MUST NOT run on iOS 18 (where duplicate visibility requests fight and hang layout).
private struct TabsBarHiding: ViewModifier {
    let tab: AppTab
    @Environment(AppRouter.self) private var appRouter

    func body(content: Content) -> some View {
        if TabAccessoryKind.isIOS26_0 {
            content.toolbarVisibility(
                appRouter.stack(for: tab).hidesBrowseChrome ? .hidden : .automatic, for: .tabBar
            )
        } else {
            content
        }
    }
}

// MARK: - Library Tab Switch

nonisolated enum TabsBarLibrarySegment: Hashable, Sendable {
    case favorites
    case history
}

/// Owned by `TabsShell` (never stored in `EnvironmentValues`) to prevent leaks across bar switches.
@Observable
final class TabsBarLibrarySwitch {
    var segment = TabsBarLibrarySegment.favorites
    @ObservationIgnored private(set) lazy var favorites = FavoritesModel()
    @ObservationIgnored private(set) lazy var history = HistoryModel()
}

nonisolated struct TabsBarHistoryOpener: Equatable {
    private weak var router: AppRouter?
    private weak var library: TabsBarLibrarySwitch?

    init(router: AppRouter?, library: TabsBarLibrarySwitch?) {
        self.router = router
        self.library = library
    }

    @MainActor
    @discardableResult
    func callAsFunction() -> Bool {
        guard let router, let library else { return false }
        library.segment = .history
        router.library.popToRoot()
        router.library.closeSidePane()
        if router.selectedTab != .library {
            router.select(.library)
        }
        return true
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.router === rhs.router && lhs.library === rhs.library
    }
}

extension EnvironmentValues {
    @Entry var showLibraryHistory = TabsBarHistoryOpener(router: nil, library: nil)
}

struct TabsBarLibraryTab: View {
    let library: TabsBarLibrarySwitch

    var body: some View {
        Group {
            switch library.segment {
            case .favorites: LibraryScreen(model: library.favorites)
            case .history: GalleryListScreen(context: .place(.history, heading: .screen), history: library.history)
            }
        }
        .leadingLargeTitle(L10n.Localizable.Shell.Tab.library)
        .topBar {
            TabsBarLibraryPicker(library: library)
        }
    }
}

private struct TabsBarLibraryPicker: View {
    @Bindable var library: TabsBarLibrarySwitch
    private static let maximumWidth: CGFloat = 420

    var body: some View {
        Picker(L10n.Localizable.Shell.Tab.library, selection: $library.segment) {
            Text(L10n.Localizable.Shell.Library.favorites).tag(TabsBarLibrarySegment.favorites)
            Text(L10n.Localizable.HistoryView.Title.history).tag(TabsBarLibrarySegment.history)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: Self.maximumWidth)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: library.segment)
    }
}
