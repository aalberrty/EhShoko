import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// The screens opened from a gallery page, which belong to the gallery part and share its
/// model: the pushed ones (`Route.detailChild`: comments, all previews, gallery infos) and the
/// sheets (tag detail, archives, torrents, the comment composer). With `GalleryPage`, the
/// place that reads `designGallery`.
///
/// A pushed child keeps the page's place in the chrome: it declares its own dock (Comments:
/// one pill, "Write a comment") or none.
struct GalleryChildScreen: View {
    private let destination: DetailDestination
    private let model: GalleryDetailModel

    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    /// A pushed child screen.
    init(route: DetailChildRoute) {
        self.init(sheet: route.destination, model: route.parent)
    }

    /// The content of a sheet the page's shared host presents. Each sets its own detents.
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
            ArchivesSheet(gallery: model.gallery, archiveURL: archiveURL) {
                ArchivesList(model: $0, ground: look.surface)
            } failure: {
                SheetFailure(error: $0, retry: $1)
            }
        case .wall:
            ArchivesSheet(gallery: model.gallery, archiveURL: archiveURL) {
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
            TorrentsSheet(gallery: model.gallery) {
                TorrentsList(model: $0, ground: look.surface)
            } failure: {
                SheetFailure(error: $0, retry: $1)
            }
        case .wall:
            TorrentsSheet(gallery: model.gallery) {
                TorrentsList(model: $0, ground: look.fill2)
            } failure: {
                WallSheetFailure(error: $0, retry: $1)
            }
        case .ledger:
            LedgerTorrentsSheet(gallery: model.gallery)
        }
    }
}
