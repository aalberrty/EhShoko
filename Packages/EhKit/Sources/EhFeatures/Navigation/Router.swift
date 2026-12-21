import Dependencies
import EhCore
import EhModels
import EhNetworking
import Observation

/// App-level navigation state: tabs, command-bar place, Settings sheet, sign-in sheet, deep-link gallery sheet,
/// and global overlays (Continue reader, greeting, install offer).
@Observable
public final class AppRouter {
    public private(set) var selectedTab: AppTab = .home

    public let home = StackRouter()
    public let watched = StackRouter()
    public let top = StackRouter()
    public let library = StackRouter()
    public let search = StackRouter()

    public let settings = StackRouter()
    public private(set) var isSettingsPresented = false
    public private(set) var isSignInPresented = false

    public private(set) var presentedGallery: Gallery?
    public let presented = StackRouter()
    public var presentedGreeting: Greeting?
    public var reading: ReadingRequest?
    public var offer = false

    public private(set) var rootReselections: [AppTab: Int] = [:]
    public private(set) var rootPlace: Place = .start

    @ObservationIgnored private var shownTabs: Set<AppTab> = []
    @ObservationIgnored private var showsCookiesAfterSignIn = false
    @ObservationIgnored public private(set) var presentedGalleryTarget: GalleryLinkTarget?

    public init() {}

    // MARK: Tabs

    public func stack(for tab: AppTab) -> StackRouter {
        switch tab {
        case .home: home
        case .watched: watched
        case .top: top
        case .library: library
        case .search: search
        }
    }

    public var selectedStack: StackRouter { stack(for: selectedTab) }

    public func select(_ tab: AppTab) {
        guard tab == selectedTab else {
            selectedStack.forgetSideIntent()
            selectedTab = tab
            if shownTabs.insert(tab).inserted { selectedStack.requestAhead([tab.source]) }
            return
        }
        let stack = stack(for: tab)
        if stack.isAtRoot {
            rootReselections[tab, default: 0] += 1
        } else {
            stack.popToRoot()
        }
    }

    public func rootReselectionCount(for tab: AppTab) -> Int {
        rootReselections[tab, default: 0]
    }

    // MARK: Places

    public var place: Place {
        home.path.first.flatMap(Place.init(baseRoute:)) ?? rootPlace
    }

    public func go(to place: Place, start: DesignStyle) {
        home.closeSidePane()
        switch start {
        case .wall:
            let kind = if case .list(let kind) = place { kind } else { GalleryListKind.frontpage }
            let root = kind == .frontpage ? Place.start : .list(kind)
            if root != rootPlace { home.requestAhead([kind.source]) }
            rootPlace = root
            home.popToRoot()
        case .shelf, .ledger:
            rootPlace = .start
            switch place {
            case .start: home.popToRoot()
            case .list(let kind): home.show(.galleryList(kind))
            }
        }
    }

    public func resetNavigation() {
        for tab in AppTab.allCases {
            let stack = stack(for: tab)
            stack.popToRoot()
            stack.closeSidePane()
        }
        selectedTab = .home
        shownTabs = []
        rootPlace = .start
    }

    // MARK: Sheets & overlays

    public func presentSettings(_ path: [Route] = []) {
        settings.path = path
        isSettingsPresented = true
    }

    public func dismissSettings() {
        isSettingsPresented = false
    }

    /// The sign-in sheet rises over whatever is on top: a screen, Settings or a gallery sheet.
    public func presentSignIn() {
        isSignInPresented = true
    }

    public func dismissSignIn() {
        isSignInPresented = false
    }

    /// The sign-in sheet's other way in: it closes, and Settings then shows the cookies.
    public func signInWithCookies() {
        showsCookiesAfterSignIn = true
        isSignInPresented = false
    }

