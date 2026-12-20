import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias Action = L10n.Localizable.Gallery.Action

// MARK: - Unified GalleryDock Modifier

enum GalleryDockStyle {
    case shelf
    case wall(search: (String) -> Void)
    case ledger(rate: () -> Void)
}

extension View {
    /// Isolates dock state (`UserStore`, `readingProgress`, `isFavorited`) into a dedicated modifier
    /// so gallery view bodies (especially `LedgerGalleryView`) stop re-evaluating while the Reader covers them.
    func galleryDock(
        _ style: GalleryDockStyle, model: GalleryDetailModel, signIn: @escaping () -> Void
    ) -> some View {
        modifier(GalleryDockModifier(style: style, model: model, signIn: signIn))
    }

    func galleryFavoriteHUD(_ model: GalleryDetailModel, hud: Binding<HUDConfiguration?>) -> some View {
        modifier(GalleryFavoriteHUD(model: model, hud: hud))
    }

    func galleryRatingPopover(_ model: GalleryDetailModel) -> some View {
        popover(
            isPresented: Binding(
                get: { model.showsRatingControl },
                set: { isShown in
                    if !isShown, model.showsRatingControl { model.toggleRatingControl() }
                }
            ),
            arrowEdge: .bottom
        ) {
            GalleryRatingPopover(model: model)
        }
    }
}

private struct GalleryDockModifier: ViewModifier {
    let style: GalleryDockStyle
    let model: GalleryDetailModel
    let signIn: () -> Void

    @Environment(SettingsStore.self) private var settings
    @Environment(UserStore.self) private var userStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.chrome) private var chrome

    private var hidesDock: Bool {
        model.detail == nil && model.loadingState.failed?.isRetryable == false
    }

    func body(content: Content) -> some View {
        content.dock(hidesDock ? nil : dockContent) { perform($0) }
    }

    private var dockContent: DockContent {
        let selectedFolder = model.favoriteReport?.folder ?? settings.lastFavoriteFolder
        let favorite = GalleryDockItems.favorite(
            model: model, selectedFolder: selectedFolder, folderName: userStore.favoriteFolderName
        )
        switch style {
        case .shelf:
            let pill = GalleryDockItems.read(model: model, systemImage: "book.fill") { page, count in
                L10n.Localizable.Gallery.Continue.short(page, count)
            }
            let comments = DockItem(
                title: L10n.Localizable.DetailView.Section.Title.comments, systemImage: "bubble.left", action: .comments
            )
            return DockContent(
                leading: favorite, primary: pill, trailing: .button(comments), anchorsFavoriteTip: model.isLoggedIn
            )
        case .wall:
            let pill = GalleryDockItems.read(model: model, systemImage: "play.fill") { page, count in
                L10n.Localizable.Gallery.Continue.short(page, count)
            }
            let more = DockTrailing.menu(
                title: L10n.Localizable.List.Action.more, systemImage: "ellipsis", menu: wallMoreMenu
            )
            return DockContent(
                leading: favorite, primary: pill, trailing: more, anchorsFavoriteTip: model.isLoggedIn
            )
        case .ledger:
            let pill = GalleryDockItems.read(model: model) { page, count in
                L10n.Localizable.Gallery.Continue.short(page, count)
            }
            let comments = DockItem(
                title: L10n.Localizable.CommentsView.Title.comments,
                systemImage: "bubble.left.and.bubble.right", action: .comments
            )
            var trailing = [comments]
            if sizeClass == .regular || chrome.isSidePane {
                let rate = DockItem(
                    title: Action.rate, systemImage: "star", action: .rate, isDimmed: !model.isLoggedIn
                )
                trailing.insert(rate, at: 0)
            }
            return DockContent(
                leading: favorite, primary: pill, trailing: .buttons(trailing), anchorsFavoriteTip: model.isLoggedIn
            )
        }
    }

    private var wallMoreMenu: DockMenu {
        let hasPage = model.detail != nil
        return DockMenu(sections: [
            DockMenuSection(entries: [
                DockMenuEntry(
                    title: L10n.Localizable.CommentsView.Title.comments, systemImage: "bubble.left", action: .comments
                ),
                DockMenuEntry(
                    title: L10n.Localizable.GalleryInfosView.Title.galleryInfos, systemImage: "info.circle",
                    action: .galleryInfos, isEnabled: hasPage
                ),
                DockMenuEntry(
                    title: Action.similar, systemImage: "photo.on.rectangle.angled",
                    action: .similarGalleries, isEnabled: model.similarGalleryKeyword != nil
                ),
            ]),
            DockMenuSection(entries: [
                DockMenuEntry(
                    title: Action.archive, systemImage: "arrow.down.circle",
                    action: .archive, isEnabled: model.canOpenArchives
                ),
                DockMenuEntry(
                    title: model.torrentsTitle, systemImage: "square.and.arrow.down",
                    action: .torrents, isEnabled: model.torrentCount > 0
                ),
            ]),
        ])
    }

    private func perform(_ action: DockAction) {
        guard !GalleryDockItems.perform(action, model: model, signIn: signIn) else { return }
        switch (style, action) {
        case (.wall(let search), .similarGalleries):
            if let keyword = model.similarGalleryKeyword { search(keyword) }
        case (.wall, .galleryInfos):
            model.destination = .galleryInfos
        case (.wall, .archive):
            model.showArchives()
        case (.wall, .torrents):
            model.showTorrents()
        case (.ledger(let rate), .rate):
            if model.isLoggedIn { rate() } else { signIn() }
        default:
            break
        }
    }
}

