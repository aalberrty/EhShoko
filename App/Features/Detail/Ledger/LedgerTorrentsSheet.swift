import EhFeatures
import EhModels
import SwiftUI

/// The torrents as a ruled table on the sheet's own glass. A tap copies the magnet link; a
/// swipe shares the torrent file.
struct LedgerTorrentsSheet: View {
    let gallery: Gallery

    var body: some View {
        TorrentsSheet(gallery: gallery, hasCloseButton: true) { model in
            List(model.torrents) { torrent in
                Button { model.copyMagnet(of: torrent) } label: {
                    LedgerTorrentRow(torrent: torrent)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .swipeActions {
                    Button(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "arrow.down.doc.fill") {
                        model.shareFile(of: torrent)
                    }
                    .tint(.accentColor)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        } failure: {
            SheetFailure(error: $0, retry: $1)
        }
    }
}

/// One torrent: its file name, then seeds, peers and downloads in small capitals, the uploader
/// and date, and the size trailing.
private struct LedgerTorrentRow: View {
    let torrent: GalleryTorrent

    @Environment(\.look) private var look

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(torrent.fileName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(look.label)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 10) {
                    figure(torrent.seedCount, systemImage: "arrow.up")
                    figure(torrent.peerCount, systemImage: "arrow.down")
                    figure(torrent.downloadCount, systemImage: "checkmark")
                }
                Text("\(torrent.uploader) · \(torrent.postedDate.shortDateAndTime)")
                    .ledgerSmallCaps()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(torrent.fileSize)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(1)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func figure(_ value: Int, systemImage: String) -> some View {
        Label(value.formatted(), systemImage: systemImage)
            .labelStyle(LedgerFigureLabelStyle())
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(look.secondaryLabel)
    }
}

private struct LedgerFigureLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}
