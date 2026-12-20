import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Wall's all-previews grid with pinch-to-step column density (3/5) and O(1) math scroll positioning.
struct WallPreviewsWall: View {
    let detail: GalleryDetailModel
    private let opensAt: Int?

    @State private var model: PreviewsModel
    @State private var isDense = false
    @State private var position: ScrollPosition
    @State private var scroll = WallPreviewsScroll()
    @State private var width: CGFloat = 0
    @State private var cue = WallPreviewsCue.rest
    @State private var hud: HUDConfiguration?
    @State private var stepCount = 0

    @Environment(\.chrome) private var chrome
    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .caption2) private var numberHeight: CGFloat = 14

    init(detail: GalleryDetailModel) {
        self.detail = detail
        _model = State(initialValue: PreviewsModel(detail))
        let lastRead = detail.readingProgress ?? 0
        opensAt = lastRead > 1 ? lastRead : nil
        // Always start with an unpositioned `ScrollPosition` and jump in O(1) math once layout
        // settles, avoiding SwiftUI's O(N) ID scan across lazy grid items.
        _position = State(initialValue: ScrollPosition(idType: Int.self))
    }

    var body: some View {
        let layout = WallPreviewsLayout(isDense: isDense, width: width, numberHeight: numberHeight)
        let gid = model.gallery.gid
        let lastRead = detail.readingProgress ?? 0
        ScrollView {
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: WallPreviewsLayout.columnSpacing), count: layout.columns
                ),
                spacing: WallPreviewsLayout.rowSpacing
            ) {
                ForEach(1..<(model.pageCount + 1), id: \.self) { index in
                    WallPreviewCell(
                        index: index, thumbnail: model.preview(at: index), failed: model.hasFailed(at: index),
                        isCurrent: index == lastRead, numberHeight: numberHeight
                    )
                    .equatable()
                    .readerSource(.preview(gid: gid, page: index))
                    .contentShape(.rect)
                    .onTapGesture { model.select(index) }
                    .onAppear { model.thumbnailAppeared(index) }
                    .onDisappear { model.thumbnailDisappeared(index) }
                }
            }
            .padding(.horizontal, WallPreviewsLayout.margin)
            .padding(.vertical, WallPreviewsLayout.rowSpacing)
            .background { ScrollViewPinch { step(dense: $0 < 0) } }
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: PreviewScrollMark.self, of: PreviewScrollMark.init) { _, mark in
            scroll.mark = mark
            openAtPageLastRead(mark)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .scaleEffect(cue.scale)
        .opacity(cue.opacity)
        .background { (chrome.isSidePane ? look.surface : look.background).ignoresSafeArea() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { densityMenu }
        }
        .hud($hud)
        .sensoryFeedback(.selection, trigger: stepCount)
        .previewsScreen(model, detail: detail)
    }

    private func openAtPageLastRead(_ mark: PreviewScrollMark) {
        guard let opensAt, !scroll.hasOpened, mark.container.height > 0, mark.contentHeight > mark.container.height
        else { return }
        scroll.hasOpened = true
        guard mark.offset + mark.topInset < 1 else { return }
        let page = min(max(opensAt, 1), max(model.pageCount, 1))
        let layout = WallPreviewsLayout(isDense: isDense, width: mark.container.width, numberHeight: numberHeight)
        let rowHeight = layout.pitch - WallPreviewsLayout.rowSpacing
        let rowTop = WallPreviewsLayout.rowSpacing + CGFloat((page - 1) / layout.columns) * layout.pitch
        let visible = mark.container.height - mark.topInset - mark.bottomInset
        let centered = rowTop + rowHeight / 2 - mark.topInset - visible / 2
        let minOffset = -mark.topInset
        let maxOffset = max(mark.contentHeight - mark.container.height + mark.bottomInset, minOffset)
        let offset = min(max(centered, minOffset), maxOffset)
        guard offset > minOffset + 1 else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { position.scrollTo(y: offset) }
    }

    private var densityMenu: some View {
        let columns = WallPreviewsLayout(isDense: isDense, width: width, numberHeight: numberHeight).columns
        return Menu {
            Picker(selection: Binding(get: { isDense }, set: { step(dense: $0) })) {
                ForEach([false, true], id: \.self) { dense in
                    Text(L10n.Localizable.List.Density.columns(
                        WallPreviewsLayout(isDense: dense, width: width, numberHeight: numberHeight).columns
                    ))
                    .tag(dense)
                }
            } label: { EmptyView() }
                .pickerStyle(.inline)
        } label: {
            Label(L10n.Localizable.List.Density.columns(columns), systemImage: "square.grid.2x2")
        }
        .accessibilityLabel(L10n.Localizable.Gallery.Previews.columns)
        .accessibilityValue(L10n.Localizable.List.Density.columns(columns))
    }

    private func step(dense: Bool) {
        guard dense != isDense, width > 0 else { return }
        let old = WallPreviewsLayout(isDense: isDense, width: width, numberHeight: numberHeight)
        let new = WallPreviewsLayout(isDense: dense, width: width, numberHeight: numberHeight)
        let row = Int((max(scroll.mark.offset + scroll.mark.topInset, 0) / old.pitch).rounded())
        let anchor = min(row * old.columns, max(model.pageCount - 1, 0))
        let newRows = max((model.pageCount + new.columns - 1) / new.columns, 1)
        let newContentHeight = CGFloat(newRows) * new.pitch + WallPreviewsLayout.rowSpacing
        let minOffset = -scroll.mark.topInset
        let maxOffset = max(newContentHeight - scroll.mark.container.height + scroll.mark.bottomInset, minOffset)
        let rawOffset = CGFloat(anchor / new.columns) * new.pitch - scroll.mark.topInset
        let offset = min(max(rawOffset, minOffset), maxOffset)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isDense = dense
            position.scrollTo(y: offset)
            cue = WallPreviewsCue(scale: min(max(old.pitch / new.pitch, 0.94), 1.06), opacity: 0.55)
        }
        Task { withAnimation(.snappy(duration: 0.25)) { cue = .rest } }
        stepCount += 1
        hud = .symbol("square.grid.2x2", title: L10n.Localizable.List.Density.columns(new.columns))
    }
}

