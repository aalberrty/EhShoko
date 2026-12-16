import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// A gallery's Hentai@Home archive options, sent to the H@H client: what every design's sheet
/// does around its rows. Until there are any it shows a spinner, or `failure`.
struct ArchivesSheet<Rows: View, Failure: View>: View {
    @State private var model: ArchivesModel
    private let hasCloseButton: Bool
    private let rows: (ArchivesModel) -> Rows
    private let failure: (AppError, @escaping () -> Void) -> Failure

    init(
        gallery: Gallery, archiveURL: URL, hasCloseButton: Bool = false,
        @ViewBuilder rows: @escaping (ArchivesModel) -> Rows,
        @ViewBuilder failure: @escaping (AppError, @escaping () -> Void) -> Failure
    ) {
        _model = State(initialValue: ArchivesModel(gallery: gallery, archiveURL: archiveURL))
        self.hasCloseButton = hasCloseButton
        self.rows = rows
        self.failure = failure
    }

    var body: some View {
        RowsSheet(
            title: L10n.Localizable.ArchivesView.Title.archives, hasCloseButton: hasCloseButton,
            hasRows: !model.archives.isEmpty, error: model.loadingState.failed
        ) {
            rows(model)
        } failure: { error in
            failure(error, model.retry)
        }
        .task { await model.load() }
        .hud(model.downloadHUD, dismiss: model.dismissDownloadResult)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: model.selectionCount)
        .sensoryFeedback(trigger: model.feedback) { _, feedback in
            feedback.map { $0.isSuccess ? .success : .error }
        }
    }
}

extension ArchivesModel {
    fileprivate var downloadHUD: HUDConfiguration? {
        switch download {
        case .communicating: .communicating
        case .finished(.success(let message)): .success(caption: message)
        case .finished(.hathClientNotFound): .error(caption: L10n.Localizable.Website.Response.hathClientNotFound)
        case .finished(.hathClientNotOnline): .error(caption: L10n.Localizable.Website.Response.hathClientNotOnline)
        case .finished(.invalidResolution): .error(caption: L10n.Localizable.Website.Response.invalidResolution)
        case .finished(.failed): .error
        case nil: nil
        }
    }
}

/// The options as a grouped list that lets the sheet's glass show through, each row on `ground`:
/// a resolution, its size and its cost, checked when chosen, and the command under them.
struct ArchivesList: View {
    let model: ArchivesModel
    let ground: Color

    var body: some View {
        List {
            Section {
                ForEach(model.archives) { archive in
                    ArchiveRow(archive: archive, isSelected: archive.resolution == model.selection) {
                        model.select(archive)
                    }
                    .listRowBackground(ground)
                }
            } footer: {
                ArchiveFunds(isAnimated: true)
                    .font(.subheadline.weight(.medium))
            }
            Section {
                Button(L10n.Localizable.ArchivesView.Button.downloadToHathClient, action: model.sendDownloadCommand)
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .disabled(model.selection == nil)
                    .listRowBackground(ground)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }
}

/// One the site does not offer is greyed out.
private struct ArchiveRow: View {
    let archive: GalleryArchive.HathArchive
    let isSelected: Bool
    let select: () -> Void

    @Environment(\.look) private var look

    var body: some View {
        Button(action: select) {
            HStack(spacing: Tokens.Spacing.medium) {
                Text(archive.resolution.localizedName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(archive.isValid ? look.label : look.tertiaryLabel)
                Spacer(minLength: Tokens.Spacing.small)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(archive.fileSize)
                        .font(.subheadline)
                        .foregroundStyle(archive.isValid ? look.label : look.tertiaryLabel)
                    Text(archive.price)
                        .font(.caption)
                        .foregroundStyle(archive.isValid ? look.secondaryLabel : look.tertiaryLabel)
                }
                .monospacedDigit()
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.tint)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .lineLimit(1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!archive.isValid)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The account's GP and credits, once they are known.
struct ArchiveFunds: View {
    var isAnimated = false

    @Environment(UserStore.self) private var userStore
    @Environment(\.look) private var look

    var body: some View {
        if let galleryPoints = userStore.galleryPoints.flatMap({ Int($0) }),
           let credits = userStore.credits.flatMap({ Int($0) }) {
            HStack(spacing: Tokens.Spacing.xLarge) {
                Label(galleryPoints.formatted(), systemImage: "g.circle.fill")
                Label(credits.formatted(), systemImage: "c.circle.fill")
            }
            .monospacedDigit()
            .foregroundStyle(look.secondaryLabel)
            .lineLimit(1)
            .contentTransition(isAnimated ? .numericText() : .identity)
            .animation(isAnimated ? .default : nil, value: galleryPoints)
            .animation(isAnimated ? .default : nil, value: credits)
        }
    }
}
