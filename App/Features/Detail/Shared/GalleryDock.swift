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

    @Environment(UserStore.self) private var userStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.chrome) private var chrome

    func body(content: Content) -> some View {
        content.dock(dockContent) { perform($0) }
    }

    private var dockContent: DockContent {
        let favorite = GalleryDockItems.favorite(model: model, folderName: userStore.favoriteFolderName)
        switch style {
        case .shelf:
            let pill = GalleryDockItems.read(model: model, systemImage: "book.fill") { page, count in
                L10n.Localizable.Gallery.Continue.page(page, count)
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
                L10n.Localizable.Gallery.Continue.page(page, count)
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
    static func favorite(model: GalleryDetailModel, folderName: (Int) -> String) -> DockItem {
        let isFavorited = model.isFavorited
        return DockItem(
            title: isFavorited ? L10n.Localizable.List.Action.unfavorite : L10n.Localizable.List.Action.favorite,
            systemImage: isFavorited ? "heart.fill" : "heart",
            action: isFavorited ? .unfavorite : .favorite,
            menu: model.isLoggedIn ? folderMenu(isFavorited: isFavorited, folderName: folderName) : nil,
            isDimmed: !model.isLoggedIn
        )
    }

    private static func folderMenu(isFavorited: Bool, folderName: (Int) -> String) -> DockMenu {
        let folders = FavoriteReport.folders.map { folder in
            DockMenuEntry(title: folderName(folder), action: .favoriteIn(folder: folder))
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
        content.onChange(of: model.favoriteReport) { _, report in
            guard let report else { return }
            let name = userStore.favoriteFolderName(report.folder)
            hud = .symbol("heart.fill", title: L10n.Localizable.List.Favorited.hud(name))
            FavoriteTip.record(report)
        }
    }
}

/// Shared lazy gallery credit control: resolves search targets only when tapped or opened
/// instead of running an eager `.task` on initial detail presentation.
struct GalleryCredit<Label: View>: View {
    let model: GalleryDetailModel
    let title: ShownGalleryTitle
    let search: (String) -> Void
    @ViewBuilder let label: Label

    var body: some View {
        let names = title.parsed.artists.count + (title.parsed.circle == nil ? 0 : 1)
        Group {
            if names > 1 {
                Menu {
                    ForEach(searches) { target in
                        Button(
                            L10n.Localizable.List.Action.searchArtist(target.name),
                            systemImage: target.systemImage
                        ) {
                            search(target.keyword)
                        }
                    }
                } label: {
                    label
                }
                .menuStyle(.button)
                .menuOrder(.fixed)
            } else {
                Button {
                    if let target = searches.first { search(target.keyword) }
                } label: {
                    label
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var searches: [GalleryCreditSearch] {
        var gallery = model.gallery
        gallery.title = title.full
        if !model.tagRows.isEmpty { gallery.tags = model.tagRows.map(\.tag) }
        return GalleryCreditSearch.targets(for: GalleryEntry(gallery: gallery))
    }
}

private struct GalleryRatingPopover: View {
    @Bindable var model: GalleryDetailModel
    @Environment(\.look) private var look

    var body: some View {
        RatingControl(rating: $model.userRating) { model.rate($0) }
            .font(.title)
            .foregroundStyle(look.rating)
            .padding(.horizontal, Tokens.Spacing.xLarge)
            .padding(.vertical, Tokens.Spacing.large)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: model.ratingCommitCount)
            .presentationCompactAdaptation(.popover)
    }
}

extension GalleryDetailModel {
    var torrentsTitle: String {
        torrentCount > 0 ? Action.Torrents.count(torrentCount) : Action.torrents
    }
}

extension [GalleryTag] {
    var sayTranslated: Bool {
        contains { tag in
            tag.namespace == .language && tag.contents.contains { $0.text == "translated" }
        }
    }
}

@MainActor
extension AppError {
    var savedPageNotice: String {
        self == .networkingFailed ? L10n.Localizable.Gallery.offline : headline ?? L10n.Localizable.Gallery.offline
    }
}