    /// The sign-in sheet has left the screen, so another sheet can come up.
    public func signInDidClose() {
        guard showsCookiesAfterSignIn else { return }
        showsCookiesAfterSignIn = false
        presentSettings([.settings(.account)])
    }

    public func showsOffer(isUnlocked: Bool) -> Bool {
        offer && isUnlocked && presentedGreeting == nil && presentedGallery == nil
            && !isSettingsPresented && !isSignInPresented && reading == nil
    }

    public func present(_ gallery: Gallery, target: GalleryLinkTarget? = nil) {
        presented.popToRoot()
        presentedGalleryTarget = target
        presentedGallery = gallery
    }

    public func dismissPresentedGallery() {
        presentedGallery = nil
        presentedGalleryTarget = nil
        presented.popToRoot()
    }

    public func takePresentedGalleryTarget(for gid: String) -> GalleryLinkTarget? {
        guard presentedGallery?.gid == gid, let target = presentedGalleryTarget else { return nil }
        presentedGalleryTarget = nil
        return target
    }
}

/// Deep-link target inside a gallery beyond opening its detail screen.
nonisolated public enum GalleryLinkTarget: Hashable, Sendable {
    case page(Int)
    case comment(String)
}

extension Place {
    nonisolated init?(baseRoute: Route) {
        switch baseRoute {
        case .galleryList(let kind): self = .list(kind)
        case .favoritesFolder: self = .list(.favorites)
        case .listSearch, .search, .typedSearch, .detail, .detailChild, .settings: return nil
        }
    }
}

/// Navigation stack path plus optional trailing side-pane stack on regular width.
@Observable
public final class StackRouter {
    public var path: [Route] = []
    public private(set) var sideGallery: Gallery?
    public private(set) var sideIntent: DetailIntent?
    public var isLeadingColumnHidden = false

    @ObservationIgnored private var sideStorage: StackRouter?
    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.filterStore) private var filterStore

    public init() {}

    public var isAtRoot: Bool { path.isEmpty }
    public var hidesBrowseChrome: Bool { path.last?.hidesBrowseChrome ?? false }

    public var side: StackRouter {
        if let sideStorage { return sideStorage }
        let router = StackRouter()
        sideStorage = router
        return router
    }

    public func push(_ route: Route) {
        requestAhead([route.source])
        path.append(route)
    }

    func show(_ route: Route) {
        if path.first != route { requestAhead([route.source]) }
        path = [route]
    }

    func requestAhead(_ sources: [GalleryListSource?]) {
        let wanted = sources.compactMap(\.self).filter { !$0.requiresLogin || client.cookies.didLogin }
        guard !wanted.isEmpty else { return }
        client.sendAhead { builder in
            wanted.map { source in
                source.request(filter: source.filterRange.map { filterStore[$0] } ?? Filter(), builder)
            }
        }
    }

    public func pop() {
        _ = path.popLast()
    }

    public func popToRoot() {
        path.removeAll()
    }

    public func open(_ gallery: Gallery, intent: DetailIntent? = nil, origin: GalleryOrigin = .list, inSidePane: Bool) {
        if let galleryURL = gallery.galleryURL, !inSidePane || sideGallery?.gid != gallery.gid {
            client.sendAhead { [$0.galleryDetail(galleryURL: galleryURL)] }
        }
        guard inSidePane else {
            push(.detail(gallery, intent: intent, origin: origin))
            return
        }
        sideStorage?.popToRoot()
        sideIntent = intent
        sideGallery = gallery
    }

    public func forgetSideIntent() {
        sideIntent = nil
    }

    public func closeSidePane() {
        sideGallery = nil
        sideIntent = nil
        sideStorage?.popToRoot()
    }

    public func moveSidePaneOntoStack() {
        guard let gallery = sideGallery else { return }
        let children = sideStorage?.path ?? []
        let intent = sideIntent
        closeSidePane()
        path.append(.detail(gallery, intent: intent))
        path.append(contentsOf: children)
    }
}
