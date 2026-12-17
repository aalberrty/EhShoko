import EhFeatures
import EhModels
import SwiftUI

/// A gallery's torrents: what every design's sheet does around its rows. A tap copies the
/// magnet link; swiping shares the torrent file.
struct TorrentsSheet<Rows: View, Failure: View>: View {
    @State private var model: TorrentsModel
    @State private var hud: HUDConfiguration?
    private let hasCloseButton: Bool
    private let rows: (TorrentsModel) -> Rows
    private let failure: (AppError, @escaping () -> Void) -> Failure

    init(
        gallery: Gallery, hasCloseButton: Bool = false,
        @ViewBuilder rows: @escaping (TorrentsModel) -> Rows,
        @ViewBuilder failure: @escaping (AppError, @escaping () -> Void) -> Failure
    ) {
        _model = State(initialValue: TorrentsModel(
            gid: gallery.gid, token: gallery.token, galleryURL: gallery.galleryURL
        ))
        self.hasCloseButton = hasCloseButton
        self.rows = rows
        self.failure = failure
    }

    var body: some View {
        RowsSheet(
            title: L10n.Localizable.TorrentsView.Title.torrents, hasCloseButton: hasCloseButton,
            hasRows: !model.torrents.isEmpty, error: model.loadingState.failed
        ) {
            rows(model)
        } failure: { error in
            failure(error, model.retry)
        }
        .task { await model.load() }
        .hud($hud)
        .onChange(of: model.copyCount) { hud = .copiedToClipboard }
        .sensoryFeedback(.success, trigger: model.copyCount)
        .sensoryFeedback(.impact(weight: .light), trigger: model.sharedFile) { _, file in file != nil }
        .sheet(item: $model.sharedFile) { file in
            ActivityView(items: [file.url])
                .presentationDetents([.medium, .large])
        }
    }
}

/// The torrents as a grouped list that lets the sheet's glass show through, each row on `ground`.
struct TorrentsList: View {
    let model: TorrentsModel
    let ground: Color

    @Environment(\.lookTint) private var tint

    var body: some View {
        List(model.torrents) { torrent in
            TorrentRow(torrent: torrent) { model.copyMagnet(of: torrent) }
                .listRowBackground(ground)
                .swipeActions {
                    Button(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up") {
                        model.shareFile(of: torrent)
                    }
                    // A swipe action's button takes its colour from its own tint only.
                    .tint(tint)
                }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }
}

private struct TorrentRow: View {
    let torrent: GalleryTorrent
    let copy: () -> Void

    @Environment(\.look) private var look

    var body: some View {
        Button(action: copy) {
            VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
                Text(torrent.fileName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(look.label)
                    .multilineTextAlignment(.leading)
                HStack(spacing: Tokens.Spacing.medium) {
                    figure(torrent.seedCount, systemImage: "arrow.up.circle")
                    figure(torrent.peerCount, systemImage: "arrow.down.circle")
                    figure(torrent.downloadCount, systemImage: "checkmark.circle")
                    Spacer(minLength: 0)
                    Text(torrent.fileSize)
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(1)
                Text(verbatim: "\(torrent.uploader) · \(torrent.postedDate.shortDateAndTime)")
                    .font(.caption)
                    .foregroundStyle(look.tertiaryLabel)
                    .lineLimit(1)
            }
            .padding(.vertical, Tokens.Spacing.xxSmall)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func figure(_ value: Int, systemImage: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
            Text(value.formatted())
        }
    }
}
