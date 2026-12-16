import Dependencies
import EhCore
import EhModels
import EhNetworking
import Observation

/// The path of one `NavigationStack`. Each stack puts its router in the SwiftUI environment,
/// so a view pushes onto the stack it lives in without knowing which tab or sheet that is.
///
/// On regular width a stack can also show a gallery in its trailing side pane, which has a
/// stack of its own for the gallery's child screens.
@Observable
public final class StackRouter {
    public var path: [Route] = []

    /// The gallery in the side pane; `nil` when the pane is closed.
    public private(set) var sideGallery: Gallery?
    /// What the gallery in the side pane should do once it has opened.
    public private(set) var sideIntent: DetailIntent?

    /// The leading column beside this stack on regular width (Ledger's Index, which holds
    /// Continue) is hidden. The shell's column host sets it; under the tab bar, Continue shows
    /// for this stack only while it is.
    public var isLeadingColumnHidden = false

    @ObservationIgnored private var sideStorage: StackRouter?
    @ObservationIgnored @Dependency(\.ehClient) private var client
    @ObservationIgnored @Dependency(\.filterStore) private var filterStore

    public init() {}

    public var isAtRoot: Bool { path.isEmpty }

    /// Whether the browse bar is hidden: the top screen's answer, at any depth. The root
    /// screens (first screen, lists, the library, search) all show it.
    public var hidesBrowseChrome: Bool { path.last?.hidesBrowseChrome ?? false }

    /// The side pane's own stack, created the first time a pane needs it.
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

    /// Leaves `route` alone over the root. A screen that is there already stays as it is.
    func show(_ route: Route) {
        if path.first != route { requestAhead([route.source]) }
        path = [route]
    }

    /// Asks for the first page of lists whose screens are about to be built. Call it only then:
    /// what no screen asks for would be a request too many. A list that needs the login asks
    /// for nothing without it.
    func requestAhead(_ sources: [GalleryListSource?]) {
        let wanted = sources.compactMap(\.self).filter { !$0.requiresLogin || client.cookies.didLogin }
        guard !wanted.isEmpty else { return }
        client.sendAhead { builder in
            wanted.compactMap { source in
                source.firstPage(builder, filter: source.filterRange.map { filterStore[$0] } ?? Filter())
            }
        }
    }

    public func pop() {
        _ = path.popLast()
    }

    public func popToRoot() {
        path.removeAll()
    }

    /// Opens a gallery: pushed onto this stack, or shown in the side pane on a fresh pane
    /// stack. The caller (`\.openGallery`) decides which from the layout and the gallery design.
    /// The pane's page does not zoom, so it keeps no origin.
    /// Its page is asked for at once, not when the screen has been built.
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

    /// Forgets what the side pane's gallery was to do once it had opened: its page has done it,
    /// or is gone. A page built again for the same gallery does not do it again.
    public func forgetSideIntent() {
        sideIntent = nil
    }

    public func closeSidePane() {
        sideGallery = nil
        sideIntent = nil
        sideStorage?.popToRoot()
    }

    /// Moves the side pane's gallery and its child screens onto this stack, in order, and
    /// closes the pane. For a pane that lost its place: below 900 pt of width, or under a
    /// gallery design that pushes.
    public func moveSidePaneOntoStack() {
        guard let gallery = sideGallery else { return }
        let children = sideStorage?.path ?? []
        let intent = sideIntent
        closeSidePane()
        path.append(.detail(gallery, intent: intent))
        path.append(contentsOf: children)
    }
}
