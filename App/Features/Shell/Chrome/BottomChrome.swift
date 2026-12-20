import EhFeatures
import SwiftUI
import UIKit

/// Hosts the browse bar or the top screen's dock in one glass container so shapes morph smoothly.
/// Decides once per navigation (only after the top route's preference arrives) and avoids animating
/// hidden chrome transitions behind covers, keyboards, or when staying hidden.
struct BottomChrome<Content: View, Bar: View>: View {
    private let router: StackRouter
    private let hasBar: Bool
    private let leadingInset: CGFloat
    private let isCovered: Bool
    private let content: Content
    private let bar: (BarControl?, @escaping (BarAction) -> Void) -> Bar

    @State private var entriesBox = EntriesBox()
    @State private var top: ChromeEntry?
    /// Increments each time chrome reappears from hidden so the fresh glass group gets a new namespace.
    @State private var appearances = 0
    @State private var isKeyboardUp = false
    @State private var hasBottomSafeArea = false
    @Environment(\.isUnderSidePane) private var isUnderSidePane

    private static var reserve: CGFloat { ActionDock.height - 8 }
    private static var maximumWidth: CGFloat { 560 }

    init(
        router: StackRouter, hasBar: Bool, leadingInset: CGFloat = 0, isCovered: Bool = false,
        @ViewBuilder content: () -> Content,
        @ViewBuilder bar: @escaping (BarControl?, @escaping (BarAction) -> Void) -> Bar
    ) {
        self.router = router
        self.hasBar = hasBar
        self.leadingInset = leadingInset
        self.isCovered = isCovered
        self.content = content()
        self.bar = bar
    }

    private var isHidden: Bool { isCovered || isUnderSidePane }

    var body: some View {
        content
            // A nested host (e.g. a sheet presented from the stack) is not dimmed under the side pane.
            .environment(\.isUnderSidePane, false)
            .onPreferenceChange(ChromeKey.self) { new in
                entriesBox.entries = new
                resolve(new)
            }
            // Stop entries from leaking out to an outer chrome host.
            .transformPreference(ChromeKey.self) { $0 = [] }
            .onChange(of: router.path) { resolve(entriesBox.entries) }
            .environment(\.chromeReserve, isKeyboardUp ? 0 : reserve)
            // Keep animated chrome height changes out of inner Lists to avoid iOS 18 / 26.0 hangs.
            .bottomBarHeightChangesAtOnce(reserve)
            .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.bottom > 0 } action: { hasBottomSafeArea = $0 }
            .overlay(alignment: .bottom) { chrome }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            // Only subscribe to keyboard notifications when this host actually renders chrome,
            // avoiding 5-tab notification fan-out on idle tabs.
            .task(id: watchesKeyboard) {
                guard watchesKeyboard else {
                    isKeyboardUp = false
                    return
                }
                await keyboardShows()
            }
            .task(id: watchesKeyboard) {
                guard watchesKeyboard else { return }
                await keyboardHides()
            }
    }

    private var shown: ChromeShown { Self.shown(for: top, hasBar: hasBar) }
    private var watchesKeyboard: Bool { hasBar || shown != .hidden }

    private static func shown(for entry: ChromeEntry?, hasBar: Bool) -> ChromeShown {
        guard let entry else { return hasBar ? .bar : .hidden }
        if entry.dock != nil { return .dock }
        return hasBar && entry.route?.hidesBrowseChrome != true ? .bar : .hidden
    }

    private var reserve: CGFloat {
        hasBar || shown != .hidden ? Self.reserve : 0
    }

    private func resolve(_ entries: [ChromeEntry]) {
        let route = router.path.last
        guard let entry = entries.last(where: { $0.route == route }), entry != top else { return }
        let wasHidden = shown == .hidden
        let nextShown = Self.shown(for: entry, hasBar: hasBar)
        // Skip animating the first arrival, transitions while hidden behind covers/keyboard,
        // or hidden-to-hidden transitions where no chrome is visible.
        if top == nil || isHidden || isKeyboardUp || (wasHidden && nextShown == .hidden) {
            top = entry
            if wasHidden, nextShown != .hidden { appearances += 1 }
        } else {
            withAnimation(.smooth(duration: 0.4)) {
                top = entry
                if wasHidden, nextShown != .hidden { appearances += 1 }
            }
        }
    }

    private var chrome: some View {
        ZStack {
            if shown != .hidden {
                ChromeShapes(shown: shown, top: top, bar: bar)
                    .frame(maxWidth: Self.maximumWidth)
                    .id(appearances)
                    .transition(.opacity)
            }
        }
        .frame(height: ActionDock.height)
        .padding(.horizontal, 12)
        .padding(.leading, leadingInset)
        // Never animate `leadingInset`: columns have already moved, and overlapping inset animations
        // strand the pill's label at the intermediate position.
        .animation(nil, value: leadingInset)
        .padding(.bottom, hasBottomSafeArea ? -8 : 8)
        .opacity(isKeyboardUp || isHidden ? 0 : 1)
        .animation(.smooth(duration: 0.3), value: isHidden)
        .allowsHitTesting(shown != .hidden && !isKeyboardUp && !isHidden)
        .accessibilityHidden(isHidden || isKeyboardUp || shown == .hidden)
    }

    private func keyboardShows() async {
        let isLocalKey = UIResponder.keyboardIsLocalUserInfoKey
        let shows = NotificationCenter.default.notifications(named: UIResponder.keyboardWillShowNotification)
        for await isLocal in shows.map({ ($0.userInfo?[isLocalKey] as? Bool) ?? true }) where isLocal {
            isKeyboardUp = true
        }
    }

    private func keyboardHides() async {
        let hides = NotificationCenter.default.notifications(named: UIResponder.keyboardWillHideNotification)
        for await _ in hides.map({ _ in true }) {
            isKeyboardUp = false
        }
    }
}