@MainActor
enum GalleryDockItems {
    static func favorite(
        model: GalleryDetailModel, selectedFolder: Int, folderName: (Int) -> String
    ) -> DockItem {
        let isFavorited = model.isFavorited
        return DockItem(
            title: isFavorited ? L10n.Localizable.List.Action.unfavorite : L10n.Localizable.List.Action.favorite,
            systemImage: isFavorited ? "heart.fill" : "heart",
            action: isFavorited ? .unfavorite : .favorite,
            menu: model.isLoggedIn
                ? folderMenu(isFavorited: isFavorited, selectedFolder: selectedFolder, folderName: folderName)
                : nil,
            isDimmed: !model.isLoggedIn
        )
    }

    private static func folderMenu(
        isFavorited: Bool, selectedFolder: Int, folderName: (Int) -> String
    ) -> DockMenu {
        let folders = FavoriteReport.folders.map { folder in
            DockMenuEntry(
                title: folderName(folder), action: .favoriteIn(folder: folder),
                isSelected: folder == selectedFolder
            )
        }
        var sections = [DockMenuSection(entries: folders)]
        if isFavorited {
            sections.append(DockMenuSection(entries: [
                DockMenuEntry(
                    title: L10n.Localizable.List.Action.unfavorite, systemImage: "heart.slash",
                    action: .unfavorite, isDestructive: true
                ),
            ]))
        }
        return DockMenu(sections: sections)
    }

    static func read(
        model: GalleryDetailModel, systemImage: String? = nil, progress: (Int, Int) -> String
    ) -> DockItem {
        let gid = model.gallery.gid
        return switch model.readingStatus {
        case .unread:
            DockItem(
                title: L10n.Localizable.Gallery.read, systemImage: systemImage, action: .read, readerGalleryID: gid
            )
        case .inProgress(let page):
            DockItem(
                title: L10n.Localizable.Gallery.continue, detail: progress(page, model.pageCount),
                spokenDetail: L10n.Localizable.Gallery.Continue.page(page, model.pageCount),
                systemImage: systemImage, action: .read, readerGalleryID: gid
            )
        case .finished:
            DockItem(
                title: L10n.Localizable.Gallery.readAgain, systemImage: systemImage,
                action: .read, readerGalleryID: gid
            )
        }
    }

    static func perform(_ action: DockAction, model: GalleryDetailModel, signIn: () -> Void) -> Bool {
        switch action {
        case .favorite:
            if model.isLoggedIn { model.quickFavorite() } else { signIn() }
        case .favoriteIn(let folder):
            model.favorite(category: folder)
        case .unfavorite:
            model.unfavorite()
        case .read:
            model.read()
        case .comments:
            model.destination = .comments(scrollTo: nil)
        default:
            return false
        }
        return true
    }
}

// MARK: - Favorite HUD, Credit, Rating Popover & Helpers

private struct GalleryFavoriteHUD: ViewModifier {
    let model: GalleryDetailModel
    @Binding var hud: HUDConfiguration?

    @Environment(UserStore.self) private var userStore

    func body(content: Content) -> some View {
        content
            .onChange(of: model.favoriteReport) { _, report in
                guard let report else { return }
                let name = userStore.favoriteFolderName(report.folder)
                hud = .symbol("heart.fill", title: L10n.Localizable.List.Favorited.hud(name))
                FavoriteTip.record(report)
            }
            .onChange(of: model.unfavoriteCount) { _, count in
                guard count > 0 else { return }
                hud = .symbol("heart.slash", title: L10n.Localizable.List.Favorited.Removed.hud)
            }
    }
}

