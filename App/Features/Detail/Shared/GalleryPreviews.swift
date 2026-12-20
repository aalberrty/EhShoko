import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - PreviewsScreen Modifier & O(1) Scroll Math

extension View {
    /// Shared previews grid host: loads previews and presents the reader zooming out of the tapped cell.
    func previewsScreen(
        _ model: PreviewsModel, detail: GalleryDetailModel, keepsUnderComments: Bool = false
    ) -> some View {
        modifier(PreviewsScreenModifier(model: model, detail: detail, keepsUnderComments: keepsUnderComments))
    }

    /// Syncs a horizontal preview strip to `readingProgress`, deferring updates while the Reader covers the page.
    func stripReadingScrollSync(
        model: GalleryDetailModel, previews: [PreviewThumbnail], onScrollTo: @escaping (Int) -> Void
    ) -> some View {
        modifier(StripReadingScrollSync(model: model, previews: previews, onScrollTo: onScrollTo))
    }

    fileprivate func initialPreviewScroll(
        opensAt: Int?, math: AdaptivePreviewGridMath, position: Binding<ScrollPosition>, hasOpened: Binding<Bool>
    ) -> some View {
        onScrollGeometryChange(for: PreviewLayoutMark.self, of: PreviewLayoutMark.init) { _, mark in
            guard let opensAt, !hasOpened.wrappedValue, mark.container.height > 0,
                  mark.contentHeight > mark.container.height
            else { return }
            hasOpened.wrappedValue = true
            guard let offset = math.centeredOffset(forPage: opensAt, mark: mark) else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { position.wrappedValue.scrollTo(y: offset) }
        }
    }
}

private struct StripReadingScrollSync: ViewModifier {
    let model: GalleryDetailModel
    let previews: [PreviewThumbnail]
    let onScrollTo: (Int) -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: model.readingProgress, initial: true) { old, page in
                guard model.fullScreenDestination == nil else { return }
                sync(page: page ?? 0, isInitial: old == page)
            }
            .onChange(of: model.fullScreenDestination) { old, new in
                guard old != nil, new == nil else { return }
                sync(page: model.readingProgress ?? 0, isInitial: false)
            }
    }

    private func sync(page: Int, isInitial: Bool) {
        guard page > 0 else { return }
        if isInitial, page <= 1 { return }
        guard let target = previews.last(where: { $0.index <= page })?.index else { return }
        onScrollTo(target)
    }
}

private struct PreviewsScreenModifier: ViewModifier {
    let model: PreviewsModel
    let detail: GalleryDetailModel
    let keepsUnderComments: Bool

    @Namespace private var namespace
    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(AppRouter.self) private var appRouter: AppRouter?

    func body(content: Content) -> some View {
        content
            .navigationTitle(L10n.Localizable.PreviewsView.Title.previews)
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load() }
            .readerCover(
                item: reading, detail: detail,
                source: { request in .preview(gid: request.gallery.gid, page: request.page ?? 1) },
                onExit: leaveReader
            )
            .sensoryFeedback(.impact(weight: .light), trigger: model.readerDestination) { _, destination in
                destination != nil
            }
            .sensoryFeedback(.impact(weight: .light), trigger: model.retryCount)
            .environment(\.zoomNamespace, namespace)
    }

    private var reading: Binding<ReadingRequest?> {
        Binding(
            get: {
                guard case .reader(let page)? = model.readerDestination else { return nil }
                return ReadingRequest(gallery: model.gallery, page: page)
            },
            set: { if $0 == nil { model.readerDestination = nil } }
        )
    }

    private func leaveReader(_ exit: ReaderExit) {
        switch exit {
        case .gallery:
            stack?.pop()
        case .comments:
            if !keepsUnderComments { stack?.pop() }
            detail.destination = .comments(scrollTo: nil)
        case .search(let keyword):
            stack?.push(.search(keyword: keyword))
        case .signIn:
            appRouter?.presentSignIn()
        }
    }
}

extension PreviewsModel {
    convenience init(_ detail: GalleryDetailModel) {
        self.init(
            gallery: detail.gallery, pageCount: detail.pageCount,
            config: detail.previewConfig, previewURLs: detail.previewURLs
        )
    }
}