private final class EntriesBox {
    var entries: [ChromeEntry] = []
}

private nonisolated enum ChromeShown: Equatable {
    case bar, dock, hidden
}

private struct ChromeShapes<Bar: View>: View {
    let shown: ChromeShown
    let top: ChromeEntry?
    let bar: (BarControl?, @escaping (BarAction) -> Void) -> Bar

    @Namespace private var glass

    var body: some View {
        GlassGroup(spacing: ActionDock.spacing) {
            ZStack {
                switch shown {
                case .bar:
                    bar(top?.bar) { [actions = top?.barActions] in actions?.perform($0) }
                case .dock:
                    if let dock = top?.dock {
                        ActionDock(content: dock) { [actions = top?.dockActions] in actions?.perform($0) }
                    }
                case .hidden:
                    EmptyView()
                }
            }
            .frame(height: ActionDock.height)
        }
        .environment(\.chromeNamespace, glass)
    }
}

extension BottomChrome where Bar == EmptyView {
    init(router: StackRouter, @ViewBuilder content: () -> Content) {
        self.init(router: router, hasBar: false, content: content) { _, _ in EmptyView() }
    }
}

// MARK: - Chrome Entries & Declarations

/// Non-observable box holding a screen's latest dock handler so `ChromeEntry` stays `Equatable`.
final class DockActions {
    var perform: (DockAction) -> Void = { _ in }
}

final class BarActions {
    var perform: (BarAction) -> Void = { _ in }
}

nonisolated struct ChromeEntry: Equatable {
    var route: Route?
    var dock: DockContent?
    var dockActions: DockActions?
    var bar: BarControl?
    var barActions: BarActions?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.route == rhs.route && lhs.dock == rhs.dock && lhs.dockActions === rhs.dockActions
            && lhs.bar == rhs.bar && lhs.barActions === rhs.barActions
    }
}

nonisolated struct ChromeKey: PreferenceKey {
    static var defaultValue: [ChromeEntry] { [] }

    static func reduce(value: inout [ChromeEntry], nextValue: () -> [ChromeEntry]) {
        value.append(contentsOf: nextValue())
    }
}

extension EnvironmentValues {
    @Entry var chromeReserve: CGFloat = 0
}

extension View {
    func dock(_ content: DockContent?, perform: @escaping (DockAction) -> Void) -> some View {
        modifier(DockDeclaration(content: content, perform: perform))
    }

    func barControl(_ control: BarControl?, perform: @escaping (BarAction) -> Void) -> some View {
        modifier(BarControlDeclaration(control: control, perform: perform))
    }

    func chromeScreen(_ route: Route?) -> some View {
        modifier(ChromeScreen(route: route))
    }
}

private struct DockDeclaration: ViewModifier {
    let content: DockContent?
    let perform: (DockAction) -> Void
    @State private var actions = DockActions()

    func body(content view: Content) -> some View {
        let _ = (actions.perform = perform)
        view.preference(
            key: ChromeKey.self, value: [ChromeEntry(dock: content, dockActions: content == nil ? nil : actions)]
        )
    }
}

private struct BarControlDeclaration: ViewModifier {
    let control: BarControl?
    let perform: (BarAction) -> Void
    @State private var actions = BarActions()

    func body(content view: Content) -> some View {
        let _ = (actions.perform = perform)
        view.preference(
            key: ChromeKey.self, value: [ChromeEntry(bar: control, barActions: control == nil ? nil : actions)]
        )
    }
}

private struct ChromeScreen: ViewModifier {
    let route: Route?
    @Environment(\.chromeReserve) private var reserve

    func body(content: Content) -> some View {
        content
            // Keeps bottom room inside each screen's scroll view and supplies iOS 26's soft edge.
            .bottomBar(spacing: 0) {
                if reserve > 0 {
                    Color.clear.frame(height: reserve)
                }
            }
            // Collapse declarations into one stamped entry per screen so the host knows when top reported.
            .transformPreference(ChromeKey.self) { entries in
                var stamped = ChromeEntry(route: route)
                for entry in entries {
                    if let dock = entry.dock {
                        stamped.dock = dock
                        stamped.dockActions = entry.dockActions
                    }
                    if let bar = entry.bar {
                        stamped.bar = bar
                        stamped.barActions = entry.barActions
                    }
                }
                entries = [stamped]
            }
    }
}
