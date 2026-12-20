import EhFeatures
import EhModels
import SwiftUI

// MARK: - LedgerGalleryInfosView

/// Gallery metadata formatted as a ruled Ledger table; tapping any non-empty value copies it.
struct LedgerGalleryInfosView: View {
    @State private var model: GalleryInfosModel
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    init(gallery: Gallery, detail: GalleryDetail) {
        _model = State(initialValue: GalleryInfosModel(gallery: gallery, detail: detail))
    }

    var body: some View {
        ScrollView {
            LedgerRuledTable(
                items: model.rows(fileSize: LedgerGalleryFacts.size(of: model.detail)),
                columns: typeSize.isAccessibilitySize ? 1 : 2
            ) { row in
                Button {
                    if let value = row.value { model.copy(value) }
                } label: {
                    LedgerLabelledCell(label: row.title) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(row.value ?? L10n.Localizable.GalleryInfosView.Value.none)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(row.value == nil ? look.tertiaryLabel : look.label)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if row.value != nil {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption2)
                                    .foregroundStyle(look.tertiaryLabel)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(row.value == nil)
                .accessibilityHint(
                    row.value == nil ? "" : L10n.Localizable.ReadingView.ContextMenu.Button.copy
                )
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background { look.background.ignoresSafeArea() }
        .galleryInfosScreen(model)
    }
}

// MARK: - LedgerArchivesSheet (Preserves SheetCloseButton Contract)

struct LedgerArchivesSheet: View {
    let gallery: Gallery
    let archiveURL: URL
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint

    var body: some View {
        // Ledger sheets always include a Close button (`AccessibilityWalks.swift:109`).
        ArchivesSheet(gallery: gallery, archiveURL: archiveURL, hasCloseButton: true) { model in
            List {
                Section {
                    ForEach(model.archives) { archive in
                        Button {
                            model.select(archive)
                        } label: {
                            row(archive, isSelected: archive.resolution == model.selection)
                        }
                        .disabled(!archive.isValid)
                    }
                } footer: {
                    ArchiveFunds(isAnimated: true).font(.subheadline.weight(.semibold)).padding(.top, 8)
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .bottom) {
                Button(action: model.sendDownloadCommand) {
                    Text(L10n.Localizable.ArchivesView.Button.downloadToHathClient)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(onTint)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(model.selection == nil)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
        } failure: {
            SheetFailure(error: $0, retry: $1)
        }
    }

    private func row(_ archive: GalleryArchive.HathArchive, isSelected: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(look.tertiaryLabel))
            Text(archive.resolution.localizedName)
                .font(.body.weight(.semibold))
                .foregroundStyle(archive.isValid ? look.label : look.tertiaryLabel)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(archive.fileSize)
                    .font(.subheadline)
                    .foregroundStyle(archive.isValid ? look.label : look.tertiaryLabel)
                Text(archive.price)
                    .font(.caption)
                    .foregroundStyle(archive.isValid ? look.secondaryLabel : look.tertiaryLabel)
            }
            .monospacedDigit()
            .lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - LedgerTorrentsSheet (Preserves SheetCloseButton Contract)

struct LedgerTorrentsSheet: View {
    let gallery: Gallery

    var body: some View {
        // Ledger sheets always include a Close button (`AccessibilityWalks.swift:109`).
        TorrentsSheet(gallery: gallery, hasCloseButton: true) { model in
            List(model.torrents) { torrent in
                Button {
                    model.copyMagnet(of: torrent)
                } label: {
                    LedgerTorrentRow(torrent: torrent)
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .swipeActions {
                    Button(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up") {
                        model.shareFile(of: torrent)
                    }
                    .tint(.accentColor)
                }
                .contextMenu {
                    Button(L10n.Localizable.ReadingView.ContextMenu.Button.copy, systemImage: "doc.on.doc") {
                        model.copyMagnet(of: torrent)
                    }
                    Button(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up") {
                        model.shareFile(of: torrent)
                    }
                }
                .accessibilityHint(L10n.Localizable.ReadingView.ContextMenu.Button.copy)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        } failure: {
            SheetFailure(error: $0, retry: $1)
        }
    }
}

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
            Image(systemName: "doc.on.doc")
                .font(.caption)
                .foregroundStyle(look.tertiaryLabel)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func figure(_ value: Int, systemImage: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: systemImage)
            Text(value.formatted())
        }
        .font(.caption.weight(.medium))
        .monospacedDigit()
        .foregroundStyle(look.secondaryLabel)
    }
}

// MARK: - LedgerTagDetailSheet (Preserves SheetCloseButton Contract)

struct LedgerTagDetailSheet: View {
    let detail: TagDetail
    let model: GalleryDetailModel

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look
    @State private var hud: HUDConfiguration?
    @State private var searchCount = 0

    var body: some View {
        let chip = model.tagRows.lazy.flatMap(\.chips).first { $0.detail == detail }
        NavigationStack {
            List {
                Section {
                    header(chip).listRowSeparator(.hidden)
                    if !detail.imageURLs.isEmpty {
                        images
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                    }
                }
                .listRowBackground(Color.clear)
                if let chip {
                    Section { actions(chip) }.listRowBackground(Color.clear)
                }
                if !detail.links.isEmpty {
                    Section {
                        ForEach(detail.links, id: \.self) { url in
                            Link(destination: url) {
                                Label(url.absoluteString, systemImage: "link").lineLimit(2)
                            }
                        }
                    } header: {
                        Text(L10n.Localizable.TagDetailView.Section.Title.links).ledgerSmallCaps()
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .hud($hud)
        .onChange(of: model.operationErrorCount) { _, count in
            guard count > 0 else { return }
            hud = .error(caption: model.operationError?.alertText)
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: searchCount)
        .sensoryFeedback(trigger: model.feedback) { _, feedback in
            feedback.map { $0.isSuccess ? .success : .error }
        }
    }

    private var images: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(detail.imageURLs, id: \.self) { url in
                    RemoteImage(
                        url: url, width: 110, height: 110 / Tokens.Aspect.preview, cornerRadius: 4
                    )
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .frame(height: 110 / Tokens.Aspect.preview)
    }

    @ViewBuilder
    private func actions(_ chip: DetailTagChip) -> some View {
        Button {
            searchCount += 1
            dismiss()
            stack?.push(.search(keyword: chip.searchKeyword))
        } label: {
            Label(L10n.Localizable.SearchView.Title.search, systemImage: "magnifyingglass")
                .foregroundStyle(look.label)
        }
        if model.isLoggedIn {
            ForEach(chip.votes) { vote in
                Button {
                    model.voteTag(chip, vote: vote.id)
                } label: {
                    Label(vote.title, systemImage: vote.systemImage).foregroundStyle(look.label)
                }
            }
        }
    }

    private func header(_ chip: DetailTagChip?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let namespace = chip?.content.rawNamespace {
                let tagNamespace = TagNamespace(rawValue: namespace)
                Text(tagNamespace?.localizedName ?? namespace).ledgerSmallCaps(tagNamespace?.markColor)
            }
            Text(detail.title.removingEmojiPresentation)
                .font(.title2.bold())
                .fontDesign(look.titleDesign)
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
            if !detail.description.isEmpty {
                Text(detail.description)
                    .font(.subheadline)
                    .foregroundStyle(look.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