/// Geometry descriptor for O(1) math initial scroll positioning of adaptive preview grids.
nonisolated struct AdaptivePreviewGridMath: Equatable, Sendable {
    let minColumnWidth: CGFloat
    let maxColumnWidth: CGFloat
    let columnSpacing: CGFloat
    let rowSpacing: CGFloat
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let labelExtraHeight: CGFloat

    func centeredOffset(forPage page: Int, mark: PreviewLayoutMark) -> CGFloat? {
        guard mark.container.width > 0, mark.container.height > 0,
              mark.contentHeight > mark.container.height
        else { return nil }
        let inner = max(mark.container.width - horizontalPadding * 2, 1)
        let columns = max(1, Int(floor((inner + columnSpacing) / (minColumnWidth + columnSpacing))))
        let cellWidth = min(maxColumnWidth, max((inner - CGFloat(columns - 1) * columnSpacing) / CGFloat(columns), 1))
        let rowHeight = cellWidth / Tokens.Aspect.preview + labelExtraHeight
        let pitch = rowHeight + rowSpacing
        let rowTop = verticalPadding + CGFloat(max(page - 1, 0) / columns) * pitch
        let visible = mark.container.height - mark.topInset - mark.bottomInset
        let centered = rowTop + rowHeight / 2 - mark.topInset - visible / 2
        let minOffset = -mark.topInset
        let maxOffset = max(mark.contentHeight - mark.container.height + mark.bottomInset, minOffset)
        let offset = min(max(centered, minOffset), maxOffset)
        return offset > minOffset + 1 ? offset : nil
    }
}

/// Geometry mark without raw scroll `offset` so preview grids never fire 120 Hz scroll callbacks.
nonisolated struct PreviewLayoutMark: Equatable, Sendable {
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var container: CGSize = .zero
    var contentHeight: CGFloat = 0

    init() {}

    init(_ geometry: ScrollGeometry) {
        topInset = geometry.contentInsets.top
        bottomInset = geometry.contentInsets.bottom
        container = geometry.containerSize
        contentHeight = geometry.contentSize.height
    }
}

// MARK: - ShelfPreviewsScreen

/// Adaptive 100-120 pt (180-220 pt regular) preview grid with O(1) math scroll-to-last-read.
struct ShelfPreviewsScreen: View {
    let detail: GalleryDetailModel

    @State private var model: PreviewsModel
    @State private var position: ScrollPosition
    @State private var hasOpened = false
    private let opensAt: Int?

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .caption) private var captionHeight: CGFloat = 16

    init(detail: GalleryDetailModel) {
        self.detail = detail
        _model = State(initialValue: PreviewsModel(detail))
        let lastRead = detail.readingProgress ?? 0
        opensAt = lastRead > 1 ? lastRead : nil
        _position = State(initialValue: ScrollPosition(idType: Int.self))
    }

    var body: some View {
        let widths: ClosedRange<CGFloat> = sizeClass == .regular ? 180...220 : 100...120
        let gid = model.gallery.gid
        let math = AdaptivePreviewGridMath(
            minColumnWidth: widths.lowerBound, maxColumnWidth: widths.upperBound,
            columnSpacing: 10, rowSpacing: Tokens.Spacing.medium,
            horizontalPadding: Tokens.Spacing.large, verticalPadding: Tokens.Spacing.small,
            labelExtraHeight: Tokens.Spacing.xSmall + captionHeight
        )
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: widths.lowerBound, maximum: widths.upperBound), spacing: 10)],
                spacing: Tokens.Spacing.medium
            ) {
                ForEach(1..<(model.pageCount + 1), id: \.self) { index in
                    ShelfPreviewGridItem(index: index, gid: gid, model: model, detail: detail)
                }
            }
            .padding(.horizontal, Tokens.Spacing.large)
            .padding(.vertical, Tokens.Spacing.small)
        }
        .scrollPosition($position)
        .initialPreviewScroll(opensAt: opensAt, math: math, position: $position, hasOpened: $hasOpened)
        .background(look.background)
        .previewsScreen(model, detail: detail)
    }
}

