import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Wall's library: eleven cover piles (All + ten folders); tapping pushes that folder's list.
/// Caches preview covers for opened folders outside `body` so paging a pushed folder never
/// invalidates this hidden root or re-evaluates its 33 `CoverImage`s.
struct WallLibraryView: View {
    let model: FavoritesModel

    @State private var covers = WallLibraryCoverStore()
    @State private var sortChanges = 0
    @Environment(AccountSession.self) private var accountSession
    @Environment(StackRouter.self) private var stack
    @Environment(\.chrome) private var chrome
    @Environment(\.look) private var look
    @Environment(\.tabsBarRootReselections) private var rootReselections

    private static let orders = FavoritesSortOrder.allCases

    var body: some View {
        let isSignedIn = accountSession.isLoggedIn
        let list = model.category == WallPile.allFolders ? model.list : nil
        Group {
            if isSignedIn {
                // Capture only weak refs so UIKit's retained refresh control cannot leak `model` or `list`.
                WallLibraryPage(list: list, folderCovers: covers.folderCovers, open: open) {
                    [weak model = model, weak list = list, weak covers = covers] in
                    if let model { covers?.reset(from: model) }
                    await list?.refresh()
                }
            } else {
                ListSignInState(kind: .favorites)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { look.background.ignoresSafeArea() }
        .background { WallLibraryStackObserver(stack: stack, onPathCountChange: syncOpenedFolderCovers) }
        .modifier(WallLibraryTitle(isShown: hasTitle))
        .toolbar {
            if isSignedIn, !chrome.barHoldsPrimaryControl {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ListPickerToggles(picker: sortPicker) { selectSort($0) }
                    } label: {
                        Label(sortPicker.title, systemImage: sortPicker.systemImage)
                    }
                    .menuOrder(.priority)
                }
            }
        }
        .barControl(isSignedIn && chrome.barHoldsPrimaryControl ? sortControl : nil) { sort($0) }
        .sensoryFeedback(.selection, trigger: sortChanges)
        .onAppear { syncOpenedFolderCovers() }
        .onChange(of: isSignedIn) { _, signedIn in
            if !signedIn { covers.reset(from: model) }
        }
        .task(id: WallLibraryLoad(isSignedIn: isSignedIn, list: model.list.loadTrigger)) {
            guard isSignedIn else {
                covers.reset(from: model)
                return
            }
            guard model.category == WallPile.allFolders else {
                model.select(category: WallPile.allFolders)
                return
            }
            await model.list.loadIfNeeded()
            syncOpenedFolderCovers()
        }
        .onChange(of: rootReselections) {
            covers.reset(from: model)
            model.reloadForTabReselection()
        }
    }

    private var hasTitle: Bool { chrome.bar != .tabs }

    private func open(_ folder: Int) {
        covers.markOpened(folder)
        _ = model.list(for: folder)
        stack.push(.favoritesFolder(folder, library: model))
    }

    private func syncOpenedFolderCovers() {
        guard accountSession.isLoggedIn else {
            covers.reset(from: model)
            return
        }
        covers.sync(from: model)
    }

    private var sortPicker: ListMenuPicker {
        let orders = Self.orders
        return ListMenuPicker(
            title: L10n.Localizable.List.sort, systemImage: "arrow.up.arrow.down",
            options: orders.enumerated().map { ListMenuPicker.Option(id: $0.offset, title: $0.element.localizedName) },
            selection: model.sortOrder.flatMap(orders.firstIndex(of:))
        )
    }

    private var sortControl: BarControl {
        let picker = sortPicker
        return .menu(systemImage: picker.systemImage, title: picker.title, controls: ListMenuControls(sort: picker))
    }

    private func sort(_ action: BarAction) {
        guard case .menu(.sort(let index)) = action else { return }
        selectSort(index)
    }

    private func selectSort(_ index: Int) {
        guard Self.orders.indices.contains(index), Self.orders[index] != model.sortOrder else { return }
        sortChanges += 1
        covers.reset(from: model)
        model.setSortOrder(Self.orders[index])
    }
}

/// Isolated background observer so pushing/popping detail never rebuilds hidden `WallLibraryView.body`.
private struct WallLibraryStackObserver: View {
    let stack: StackRouter
    let onPathCountChange: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: stack.path.count) { _, _ in onPathCountChange() }
    }
}

/// Snapshots up to 3 covers per opened folder outside `body` and tracks pre-refresh snapshots so
/// stale folder lists cannot re-enter `folderCovers` after refresh, reselection, sort, or sign-out.
@Observable
private final class WallLibraryCoverStore {
    private(set) var folderCovers: [Int: [URL]] = [:]
    @ObservationIgnored private var openedFolders: Set<Int> = []
    @ObservationIgnored private var clearedSnapshots: [Int: [URL]] = [:]

    func markOpened(_ folder: Int) {
        openedFolders.insert(folder)
    }

