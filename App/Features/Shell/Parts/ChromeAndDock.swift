import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Chrome Context

/// Minimal shell surroundings exposed to parts (bar style, Continue location, presentation mode).
nonisolated struct ChromeContext: Equatable, Sendable {
    var bar: BarStyle
    var continueIsInChrome: Bool
    var isSidePane = false
    var isSheet = false
    var isLeadingColumn = false

    init(
        bar: BarStyle, continueIsInChrome: Bool? = nil, isSidePane: Bool = false, isSheet: Bool = false,
        isLeadingColumn: Bool = false
    ) {
        self.bar = bar
        self.continueIsInChrome = continueIsInChrome ?? (bar == .tabs)
        self.isSidePane = isSidePane
        self.isSheet = isSheet
        self.isLeadingColumn = isLeadingColumn
    }

    var barHoldsPrimaryControl: Bool {
        bar == .command && !isSidePane && !isSheet
    }

    func presented(isSidePane: Bool = false, isSheet: Bool = false) -> ChromeContext {
        ChromeContext(
            bar: bar, continueIsInChrome: continueIsInChrome, isSidePane: isSidePane, isSheet: isSheet
        )
    }
}

extension EnvironmentValues {
    @Entry var chrome = ChromeContext(bar: .tabs)
}

// MARK: - Dock Content

nonisolated struct DockContent: Equatable, Sendable {
    var leading: DockItem?
    var primary: DockItem
    var trailing: DockTrailing?
    var anchorsFavoriteTip = false

    static func pill(_ item: DockItem) -> DockContent {
        DockContent(primary: item)
    }
}

nonisolated struct DockItem: Equatable, Sendable {
    var title: String
    var detail: String?
    var spokenDetail: String?
    var systemImage: String?
    var action: DockAction
    var menu: DockMenu?
    var isEnabled = true
    var isDimmed = false
    var readerGalleryID: String?
}

nonisolated enum DockTrailing: Equatable, Sendable {
    case buttons([DockItem])
    case menu(title: String, systemImage: String, menu: DockMenu)

    static func button(_ item: DockItem) -> DockTrailing {
        .buttons([item])
    }
}

nonisolated struct DockMenu: Equatable, Sendable {
    var sections: [DockMenuSection]

    init(sections: [DockMenuSection]) {
        self.sections = sections
    }

    init(_ entries: [DockMenuEntry]) {
        sections = [DockMenuSection(entries: entries)]
    }
}

nonisolated struct DockMenuSection: Equatable, Sendable {
    var title: String?
    var entries: [DockMenuEntry]
}

nonisolated struct DockMenuEntry: Equatable, Sendable, Identifiable {
    var title: String
    var systemImage: String?
    var action: DockAction
    var isSelected = false
    var isEnabled = true
    var isDestructive = false

    var id: DockAction { action }
}

nonisolated enum DockAction: Hashable, Sendable {
    case favorite
    case favoriteIn(folder: Int)
    case unfavorite
    case read
    case comments
    case writeComment
    case rate
    case archive
    case torrents
    case galleryInfos
    case similarGalleries
}

// MARK: - Gallery Opener, Zoom Origin & Side-Pane Placement

nonisolated struct GalleryOpener: Equatable {
    fileprivate let router: StackRouter?
    fileprivate let usesSidePane: Bool

    init(router: StackRouter?, usesSidePane: Bool) {
        self.router = router
        self.usesSidePane = usesSidePane
    }

    init(router: StackRouter, inSidePane: Bool) {
        self.init(router: router, usesSidePane: inSidePane)
    }

    @MainActor
    func callAsFunction(_ gallery: Gallery, intent: DetailIntent? = nil, from origin: GalleryOrigin = .list) {
        router?.open(gallery, intent: intent, origin: origin, inSidePane: usesSidePane)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.router === rhs.router && lhs.usesSidePane == rhs.usesSidePane
    }
}

extension GalleryOrigin {
    /// `.list` uses raw `AnyHashable(gid)` matching list rows; secondary shelves namespace via `GalleryZoomID`.
    func zoomID(gid: String) -> AnyHashable {
        switch self {
        case .list: AnyHashable(gid)
        case .coverShelf, .recentlySeen: AnyHashable(GalleryZoomID(gid: gid, origin: self))
        }
    }
}

private nonisolated struct GalleryZoomID: Hashable {
    let gid: String
    let origin: GalleryOrigin
}

extension EnvironmentValues {
    @Entry var openGallery = GalleryOpener(router: nil, usesSidePane: false)
}

nonisolated enum GalleryPlacement: Equatable, Sendable {
    case pushed
    case sidePane

    init(_ design: DesignStyle) {
        self = design == .shelf ? .pushed : .sidePane
    }

    static let minimumContainerWidth: CGFloat = 900
}

extension DesignStyle {
    nonisolated func sidePaneWidth(in container: CGFloat) -> CGFloat {
        switch self {
        case .ledger: min(max(container * 0.44, 420), 520)
        case .shelf, .wall: 372
        }
    }
}

extension View {
    func galleryZoomSource(_ gid: String, from origin: GalleryOrigin) -> some View {
        zoomSource(origin.zoomID(gid: gid))
    }

    func opensGalleries(on router: StackRouter) -> some View {
        modifier(GalleryOpening(router: router))
    }

    func holdsSidePane(of router: StackRouter) -> some View {
        modifier(SidePaneHolding(router: router))
    }

    func pushesGalleries(on router: StackRouter) -> some View {
        environment(\.openGallery, GalleryOpener(router: router, usesSidePane: false))
    }
}

private struct GalleryOpening: ViewModifier {
    let router: StackRouter
    @Environment(SettingsStore.self) private var settings
    @Environment(\.sidePane) private var outerPane

    func body(content: Content) -> some View {
        let stack = content.modifier(UnderSidePane(router: router))
        if outerPane != nil {
            stack
        } else {
            let design = settings.designGallery
            stack.modifier(SidePane(router: router, design: design, placement: GalleryPlacement(design)))
        }
    }
}

private struct SidePaneHolding: ViewModifier {
    let router: StackRouter
    @Environment(SettingsStore.self) private var settings

    func body(content: Content) -> some View {
        let design = settings.designGallery
        content.modifier(SidePane(router: router, design: design, placement: GalleryPlacement(design)))
    }
}