/// Shared lazy gallery credit control: derives menu items purely from parsed titles without reading
/// `model.tagRows` during `body`, and resolves tag keywords lazily on tap.
struct GalleryCredit<Label: View>: View {
    let model: GalleryDetailModel
    let title: ShownGalleryTitle
    let search: (String) -> Void
    @ViewBuilder let label: Label

    private struct Entry: Identifiable {
        let id: String
        let name: String
        let kind: GalleryCreditSearch.Kind
        var systemImage: String { kind == .circle ? "person.2" : "paintbrush.pointed" }
    }

    var body: some View {
        let items = entries
        Group {
            if items.count > 1 {
                Menu {
                    ForEach(items) { item in
                        Button(
                            L10n.Localizable.List.Action.searchArtist(item.name),
                            systemImage: item.systemImage
                        ) {
                            search(model.creditSearchKeyword(for: item.name, kind: item.kind))
                        }
                    }
                } label: {
                    label
                }
                .menuStyle(.button)
                .menuOrder(.fixed)
            } else {
                Button {
                    if let item = items.first {
                        search(model.creditSearchKeyword(for: item.name, kind: item.kind))
                    }
                } label: {
                    label
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var entries: [Entry] {
        var result: [Entry] = []
        if let circle = title.parsed.circle, !circle.isEmpty {
            result.append(Entry(id: "c:\(circle)", name: circle, kind: .circle))
        }
        var seenArtists = Set<String>()
        for artist in title.parsed.artists.prefix(3) where !artist.isEmpty {
            if seenArtists.insert(artist.lowercased()).inserted {
                result.append(Entry(id: "a:\(artist)", name: artist, kind: .artist))
            }
        }
        return result
    }
}

struct GalleryRatingPopover: View {
    @Bindable var model: GalleryDetailModel
    var usesSmallCapsHeader = false

    @Environment(\.look) private var look
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var controlWidth: CGFloat = 0
    @State private var dragRating: Int?
    @GestureState private var isDragging = false

    private static let readoutFormat = FloatingPointFormatStyle<Double>.number
        .precision(.fractionLength(1))

    private var shownRating: Int { dragRating ?? model.userRating }

    var body: some View {
        VStack(spacing: Tokens.Spacing.small) {
            readout
            RatingControl(rating: $model.userRating) { model.rate($0) }
                .font(.title)
                .foregroundStyle(look.rating)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { controlWidth = $0 }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .updating($isDragging) { _, state, _ in state = true }
                        .onChanged { gesture in
                            dragRating = abs(gesture.translation.height) > 60 ? nil : rating(at: gesture.location.x)
                        }
                        .onEnded { _ in dragRating = nil }
                )
                .onChange(of: isDragging) { if !isDragging { dragRating = nil } }
        }
        .padding(.horizontal, Tokens.Spacing.xLarge)
        .padding(.vertical, Tokens.Spacing.large)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: model.ratingCommitCount)
        .presentationCompactAdaptation(.popover)
    }

    @ViewBuilder
    private var readout: some View {
        if shownRating > 0 {
            let value = (Double(shownRating) / 2).formatted(Self.readoutFormat)
            Text("\(value) ★")
                .font(.headline.monospacedDigit())
                .foregroundStyle(dragRating == nil ? look.label : look.rating)
                .contentTransition(.numericText())
        } else if usesSmallCapsHeader {
            Text(Action.rate).ledgerSmallCaps()
        } else {
            Text(Action.rate)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(look.secondaryLabel)
        }
    }

    private func rating(at x: CGFloat) -> Int {
        guard controlWidth > 0 else { return model.userRating }
        let effectiveX = layoutDirection == .rightToLeft ? controlWidth - x : x
        let halfStars = Int((effectiveX / (controlWidth / 5) * 2).rounded(.down)) + 1
        return min(max(halfStars, 1), 10)
    }
}

extension GalleryDetailModel {
    private static let tileRatingFormat = FloatingPointFormatStyle<Double>.number
        .precision(.fractionLength(0...1))

    var torrentsTitle: String {
        torrentCount > 0 ? Action.Torrents.count(torrentCount) : Action.torrents
    }

    var formattedUserRating: String? {
        guard userRating > 0 else { return nil }
        return "\((Double(userRating) / 2).formatted(Self.tileRatingFormat)) ★"
    }
}

@MainActor
extension AppError {
    var savedPageNotice: String {
        self == .networkingFailed
            ? L10n.Localizable.Gallery.offline
            : L10n.Localizable.Gallery.SavedCopy.refreshFailed
    }

    var needsSignIn: Bool {
        switch self {
        case .loginRequired, .exhentaiAccessDenied, .challenged: true
        default: false
        }
    }
}
