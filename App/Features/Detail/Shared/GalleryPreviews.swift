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

/// Geometry mark without raw scroll `offset` so Shelf/Ledger preview grids never fire 120 Hz scroll callbacks.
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

nonisolated struct PreviewScrollMark: Equatable, Sendable {
    var offset: CGFloat = 0
    var topInset: CGFloat = 0
    var bottomInset: CGFloat = 0
    var container: CGSize = .zero
    var contentHeight: CGFloat = 0

    init() {}

    init(_ geometry: ScrollGeometry) {
        offset = geometry.contentOffset.y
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
        let lastRead = detail.readingProgress ?? 0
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
                    Button {
                        model.select(index)
                    } label: {
                        ShelfPreviewGridCell(
                            index: index, thumbnail: model.preview(at: index),
                            failed: model.hasFailed(at: index), isCurrent: index == lastRead
                        )
                        .equatable()
                        .readerSource(.preview(gid: gid, page: index))
                    }
                    .buttonStyle(.plain)
                    .onAppear { model.thumbnailAppeared(index) }
                    .onDisappear { model.thumbnailDisappeared(index) }
                }
            }
            .padding(.horizontal, Tokens.Spacing.large)
            .padding(.vertical, Tokens.Spacing.small)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: PreviewLayoutMark.self, of: PreviewLayoutMark.init) { _, mark in
            guard let opensAt, !hasOpened, mark.container.height > 0, mark.contentHeight > mark.container.height
            else { return }
            hasOpened = true
            guard let offset = math.centeredOffset(forPage: opensAt, mark: mark) else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { position.scrollTo(y: offset) }
        }
        .background(look.background)
        .previewsScreen(model, detail: detail)
    }
}

private struct ShelfPreviewGridCell: View, Equatable {
    let index: Int
    let thumbnail: PreviewThumbnail?
    let failed: Bool
    let isCurrent: Bool

    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.index == rhs.index && lhs.thumbnail == rhs.thumbnail
            && lhs.failed == rhs.failed && lhs.isCurrent == rhs.isCurrent
    }

    var body: some View {
        VStack(spacing: Tokens.Spacing.xSmall) {
            PreviewThumbnailView(thumbnail: thumbnail, failed: failed)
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
        .accessibilityElement(children: .combine)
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
                    Button {
                        model.select(index)
                    } label: {
                        LedgerPreviewCell(
                            index: index, thumbnail: model.preview(at: index), failed: model.hasFailed(at: index)
                        )
                        .equatable()
                        .readerSource(.preview(gid: gid, page: index))
                    }
                    .buttonStyle(.plain)
                    .onAppear { model.thumbnailAppeared(index) }
                    .onDisappear { model.thumbnailDisappeared(index) }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: PreviewLayoutMark.self, of: PreviewLayoutMark.init) { _, mark in
            guard let opensAt, !hasOpened, mark.container.height > 0, mark.contentHeight > mark.container.height
            else { return }
            hasOpened = true
            guard let offset = math.centeredOffset(forPage: opensAt, mark: mark) else { return }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { position.scrollTo(y: offset) }
        }
        .background { look.background.ignoresSafeArea() }
        .previewsScreen(model, detail: detail, keepsUnderComments: true)
    }
}

private struct LedgerPreviewCell: View, Equatable {
    let index: Int
    let thumbnail: PreviewThumbnail?
    let failed: Bool

    var body: some View {
        VStack(spacing: 5) {
            LedgerPreviewThumbnail(thumbnail: thumbnail, width: 80, fillsWidth: true, failed: failed)
            Text(index, format: .number)
                .ledgerSmallCaps()
                .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.Reader.Page.label(index))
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
        case nil:
            Rectangle()
                .fill(look.fill3)
                .aspectRatio(Tokens.Aspect.preview, contentMode: .fit)
                .overlay {
                    if failed {
                        Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                            .font(.title3)
                            .foregroundStyle(look.tertiaryLabel)
                    }
                }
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
                LedgerPreviewStrip(
                    gid: model.gallery.gid, previews: model.previews, lastRead: model.readingProgress ?? 0
                ) { model.openReader(page: $0) }
                    .equatable()
            }
        }
    }
}

private struct LedgerPreviewStrip: View, Equatable {
    let gid: String
    let previews: [PreviewThumbnail]
    let lastRead: Int
    let open: (Int) -> Void

    static let width: CGFloat = 70
    @State private var position: Int?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.gid == rhs.gid && lhs.previews == rhs.previews && lhs.lastRead == rhs.lastRead
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(previews) { preview in
                    Button { open(preview.index) } label: {
                        LedgerPreviewThumbnail(thumbnail: preview, width: Self.width)
                            .readerSource(.preview(gid: gid, page: preview.index))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Localizable.Reader.Page.label(preview.index))
                }
            }
            .scrollTargetLayout()
            .frame(height: Self.width / Tokens.Aspect.preview)
        }
        .scrollIndicators(.hidden)
        .scrollPosition(id: $position, anchor: .leading)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .padding(.horizontal, -20)
        .onChange(of: lastRead, initial: true) { old, page in
            guard page > 0, let target = previews.last(where: { $0.index <= page })?.index else { return }
            if old == page, page <= 1 { return }
            if position != target { position = target }
        }
    }
}