/// Isolates per-cell preview lookup so arriving batches don't rebuild the outer `LazyVGrid`.
private struct ShelfPreviewGridItem: View {
    let index: Int
    let gid: String
    let model: PreviewsModel
    let detail: GalleryDetailModel

    var body: some View {
        let failed = model.hasFailed(at: index)
        Button {
            model.select(index)
        } label: {
            ShelfPreviewGridCell(index: index, failed: failed, detail: detail) {
                PreviewThumbnailView(thumbnail: model.preview(at: index), failed: failed)
                    .equatable()
            }
            .readerSource(.preview(gid: gid, page: index))
        }
        .buttonStyle(.cardPress)
        .onAppear { model.thumbnailAppeared(index) }
        .onDisappear { model.thumbnailDisappeared(index) }
    }
}

/// Isolates `readingProgress` ring & caption styling to a leaf view so background Reader turns skip thumbnail diffs.
private struct ShelfPreviewGridCell<Thumbnail: View>: View {
    let index: Int
    let failed: Bool
    let detail: GalleryDetailModel
    @ViewBuilder let thumbnail: () -> Thumbnail

    @Environment(\.look) private var look

    var body: some View {
        let isCurrent = detail.readingProgress == index
        VStack(spacing: Tokens.Spacing.xSmall) {
            thumbnail()
                .clipShape(.rect(cornerRadius: 6, style: .continuous))
                .overlay {
                    if isCurrent {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .inset(by: -3)
                            .strokeBorder(.tint, lineWidth: 2.5)
                    }
                }
            Text(index, format: .number)
                .font(.caption.weight(isCurrent ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(look.secondaryLabel))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.Reader.Page.label(index))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityHint(failed ? L10n.Localizable.ErrorView.Button.retry : "")
    }
}

// MARK: - LedgerPreviewsGrid & LedgerPreviewThumbnail

/// Adaptive 70-80 pt Ledger preview grid with O(1) math scroll-to-last-read.
struct LedgerPreviewsGrid: View {
    let detail: GalleryDetailModel

    @State private var model: PreviewsModel
    @State private var position = ScrollPosition(idType: Int.self)
    @State private var hasOpened = false
    private let opensAt: Int?

    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .caption2) private var labelHeight: CGFloat = 14

    init(detail: GalleryDetailModel) {
        self.detail = detail
        _model = State(initialValue: PreviewsModel(detail))
        let lastRead = detail.readingProgress ?? 0
        opensAt = lastRead > 1 ? lastRead : nil
    }

    var body: some View {
        let gid = model.gallery.gid
        let math = AdaptivePreviewGridMath(
            minColumnWidth: 70, maxColumnWidth: 80, columnSpacing: 12, rowSpacing: 14,
            horizontalPadding: 20, verticalPadding: 12, labelExtraHeight: 5 + labelHeight
        )
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 70, maximum: 80), spacing: 12)], spacing: 14) {
                ForEach(1..<(model.pageCount + 1), id: \.self) { index in
                    LedgerPreviewGridItem(index: index, gid: gid, model: model, detail: detail)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollPosition($position)
        .initialPreviewScroll(opensAt: opensAt, math: math, position: $position, hasOpened: $hasOpened)
        .background { look.background.ignoresSafeArea() }
        .previewsScreen(model, detail: detail, keepsUnderComments: true)
    }
}

private struct LedgerPreviewGridItem: View {
    let index: Int
    let gid: String
    let model: PreviewsModel
    let detail: GalleryDetailModel

    var body: some View {
        let failed = model.hasFailed(at: index)
        Button {
            model.select(index)
        } label: {
            LedgerPreviewCell(index: index, failed: failed, detail: detail) {
                LedgerPreviewThumbnail(thumbnail: model.preview(at: index), width: 80, fillsWidth: true, failed: failed)
                    .equatable()
            }
            .readerSource(.preview(gid: gid, page: index))
        }
        .buttonStyle(.cardPress)
        .onAppear { model.thumbnailAppeared(index) }
        .onDisappear { model.thumbnailDisappeared(index) }
    }
}

