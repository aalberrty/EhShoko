import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - Gallery Page & Child Screens

/// Unprefixed gallery switch point owning `GalleryDetailModel`, sheets, reader cover, and haptics.
struct GalleryPage: View {
    @State private var model: GalleryDetailModel
    @Environment(SettingsStore.self) private var settings

    init(gallery: Gallery, intent: DetailIntent? = nil) {
        _model = State(initialValue: GalleryDetailModel(gallery: gallery, intent: intent))
    }

    var body: some View {
        page.modifier(GalleryPageHost(model: model))
    }

    @ViewBuilder
    private var page: some View {
        switch settings.designGallery {
        case .shelf: ShelfGalleryView(model: model)
        case .wall: WallGalleryView(model: model)
        case .ledger: LedgerGalleryView(model: model)
        }
    }
}

private struct GalleryPageHost: ViewModifier {
    @Bindable var model: GalleryDetailModel

    @State private var errorHUD: HUDConfiguration?
    @Environment(AccountSession.self) private var accountSession: AccountSession?
    @Environment(AppRouter.self) private var appRouter: AppRouter?
    @Environment(StackRouter.self) private var stack: StackRouter?

    func body(content: Content) -> some View {
        content
            .task { await model.load() }
            .onChange(of: accountSession?.isLoggedIn) { _, _ in
                model.refreshAccountState()
            }
            .onChange(of: model.operationErrorCount) { _, _ in
                guard let error = model.operationError else { return }
                errorHUD = .error(caption: error.headline ?? error.alertText)
            }
            .hud($errorHUD)
            .onChange(of: model.pushedDestination, initial: true) { _, destination in
                guard let destination, let stack else { return }
                stack.push(.detailChild(DetailChildRoute(parent: model, destination: destination)))
                model.pushedDestination = nil
            }
            .sheet(item: $model.sheetDestination) { destination in
                GalleryChildScreen(sheet: destination, model: model)
            }
            .readerCover(
                destination: $model.fullScreenDestination, of: model, source: readerSource, onExit: leaveReader
            )
            .sensoryFeedback(trigger: model.feedback) { _, feedback in
                feedback.map { $0.isSuccess ? .success : .error }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: model.destination) { _, destination in
                destination.map { $0.presentation != .push } ?? false
            }
            .onChange(of: model.greetingToAnnounce, initial: true) { _, greeting in
                guard let greeting, let appRouter else { return }
                appRouter.presentedGreeting = greeting
                model.greetingAnnounced()
            }
    }

    private var readerSource: ReaderSourceID {
        let gid = model.gallery.gid
        return switch model.readerOrigin {
        case .readButton: .dock(gid: gid)
        case .preview(let page): .preview(gid: gid, page: page)
        }
    }

    private func leaveReader(_ exit: ReaderExit) {
        switch exit {
        case .gallery: break
        case .comments: model.destination = .comments(scrollTo: nil)
        case .search(let keyword): stack?.push(.search(keyword: keyword))
        case .signIn: appRouter?.presentSignIn()
        }
    }
}

struct GalleryChildScreen: View {
    private let destination: DetailDestination
    private let model: GalleryDetailModel

    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    init(route: DetailChildRoute) {
        self.init(sheet: route.destination, model: route.parent)
    }

    init(sheet destination: DetailDestination, model: GalleryDetailModel) {
        self.destination = destination
        self.model = model
    }

    var body: some View {
        let design = settings.designGallery
        switch destination {
        case .comments(let commentID):
            switch design {
            case .shelf: ShelfCommentsScreen(detail: model, scrollTo: commentID)
            case .wall: WallCommentsView(detail: model, scrollTo: commentID)
            case .ledger: LedgerCommentsView(detail: model, scrollTo: commentID)
            }
        case .previews:
            switch design {
            case .shelf: ShelfPreviewsScreen(detail: model)
            case .wall: WallPreviewsWall(detail: model)
            case .ledger: LedgerPreviewsGrid(detail: model)
            }
        case .galleryInfos:
            if let detail = model.detail {
                switch design {
                case .shelf, .wall: GalleryInfosScreen(gallery: model.gallery, detail: detail)
                case .ledger: LedgerGalleryInfosView(gallery: model.gallery, detail: detail)
                }
            }
        case .archives(let archiveURL):
            archives(archiveURL, design: design)
        case .torrents:
            torrents(design: design)
        case .tagDetail(let detail):
            switch design {
            case .shelf: TagDetailSheet(detail: detail)
            case .wall: WallTagDetailSheet(detail: detail, model: model)
            case .ledger: LedgerTagDetailSheet(detail: detail, model: model)
            }
        case .reader:
            EmptyView()
        }
    }

    @ViewBuilder
    private func archives(_ archiveURL: URL, design: DesignStyle) -> some View {
        switch design {
        case .shelf:
            ArchivesSheet(gallery: model.gallery, archiveURL: archiveURL, hasCloseButton: true) {
                ArchivesList(model: $0, ground: look.surface)
            } failure: {
                SheetFailure(error: $0, retry: $1)
            }
        case .wall:
            ArchivesSheet(gallery: model.gallery, archiveURL: archiveURL, hasCloseButton: true) {
                ArchivesList(model: $0, ground: look.fill2)
            } failure: {
                WallSheetFailure(error: $0, retry: $1)
            }
        case .ledger:
            LedgerArchivesSheet(gallery: model.gallery, archiveURL: archiveURL)
        }
    }

