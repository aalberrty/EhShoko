import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - RowsSheet & SheetFailure

/// Medium-detent sheet over a gallery page showing rows once loaded, or failure/loading state.
struct RowsSheet<Rows: View, Failure: View>: View {
    let title: String
    let hasCloseButton: Bool
    let hasRows: Bool
    let error: AppError?
    @ViewBuilder let rows: () -> Rows
    @ViewBuilder let failure: (AppError) -> Failure

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if hasRows {
                    rows()
                } else if let error {
                    failure(error)
                } else {
                    LoadingStateView()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if hasCloseButton {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct SheetFailure: View {
    let error: AppError
    let retry: () -> Void

    var body: some View {
        ErrorStateView(error: error, retry: retry)
            .statusActionForm(.filled)
    }
}

// MARK: - ArchivesSheet, ArchivesList & ArchiveFunds

/// Gallery H@H archive options sheet. Shelf & Wall pass `hasCloseButton: false`; Ledger passes `true`.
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
        case .finished(.failed(let error)):
            HUDConfiguration(
                kind: .error,
                title: L10n.Localizable.Hud.Error.hathFailed,
                caption: error == .unknown ? nil : error.alertText
            )
        case nil: nil
        }
    }
}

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

// MARK: - TorrentsSheet & TorrentsList

/// Gallery torrents sheet: tap copies magnet link; swipe shares torrent file.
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

    private var activeHUD: HUDConfiguration? {
        model.isDownloadingShare ? .loading : hud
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
        .hud(activeHUD) { hud = nil }
        .onChange(of: model.copyCount) { hud = .copiedToClipboard }
        .onChange(of: model.shareErrorCount) { _, count in
            guard count > 0 else { return }
            hud = .error(caption: model.shareError?.alertText)
        }
        .sensoryFeedback(.success, trigger: model.copyCount)
        .sensoryFeedback(.impact(weight: .light), trigger: model.sharedFile) { _, file in file != nil }
        .sheet(item: $model.sharedFile) { file in
            ActivityView(items: [file.url])
                .presentationDetents([.medium, .large])
        }
    }
}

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
                    .tint(tint)
                }
                .contextMenu {
                    Button(L10n.Localizable.ReadingView.ContextMenu.Button.copy, systemImage: "doc.on.doc") {
                        model.copyMagnet(of: torrent)
                    }
                    Button(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up") {
                        model.shareFile(of: torrent)
                    }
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
            HStack(alignment: .center, spacing: Tokens.Spacing.small) {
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
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(look.tertiaryLabel)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, Tokens.Spacing.xxSmall)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(L10n.Localizable.ReadingView.ContextMenu.Button.copy)
    }

    private func figure(_ value: Int, systemImage: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
            Text(value.formatted())
        }
    }
}

// MARK: - GalleryInfosScreen

struct GalleryInfosScreen: View {
    @State private var model: GalleryInfosModel
    @Environment(\.look) private var look

    init(gallery: Gallery, detail: GalleryDetail) {
        _model = State(initialValue: GalleryInfosModel(gallery: gallery, detail: detail))
    }