    func reset(from model: FavoritesModel) {
        openedFolders.removeAll()
        var snapshots: [Int: [URL]] = [:]
        for folder in 0..<WallPile.folderCount {
            if let urls = Self.snapshotCovers(for: folder, in: model) {
                snapshots[folder] = urls
            }
        }
        clearedSnapshots = snapshots
        if !folderCovers.isEmpty { folderCovers = [:] }
    }

    func sync(from model: FavoritesModel) {
        var next: [Int: [URL]] = [:]
        for folder in 0..<WallPile.folderCount {
            guard let current = Self.snapshotCovers(for: folder, in: model) else { continue }
            if openedFolders.contains(folder) || current != clearedSnapshots[folder] {
                next[folder] = current
            }
        }
        if next != folderCovers { folderCovers = next }
    }

    private static func snapshotCovers(for folder: Int, in model: FavoritesModel) -> [URL]? {
        guard let entries = model.loadedList(for: folder)?.entries, !entries.isEmpty else { return nil }
        return Array(entries.lazy.compactMap(\.gallery.coverURL).prefix(WallPile.coversPerPile))
    }
}

private struct WallLibraryLoad: Hashable {
    let isSignedIn: Bool
    let list: GalleryListModel.LoadTrigger
}

private struct WallLibraryTitle: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown {
            content.navigationTitle(L10n.Localizable.Shell.Place.favorites).toolbarTitleDisplayMode(.large)
        } else {
            content
        }
    }
}

// MARK: - Page & Piles

private struct WallLibraryPage: View {
    let list: GalleryListModel?
    let folderCovers: [Int: [URL]]
    let open: (Int) -> Void
    let refresh: () async -> Void

    @Environment(UserStore.self) private var userStore
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0
    @State private var openTaps = 0

    private static let margin: CGFloat = 12
    private static let columnSpacing: CGFloat = 4
    private static let wideWidth: CGFloat = 600

    var body: some View {
        let hasEntries = list?.entries.isEmpty == false
        let error = list?.loadingState.failed
        if let error, !hasEntries, error != .notFound {
            ListFailedState(error: error) { list?.retry() }
        } else {
            piles(isLoaded: hasEntries || error != nil, isOffline: hasEntries && error?.isNetworkError == true)
        }
    }

    private func piles(isLoaded: Bool, isOffline: Bool) -> some View {
        let covers = WallPileCovers.covers(in: list?.entries ?? [], folderCovers: folderCovers)
        let columns = columnCount
        let metrics = WallPileMetrics(
            columnWidth: columnWidth(columns), nameLines: typeSize.isAccessibilitySize ? 2 : 1
        )
        let gridColumns = Array(
            repeating: GridItem(.flexible(), spacing: Self.columnSpacing, alignment: .top), count: columns
        )
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if isOffline {
                    ListOfflineBanner(form: .card) { list?.retry() }
                        .padding(.horizontal, Self.margin)
                        .padding(.vertical, 8)
                }
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(pileValues(covers, isLoaded: isLoaded)) { pile in
                        Button {
                            openTaps += 1
                            open(pile.folder)
                        } label: {
                            WallPileView(pile: pile, metrics: metrics, look: look).equatable()
                        }
                        .buttonStyle(.cardPress)
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.top, 4)
            }
            .padding(.bottom, 24)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: openTaps)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // Capture only `refresh` so UIKit's retained refresh control cannot retain `open` or `self`.
        .refreshable { [refresh] in await refresh() }
    }

    private func pileValues(_ covers: [Int: [URL]], isLoaded: Bool) -> [WallPile] {
        userStore.shortLibraryFolders.map { folder in
            WallPile(
                folder: folder.index, name: folder.name, count: folder.count?.formatted(),
                cards: WallPileCovers.cards(
                    covers[folder.index] ?? [], isLoaded: isLoaded || folderCovers[folder.index] != nil
                )
            )
        }
    }

    private var columnCount: Int {
        switch (width >= Self.wideWidth, typeSize.isAccessibilitySize) {
        case (false, false): 3
        case (false, true): 1
        case (true, false): 5
        case (true, true): 3
        }
    }

    private func columnWidth(_ columns: Int) -> CGFloat {
        guard width > 0 else { return 0 }
        let gaps = Self.columnSpacing * CGFloat(columns - 1)
        return (width - 2 * Self.margin - gaps) / CGFloat(columns)
    }
}

// MARK: - Pile Model & View

nonisolated struct WallPile: Identifiable, Equatable, Sendable {
    enum Card: Equatable, Sendable { case cover(URL), pending, tile }

    let folder: Int
    let name: String
    let count: String?
    let cards: [Card]

    var id: Int { folder }

    static let allFolders = -1
    static let coversPerPile = 3
    static let folderCount = 10
}