    @ViewBuilder
    private func torrents(design: DesignStyle) -> some View {
        switch design {
        case .shelf:
            TorrentsSheet(gallery: model.gallery, hasCloseButton: true) {
                TorrentsList(model: $0, ground: look.surface)
            } failure: {
                SheetFailure(error: $0, retry: $1)
            }
        case .wall:
            TorrentsSheet(gallery: model.gallery, hasCloseButton: true) {
                TorrentsList(model: $0, ground: look.fill2)
            } failure: {
                WallSheetFailure(error: $0, retry: $1)
            }
        case .ledger:
            LedgerTorrentsSheet(gallery: model.gallery)
        }
    }
}

// MARK: - Start & Library Switch Points

struct StartScreen: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        switch settings.designStart {
        case .shelf: ShelfHomeView()
        case .wall: WallStartView()
        case .ledger: LedgerIndexView()
        }
    }
}

/// Centralizes structural queries on `designStart` so shells never switch directly on it.
enum StartStructure {
    static let leadingColumnWidth: CGFloat = 280

    static func style(_ settings: SettingsStore) -> DesignStyle {
        settings.designStart
    }

    static func firstLists(_ settings: SettingsStore) -> [GalleryListKind] {
        switch settings.designStart {
        case .shelf: [.frontpage, .popular]
        case .wall: [.frontpage]
        case .ledger: settings.lastPlace.map { [$0] } ?? []
        }
    }

    static func hasLeadingColumn(_ settings: SettingsStore) -> Bool {
        settings.designStart == .ledger
    }

    /// Requires both regular width and regular height so landscape large phones stay collapsed.
    static func leadingColumnFits(width: UserInterfaceSizeClass?, height: UserInterfaceSizeClass?) -> Bool {
        width == .regular && height == .regular
    }
}

struct LibraryScreen: View {
    private let given: FavoritesModel?
    @State private var owned = LibraryOwnedModel()
    @Environment(SettingsStore.self) private var settings

    init() { given = nil }
    init(model: FavoritesModel) { given = model }

    var body: some View {
        let model = given ?? owned.model
        switch settings.designLibrary {
        case .shelf: ShelfLibraryView(model: model)
        case .wall: WallLibraryView(model: model)
        case .ledger: LedgerLibraryView(model: model)
        }
    }
}

/// Lazy owner so repeated parent body evaluations never instantiate spare `FavoritesModel` copies.
private final class LibraryOwnedModel {
    private(set) lazy var model = FavoritesModel()
}

struct LibraryFolderScreen: View {
    let route: FavoritesFolderRoute
    @Environment(UserStore.self) private var userStore

    var body: some View {
        let context = ListContext(kind: .folder(route.folder), title: userStore.favoriteFolderName(route.folder))
        if let library = route.library {
            GalleryListScreen(context: context, favorites: library)
        } else {
            GalleryListScreen(context: context)
        }
    }
}

// MARK: - Search Surface Switch Point

struct SearchSurface: View {
    private let scope: SearchScope
    private let keyword: String?

    @State private var model: SearchSurfaceModel
    @State private var field = TagSearchFieldController()
    @State private var designDrawsClose = false
    @Environment(AccountSession.self) private var accountSession
    @Environment(SettingsStore.self) private var settings
    @Environment(StackRouter.self) private var stack
    @Environment(\.searchSurfacePresentation) private var presentation
    @Environment(\.openURL) private var openURL

    init(scope: SearchScope) {
        self.init(scope: scope, keyword: nil)
    }

    init(scope: SearchScope, keyword: String?) {
        self.scope = scope
        self.keyword = keyword
        #if DEBUG || HARNESS
        let model = SearchSampleSuggestions.model(scope: scope)
        #else
        let model = SearchSurfaceModel(scope: scope)
        #endif
        if !model.isAvailable(scope) { model.scope = .everywhere }
        _model = State(initialValue: model)
    }

    var body: some View {
        surface
            .environment(\.searchFieldController, field)
            .onPreferenceChange(SearchSurfaceDrawsCloseKey.self) { designDrawsClose = $0 }
            .toolbar {
                if presentation.canClose, !designDrawsClose {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { field.close() }
                    }
                }
            }
            .modifier(SearchSurfaceSheets(root: model.root, scope: model.scope, controller: field))
            .onChange(of: scope) { _, scope in
                model.scope = model.isAvailable(scope) ? scope : .everywhere
            }
            .onChange(of: accountSession.isLoggedIn) { _, _ in
                if !model.isAvailable(model.scope) { model.scope = .everywhere }
            }
            .onChange(of: model.scope) { _, current in
                if !model.isAvailable(current) { model.scope = .everywhere }
            }
            .onAppear(perform: appear)
            .onDisappear { model.cancel() }
            .task { await model.observe() }
            .task { await model.checkForLink() }
    }

    @ViewBuilder
    private var surface: some View {
        switch settings.designSearch {
        case .shelf: ShelfSearchView(model: model)
        case .wall: WallSearchView(model: model)
        case .ledger: LedgerSearchView(model: model)
        }
    }

    private func appear() {
        if !model.isAvailable(model.scope) { model.scope = .everywhere }
        field.attach(model: model, stack: stack, presentation: presentation, openURL: openURL)
        if let keyword, model.isEmpty { field.use(keyword) }
        if presentation.canClose { field.focus() }
    }
}

extension View {
    func searchSurfaceCover(scope: Binding<SearchScope?>, over router: StackRouter) -> some View {
        modifier(SearchSurfaceCover(scope: scope, router: router))
    }

    func searchSurfaceDrawsClose() -> some View {
        preference(key: SearchSurfaceDrawsCloseKey.self, value: true)
    }
}

private nonisolated struct SearchSurfaceDrawsCloseKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}