    var body: some View {
        let fileSize = model.detail.sizeCount.formatted() + " " + model.detail.sizeType
        List {
            ForEach(model.sections(fileSize: fileSize)) { section in
                Section {
                    ForEach(section.rows) { row in
                        Button {
                            if let value = row.value { model.copy(value) }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: Tokens.Spacing.small) {
                                Text(row.title).foregroundStyle(look.label)
                                Spacer(minLength: Tokens.Spacing.small)
                                Text(row.value ?? L10n.Localizable.GalleryInfosView.Value.none)
                                    .font(.subheadline)
                                    .foregroundStyle(row.value == nil ? look.tertiaryLabel : look.secondaryLabel)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.trailing)
                                if row.value != nil {
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption2)
                                        .foregroundStyle(look.tertiaryLabel)
                                        .accessibilityHidden(true)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(row.value == nil)
                        .listRowBackground(look.raised)
                        .listRowSeparatorTint(look.separator)
                        .accessibilityHint(
                            row.value == nil ? "" : L10n.Localizable.ReadingView.ContextMenu.Button.copy
                        )
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(look.surface)
        .galleryInfosScreen(model)
    }
}

extension View {
    func galleryInfosScreen(_ model: GalleryInfosModel) -> some View {
        modifier(GalleryInfosFrame(model: model))
    }
}

private struct GalleryInfosFrame: ViewModifier {
    let model: GalleryInfosModel
    @State private var hud: HUDConfiguration?

    func body(content: Content) -> some View {
        content
            .navigationTitle(L10n.Localizable.GalleryInfosView.Title.galleryInfos)
            .navigationBarTitleDisplayMode(.inline)
            .hud($hud)
            .onChange(of: model.copyCount) { hud = .copiedToClipboard }
            .sensoryFeedback(.success, trigger: model.copyCount)
    }
}

struct GalleryInfoRow: Identifiable {
    let title: String
    let value: String?
    var id: String { title }
}

struct GalleryInfoSection: Identifiable {
    let id: String
    let rows: [GalleryInfoRow]
}

extension GalleryInfosModel {
    func sections(fileSize: String) -> [GalleryInfoSection] {
        typealias Title = L10n.Localizable.GalleryInfosView.Title
        typealias Value = L10n.Localizable.GalleryInfosView.Value
        let overview = [
            GalleryInfoRow(title: Title.title, value: detail.title),
            GalleryInfoRow(title: Title.japaneseTitle, value: detail.jpnTitle),
            GalleryInfoRow(title: Title.category, value: detail.category.localizedName),
            GalleryInfoRow(title: Title.uploader, value: detail.uploader),
            GalleryInfoRow(title: Title.postedDate, value: detail.postedDate.shortDateAndTime),
            GalleryInfoRow(title: Title.language, value: detail.language.localizedName),
            GalleryInfoRow(title: Title.visibility, value: detail.visibility.localizedName),
        ]
        let stats = [
            GalleryInfoRow(title: Title.pageCount, value: String(detail.pageCount)),
            GalleryInfoRow(title: Title.fileSize, value: fileSize),
            GalleryInfoRow(
                title: Title.averageRating,
                value: detail.rating.formatted(.number.precision(.fractionLength(2)))
            ),
            GalleryInfoRow(title: Title.ratingCount, value: String(detail.ratingCount)),
            GalleryInfoRow(title: Title.myRating, value: detail.userRating == 0 ? nil : detail.userRating.formatted()),
            GalleryInfoRow(title: Title.favoritedTimes, value: String(detail.favoritedCount)),
            GalleryInfoRow(title: Title.favorited, value: detail.isFavorited ? Value.yes : Value.no),
            GalleryInfoRow(title: Title.torrentCount, value: String(detail.torrentCount)),
        ]
        let technical = [
            GalleryInfoRow(title: Title.id, value: detail.gid),
            GalleryInfoRow(title: Title.token, value: gallery.token),
            GalleryInfoRow(title: Title.galleryURL, value: gallery.galleryURL?.absoluteString),
            GalleryInfoRow(title: Title.coverURL, value: detail.coverURL?.absoluteString),
            GalleryInfoRow(title: Title.archiveURL, value: detail.archiveURL?.absoluteString),
            GalleryInfoRow(title: Title.torrentURL, value: torrentURL.absoluteString),
            GalleryInfoRow(title: Title.parentURL, value: detail.parentURL?.absoluteString),
        ]
        return [
            GalleryInfoSection(id: "overview", rows: overview),
            GalleryInfoSection(id: "stats", rows: stats),
            GalleryInfoSection(id: "technical", rows: technical),
        ]
    }

    func rows(fileSize: String) -> [GalleryInfoRow] {
        sections(fileSize: fileSize).flatMap(\.rows)
    }
}