nonisolated enum WallPileCovers {
    static func covers(in entries: [GalleryEntry], folderCovers: [Int: [URL]] = [:]) -> [Int: [URL]] {
        var covers = folderCovers
        let fullPiles = covers.values.count { $0.count >= WallPile.coversPerPile }
        var openPiles = max(WallPile.folderCount + 1 - fullPiles, 0)
        for entry in entries {
            guard openPiles > 0 else { break }
            guard let url = entry.gallery.coverURL else { continue }
            if add(url, to: WallPile.allFolders, in: &covers) { openPiles -= 1 }
            if let folder = entry.favorite?.folder, 0..<WallPile.folderCount ~= folder,
               add(url, to: folder, in: &covers) {
                openPiles -= 1
            }
        }
        return covers
    }

    static func cards(_ covers: [URL], isLoaded: Bool) -> [WallPile.Card] {
        (0..<WallPile.coversPerPile).map { place in
            guard place < covers.count else { return isLoaded ? .tile : .pending }
            return .cover(covers[place])
        }
    }

    private static func add(_ url: URL, to pile: Int, in covers: inout [Int: [URL]]) -> Bool {
        var pileCovers = covers[pile, default: []]
        guard pileCovers.count < WallPile.coversPerPile, !pileCovers.contains(url) else { return false }
        pileCovers.append(url)
        covers[pile] = pileCovers
        return pileCovers.count == WallPile.coversPerPile
    }
}

private nonisolated struct WallPileMetrics: Equatable, Sendable {
    let scale: CGFloat
    let nameLines: Int

    static let coverSize = CGSize(width: 76, height: 109)
    static let stackHeight: CGFloat = 122
    static let fanOffset = CGSize(width: 19, height: 3)
    static let leftTurn: Double = -9
    static let rightTurn: Double = 8
    static let fanWidth: CGFloat = 130

    init(columnWidth width: CGFloat, nameLines: Int) {
        scale = width > 0 ? min(1, width / Self.fanWidth) : 1
        self.nameLines = nameLines
    }

    var coverSize: CGSize {
        CGSize(width: (Self.coverSize.width * scale).rounded(), height: (Self.coverSize.height * scale).rounded())
    }

    var stackHeight: CGFloat { (Self.stackHeight * scale).rounded() }
    var offset: CGSize { CGSize(width: Self.fanOffset.width * scale, height: Self.fanOffset.height * scale) }
    var cornerRadius: CGFloat { 7 * scale }
    var top: CGFloat { 6 * scale }
}

private struct WallPileView: View, Equatable {
    let pile: WallPile
    let metrics: WallPileMetrics
    let look: Look

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pile == rhs.pile && lhs.metrics == rhs.metrics && lhs.look == rhs.look
    }

    var body: some View {
        VStack(spacing: 0) {
            fan
            HStack(spacing: 5) {
                if pile.folder != WallPile.allFolders {
                    Circle().fill(FolderColor.color(forFolder: pile.folder)).frame(width: 8, height: 8)
                }
                Text(pile.name)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(look.label)
                    .lineLimit(metrics.nameLines)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 4)
            .padding(.top, 6)
            Text(pile.count ?? "0")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(1)
                .opacity(pile.count == nil ? 0 : 1)
                .accessibilityHidden(pile.count == nil)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var fan: some View {
        let offset = metrics.offset
        return ZStack {
            WallPileCard(card: pile.cards[1], place: 1, folder: pile.folder, metrics: metrics, look: look).equatable()
                .rotationEffect(.degrees(WallPileMetrics.leftTurn))
                .offset(x: -offset.width, y: offset.height)
            WallPileCard(card: pile.cards[2], place: 2, folder: pile.folder, metrics: metrics, look: look).equatable()
                .rotationEffect(.degrees(WallPileMetrics.rightTurn))
                .offset(x: offset.width, y: offset.height)
            WallPileCard(card: pile.cards[0], place: 0, folder: pile.folder, metrics: metrics, look: look).equatable()
        }
        .padding(.top, metrics.top)
        .frame(height: metrics.stackHeight, alignment: .top)
    }
}

private struct WallPileCard: View, Equatable {
    let card: WallPile.Card
    let place: Int
    let folder: Int
    let metrics: WallPileMetrics
    let look: Look

    private static let tileOpacity: [Double] = [1, 0.7, 0.45]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
        let size = metrics.coverSize
        let tileColor = folder == WallPile.allFolders ? look.fill : FolderColor.color(forFolder: folder)
        Group {
            switch card {
            case .cover(let url):
                ListCoverImage(url: url, size: size, cornerRadius: metrics.cornerRadius, look: look)
            case .pending:
                shape.fill(look.fill2)
                    .shimmering()
                    .frame(width: size.width, height: size.height)
                    .background(look.background, in: shape)
            case .tile:
                shape.fill(tileColor.opacity(Self.tileOpacity[place]))
                    .frame(width: size.width, height: size.height)
                    .background(look.background, in: shape)
            }
        }
        .overlay { shape.strokeBorder(look.separator, lineWidth: 0.5) }
    }
}
