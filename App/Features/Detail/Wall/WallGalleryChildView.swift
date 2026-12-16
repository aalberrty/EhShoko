import EhFeatures
import EhModels
import SwiftUI

/// A screen pushed from Wall's gallery page (`wall.md` section 4, "Child screens"): the
/// comments, the wall of every page's preview, the gallery's details. Each shares the page's
/// model through the route.
struct WallGalleryChildView: View {
    let route: DetailChildRoute

    var body: some View {
        let model = route.parent
        switch route.destination {
        case .comments(let commentID):
            WallCommentsView(detail: model, scrollTo: commentID)
        case .previews:
            WallPreviewsWall(detail: model)
        case .galleryInfos:
            if let detail = model.detail {
                GalleryInfosScreen(gallery: model.gallery, detail: detail)
            }
        case .archives, .torrents, .tagDetail, .reader:
            EmptyView()
        }
    }
}

/// The content of a sheet the page asked for: a tag's details, the archive options and the
/// torrents at the medium height. `GalleryPage` presents it; each sets its own detents.
struct WallGallerySheet: View {
    let destination: DetailDestination
    let model: GalleryDetailModel

    @Environment(\.look) private var look

    var body: some View {
        switch destination {
        case .archives(let archiveURL):
            ArchivesSheet(gallery: model.gallery, archiveURL: archiveURL) {
                ArchivesList(model: $0, ground: look.fill2)
            } failure: {
                WallSheetFailure(error: $0, retry: $1)
            }
        case .torrents:
            TorrentsSheet(gallery: model.gallery) {
                TorrentsList(model: $0, ground: look.fill2)
            } failure: {
                WallSheetFailure(error: $0, retry: $1)
            }
        case .tagDetail(let detail):
            WallTagDetailSheet(detail: detail, model: model)
        case .comments, .previews, .galleryInfos, .reader:
            EmptyView()
        }
    }
}

/// A sheet's content could not be loaded: what went wrong and Retry as a fill, because the
/// sheet under it is glass below full height.
private struct WallSheetFailure: View {
    let error: AppError
    let retry: () -> Void

    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: Tokens.Spacing.medium) {
            Image(systemName: error.symbol.rawValue)
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(look.tertiaryLabel)
                .accessibilityHidden(true)
            Text(error.alertText)
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
                .multilineTextAlignment(.center)
            WallRetryButton(retry: retry)
        }
        .padding(.horizontal, Tokens.Spacing.xLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
