import EhFeatures
import EhModels
import SwiftUI

/// Every page's preview in a grid of 100–120 pt columns, 180–220 pt on regular width
/// (`shelf.md` section 4, "All previews"), opened scrolled to the page last read. A tap opens
/// the reader there, zooming out of the preview.
struct ShelfPreviewsScreen: View {
    let detail: GalleryDetailModel

    @State private var model: PreviewsModel
    /// The page last read, which the grid is opened at; `nil` from the start.
    private let opensAt: Int?
    /// Whether the grid has been brought to `opensAt`, once, after its first layout.
    @State private var hasOpened = false

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.look) private var look

    init(detail: GalleryDetailModel) {
        self.detail = detail
        _model = State(initialValue: PreviewsModel(detail))
        opensAt = detail.readingProgress.flatMap { $0 > 1 ? $0 : nil }
    }

    var body: some View {
        let widths: ClosedRange<CGFloat> = sizeClass == .regular ? 180...220 : 100...120
        let gid = model.gallery.gid
        ScrollViewReader { proxy in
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
                                index: index, thumbnail: model.preview(at: index), failed: model.hasFailed(at: index),
                                isCurrent: index == lastRead
                            )
                            .readerSource(.preview(gid: gid, page: index))
                        }
                        .buttonStyle(.plain)
                        .onAppear { model.thumbnailAppeared(index) }
                        .onDisappear { model.thumbnailDisappeared(index) }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, Tokens.Spacing.small)
            }
            // Not `scrollPosition(id:anchor:)`: its first position moved the grid sideways by its
            // margin (to the left edge on iOS 26.3, 14 pt in on iOS 18.5) and did not reach the
            // page. A scroll to the page once the grid has a height moves it only up or down.
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height > geometry.containerSize.height
            } action: { _, isLaidOut in
                guard isLaidOut, !hasOpened else { return }
                hasOpened = true
                if let opensAt {
                    proxy.scrollTo(opensAt, anchor: .center)
                }
            }
        }
        .background(look.background)
        .previewsScreen(model, detail: detail)
    }

    /// The page last read when the grid opened.
    private var lastRead: Int {
        detail.readingProgress ?? 0
    }
}

private struct ShelfPreviewGridCell: View, Equatable {
    let index: Int
    let thumbnail: PreviewThumbnail?
    let failed: Bool
    let isCurrent: Bool

    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.index == rhs.index && lhs.thumbnail == rhs.thumbnail && lhs.failed == rhs.failed
            && lhs.isCurrent == rhs.isCurrent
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