private struct LedgerPreviewCell<Thumbnail: View>: View {
    let index: Int
    let failed: Bool
    let detail: GalleryDetailModel
    @ViewBuilder let thumbnail: () -> Thumbnail

    @Environment(\.lookTint) private var tint

    var body: some View {
        let isCurrent = detail.readingProgress == index
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        VStack(spacing: 5) {
            thumbnail()
                .overlay {
                    if isCurrent { shape.strokeBorder(.tint, lineWidth: 2) }
                }
            Text(index, format: .number)
                .ledgerSmallCaps(isCurrent ? tint : nil)
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.Reader.Page.label(index))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityHint(failed ? L10n.Localizable.ErrorView.Button.retry : "")
    }
}

struct LedgerPreviewThumbnail: View, Equatable {
    let thumbnail: PreviewThumbnail?
    let width: CGFloat
    var fillsWidth = false
    var failed = false

    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.thumbnail == rhs.thumbnail && lhs.width == rhs.width
            && lhs.fillsWidth == rhs.fillsWidth && lhs.failed == rhs.failed
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        image
            .frame(width: fillsWidth ? nil : width)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .clipShape(shape)
            .overlay { shape.strokeBorder(look.separator, lineWidth: 0.5) }
    }

    @ViewBuilder
    private var image: some View {
        switch thumbnail?.source {
        case .sprite(let sheetURL, let x, let tileWidth, let height):
            SpriteThumbnail(
                sheetURL: sheetURL, cropRect: CGRect(x: x, y: 0, width: tileWidth, height: height), cornerRadius: 0
            )
        case .image(let url):
            StandalonePreview(url: url, cornerRadius: 0)
        case nil where failed:
            Rectangle()
                .fill(look.fill3)
                .aspectRatio(Tokens.Aspect.preview, contentMode: .fit)
                .overlay {
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.title3)
                        .foregroundStyle(look.tertiaryLabel)
                }
        case nil:
            Rectangle()
                .fill(look.fill3)
                .aspectRatio(Tokens.Aspect.preview, contentMode: .fit)
                .shimmering()
        }
    }
}

struct LedgerGalleryPreviews: View {
    let model: GalleryDetailModel

    var body: some View {
        if !model.previews.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                LedgerSectionHeading(title: L10n.Localizable.Gallery.previews) {
                    if model.showsAllPreviews {
                        Button { model.destination = .previews } label: {
                            Text(L10n.Localizable.Gallery.all(model.pageCount)).hitAreaOutset()
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                        .hitAreaOutsetReturned()
                    }
                }
                LedgerPreviewStrip(gid: model.gallery.gid, previews: model.previews, model: model)
                    .equatable()
            }
        }
    }
}

private struct LedgerPreviewStrip: View, Equatable {
    let gid: String
    let previews: [PreviewThumbnail]
    let model: GalleryDetailModel

    static let width: CGFloat = 70
    @State private var position: Int?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.gid == rhs.gid && lhs.previews == rhs.previews && lhs.model === rhs.model
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(previews) { preview in
                    Button { model.openReader(page: preview.index) } label: {
                        LedgerPreviewStripCell(preview: preview, model: model)
                            .readerSource(.preview(gid: gid, page: preview.index))
                    }
                    .buttonStyle(.cardPress)
                }
            }
            .scrollTargetLayout()
            .frame(height: Self.width / Tokens.Aspect.preview)
        }
        .scrollIndicators(.hidden)
        .scrollPosition(id: $position, anchor: .leading)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .padding(.horizontal, -20)
        .stripReadingScrollSync(model: model, previews: previews) { target in
            if position != target { position = target }
        }
    }
}

private struct LedgerPreviewStripCell: View {
    let preview: PreviewThumbnail
    let model: GalleryDetailModel

    var body: some View {
        let isCurrent = model.readingProgress == preview.index
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        LedgerPreviewThumbnail(thumbnail: preview, width: LedgerPreviewStrip.width)
            .equatable()
            .overlay {
                if isCurrent { shape.strokeBorder(.tint, lineWidth: 2) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Localizable.Reader.Page.label(preview.index))
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
