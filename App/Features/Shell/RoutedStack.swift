import EhFeatures
import SwiftUI

/// A `NavigationStack` bound to a `StackRouter`, with what every stack needs
/// (`Design/designs/README.md` section 6): the route destination map, the router in every
/// screen's environment, and each screen stamped for the bottom chrome's host.
///
/// It is not the host: `BottomChrome` goes around it, or around the split view that holds it,
/// and the side pane around that (`StackHost`).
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

/// The list column of Ledger's split view (`spikes/S5.md` section 4): the same router as
/// under any other first screen, drawn differently. The Index is the split view's sidebar, so
/// the first route's screen (a place's list) is this stack's root and only the routes after it
/// are pushed. Collapsed, the system shows this stack over the Index, and the screens are in
/// the order they are in a plain stack: the Index, the place's list, what was pushed over it.
/// The router's path is the same in both forms and so is this stack's (`ListColumnRoot`), so
/// nothing is converted or built again when the split view collapses or expands.
struct PlaceRootedStack: View {
    let router: StackRouter
    /// The split view shows one column at a time.
    let isCollapsed: Bool
    /// The split view's sidebar button is on the root screen's bar, beside its title: the
    /// Index is hidden under the tab bar.
    var rootBesideSidebarButton = false
    /// The root beside the Index while no place is on the path: the list to open on.
    let fallback: Route
    /// Told the column's width by each of its screens as it is laid out. The split view hosts
    /// pushed screens outside the stack, so the stack itself is not laid out again when the
    /// column changes width under them.
    let columnWidth: (CGFloat) -> Void

    @State private var root = ListColumnRoot()

    var body: some View {
        let base = root.root(of: router.path, isCollapsed: isCollapsed)
        let shown = base ?? (root.holdsFallback(under: router.path, isCollapsed: isCollapsed) ? fallback : nil)
        NavigationStack(path: pushed(over: base)) {
            Group {
                if let shown {
                    // The fallback list is its place's screen: when its route comes onto the
                    // path, by the Index's row or as the split view collapses, it stays.
                    RouteDestination(route: shown)
                        .stackScreen(base, on: router)
                        // Another place is another screen, with its own models.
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
                // The list shown beside the Index is on top now: the path says so, as it
                // does on a phone, and Back leads to the Index.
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

/// What the form of the list column's stack is settled from.
nonisolated private struct RootForm: Equatable {
    let first: Route?
    let isCollapsed: Bool
}

extension View {
    /// Around Ledger's Index as the sidebar of the split view. Collapsed, the Index is the root
    /// of the one stack and is a screen like any other root; beside the list it is no screen of
    /// the stack: it keeps no room for the chrome, which starts past it, and declares nothing.
    func leadingColumnScreen(on router: StackRouter, isStackRoot: Bool) -> some View {
        modifier(LeadingColumnScreen(router: router, isStackRoot: isStackRoot))
    }
}

private struct LeadingColumnScreen: ViewModifier {
    let router: StackRouter
    let isStackRoot: Bool

    func body(content: Content) -> some View {
        // One form of view for both, so the Index is not built again when the split view
        // collapses or expands.
        content
            .chromeScreen(nil)
            .transformEnvironment(\.chromeReserve) { if !isStackRoot { $0 = 0 } }
            .transformPreference(ChromeKey.self) { if !isStackRoot { $0 = [] } }
            .modifier(TabsBarLegacyAccessory(isAllowed: isStackRoot))
            .environment(router)
    }
}

private extension View {
    /// Around every screen of a stack.
    func stackScreen(_ route: Route?, on router: StackRouter) -> some View {
        modifier(StackScreen(route: route, router: router))
    }

    /// The tab bar is hidden from the stack's root, according to the top route, never by the
    /// destination: the bar and its accessory then come back in the same frame after Back
    /// (`spikes/S3.md` section 3). Under `command` there is no tab bar and this does nothing.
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
            // Outside the screen's own insets, on the screens that keep the tab bar.
            .modifier(TabsBarLegacyAccessory(isAllowed: route?.hidesBrowseChrome != true))
            // On the screen as well as on the stack: a split view hosts pushed screens outside
            // whatever wraps the stack, and a screen without its router crashes.
            .environment(router)
    }
}