nonisolated struct WallPreviewsLayout: Equatable {
    static let margin: CGFloat = 6
    static let columnSpacing: CGFloat = 5
    static let rowSpacing: CGFloat = 8
    static let numberSpacing: CGFloat = 3

    let columns: Int
    let pitch: CGFloat

    init(isDense: Bool, width: CGFloat, numberHeight: CGFloat) {
        let columns = isDense ? max(5, Int((width / 86).rounded())) : max(3, Int((width / 134).rounded()))
        self.columns = columns
        let inner = max(width - Self.margin * 2 - Self.columnSpacing * CGFloat(columns - 1), 0)
        let thumbnail = inner / CGFloat(columns) / Tokens.Aspect.preview
        pitch = thumbnail + Self.numberSpacing + numberHeight + Self.rowSpacing
    }
}

private final class WallPreviewsScroll {
    var mark = PreviewScrollMark()
    var hasOpened = false
}

nonisolated private struct WallPreviewsCue: Equatable {
    var scale: CGFloat
    var opacity: Double
    static let rest = WallPreviewsCue(scale: 1, opacity: 1)
}

private struct WallPreviewCell: View, Equatable {
    let index: Int
    let thumbnail: PreviewThumbnail?
    let failed: Bool
    let isCurrent: Bool
    let numberHeight: CGFloat

    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.index == rhs.index && lhs.thumbnail == rhs.thumbnail && lhs.failed == rhs.failed
            && lhs.isCurrent == rhs.isCurrent && lhs.numberHeight == rhs.numberHeight
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        VStack(spacing: WallPreviewsLayout.numberSpacing) {
            PreviewThumbnailView(thumbnail: thumbnail, failed: failed)
                .clipShape(shape)
                .overlay {
                    if isCurrent { shape.strokeBorder(.tint, lineWidth: 3) }
                }
            Text(index, format: .number)
                .font(.caption2.weight(isCurrent ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(isCurrent ? look.label : look.secondaryLabel)
                .lineLimit(1)
                .frame(height: numberHeight)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.Reader.Page.label(index))
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(failed ? L10n.Localizable.ErrorView.Button.retry : "")
    }
}

// MARK: - Wall Sheets & Failure Controls

struct WallSheetFailure: View {
    let error: AppError
    let retry: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: Tokens.Spacing.medium) {
            Image(systemName: error.symbol)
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

struct WallRetryButton: View {
    let retry: () -> Void
    @Environment(\.onTint) private var onTint

    var body: some View {
        Button(action: retry) {
            Text(L10n.Localizable.ErrorView.Button.retry)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(onTint)
                .padding(.horizontal, Tokens.Spacing.xLarge)
                .frame(minHeight: 36)
                .background(.tint, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Wall's tag detail sheet (preserves `SheetCloseButton` per accessibility walk contract).
struct WallTagDetailSheet: View {
    let detail: TagDetail
    let model: GalleryDetailModel

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look

    var body: some View {
        let tag = matchingTag
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Spacing.large) {
                    header(namespace: tag?.namespace)
                    if !detail.imageURLs.isEmpty { images }
                    if let chip = tag?.chip { actions(chip) }
                    if !detail.links.isEmpty { links }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, Tokens.Spacing.xLarge)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var matchingTag: (chip: DetailTagChip, namespace: TagNamespace?)? {
        for row in model.tagRows {
            if let chip = row.chips.first(where: { $0.detail == detail }) { return (chip, row.tag.namespace) }
        }
        return nil
    }

    private func header(namespace: TagNamespace?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let namespace {
                HStack(spacing: 6) {
                    Circle().fill(namespace.markColor).frame(width: 7, height: 7)
                    Text(namespace.localizedName).lookSectionHeader()
                }
            }
            Text(detail.title.removingEmojiPresentation)
                .font(.title2.bold())
                .lookTitleDesign()
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
            if !detail.description.isEmpty {
                Text(detail.description)
                    .font(.subheadline)
                    .foregroundStyle(look.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var images: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Tokens.Spacing.small) {
                ForEach(detail.imageURLs, id: \.self) { url in
                    RemoteImage(url: url, width: 110, height: 110 / Tokens.Aspect.preview, cornerRadius: 6)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .frame(height: 110 / Tokens.Aspect.preview)
        .padding(.horizontal, -20)
    }

    private func actions(_ chip: DetailTagChip) -> some View {
        FlowLayout(spacing: Tokens.Spacing.small) {
            pill(L10n.Localizable.SearchView.Title.search, systemImage: "magnifyingglass") {
                dismiss()
                stack?.push(.search(keyword: chip.searchKeyword))
            }
            if model.isLoggedIn {
                ForEach(chip.votes) { vote in
                    pill(vote.title, systemImage: vote.systemImage) { model.voteTag(chip, vote: vote.id) }
                }
            }
        }
    }

    private func pill(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(look.label)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 38)
                .background(look.fill2, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
            Text(L10n.Localizable.TagDetailView.Section.Title.links).lookSectionHeader()
            ForEach(detail.links, id: \.self) { url in
                Link(destination: url) {
                    Label(url.absoluteString, systemImage: "link")
                        .font(.footnote)
                        .foregroundStyle(look.label)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
        }
    }
}
