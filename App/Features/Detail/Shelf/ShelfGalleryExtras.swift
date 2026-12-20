import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - ShelfGalleryPreviews

struct ShelfGalleryPreviews: View {
    let model: GalleryDetailModel

    var body: some View {
        let previews = model.previews
        if !previews.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ShelfGallerySectionHeading(
                    title: L10n.Localizable.Gallery.previews,
                    link: model.showsAllPreviews ? L10n.Localizable.Gallery.all(model.pageCount) : nil
                ) { model.destination = .previews }
                ShelfPreviewStrip(gid: model.gallery.gid, previews: previews, model: model)
                    .equatable()
                    .padding(.top, Tokens.Spacing.small)
            }
        }
    }
}

private struct ShelfPreviewStrip: View, Equatable {
    let gid: String
    let previews: [PreviewThumbnail]
    let model: GalleryDetailModel

    static let width: CGFloat = 74

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.gid == rhs.gid && lhs.previews == rhs.previews && lhs.model === rhs.model
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: Tokens.Spacing.small) {
                    ForEach(previews) { preview in
                        Button { model.openReader(page: preview.index) } label: {
                            ShelfPreviewCell(preview: preview, model: model)
                                .readerSource(.preview(gid: gid, page: preview.index))
                        }
                        .buttonStyle(.cardPress)
                        .id(preview.index)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, ShelfGalleryLayout.leading, for: .scrollContent)
            .stripReadingScrollSync(model: model, previews: previews) { target in
                proxy.scrollTo(target, anchor: .center)
            }
        }
    }
}

private struct ShelfPreviewCell: View {
    let preview: PreviewThumbnail
    let model: GalleryDetailModel

    var body: some View {
        let isCurrent = model.readingProgress == preview.index
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        PreviewThumbnailView(thumbnail: preview)
            .equatable()
            .frame(width: ShelfPreviewStrip.width, height: ShelfPreviewStrip.width / Tokens.Aspect.preview)
            .clipShape(shape)
            .overlay(alignment: .bottomLeading) {
                Text(preview.index, format: .number)
                    .font(.caption2.bold())
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(.black.opacity(0.6), in: .rect(cornerRadius: 5, style: .continuous))
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .padding(4)
            }
            .overlay {
                if isCurrent {
                    shape.inset(by: -3).strokeBorder(.tint, lineWidth: 2.5)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Localizable.Reader.Page.label(preview.index))
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

// MARK: - ShelfGalleryComments

struct ShelfGalleryComments: View {
    let model: GalleryDetailModel

    var body: some View {
        let comments = model.comments
        if !comments.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ShelfGallerySectionHeading(
                    title: L10n.Localizable.DetailView.Section.Title.comments,
                    link: comments.count > 2
                        ? L10n.Localizable.Gallery.all(comments.count)
                        : L10n.Localizable.Search.Link.open
                ) { model.destination = .comments(scrollTo: nil) }
                ShelfCommentPreviews(comments: Array(comments.prefix(2))) { id in
                    model.destination = .comments(scrollTo: id)
                }
                .equatable()
                .padding(.top, Tokens.Spacing.small)
            }
        }
    }
}

private struct ShelfCommentPreviews: View, Equatable {
    let comments: [CommentItem]
    let open: (String) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.comments == rhs.comments }

    var body: some View {
        VStack(spacing: Tokens.Spacing.small) {
            ForEach(comments) { item in
                Button { open(item.id) } label: { ShelfCommentPreview(item: item) }
                    .buttonStyle(.cardPress)
            }
        }
        .padding(.horizontal, Tokens.Spacing.large)
    }
}

private struct ShelfCommentPreview: View {
    let item: CommentItem
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xSmall) {
            ShelfCommentByline(item: item)
            Text(item.summary)
                .font(.subheadline)
                .foregroundStyle(look.label)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, Tokens.Spacing.medium)
        .background(look.surface, in: .rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - ShelfGalleryPlaceholder

struct ShelfGalleryPlaceholder: View {
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { _ in
                    VStack(spacing: 6) {
                        bar(width: 34, height: 8)
                        bar(width: 40, height: 18)
                        bar(width: 28, height: 8)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 66)
            .padding(.horizontal, Tokens.Spacing.small)
            .overlay(alignment: .top) { Rectangle().fill(look.separator).frame(height: 0.5) }
            .overlay(alignment: .bottom) { Rectangle().fill(look.separator).frame(height: 0.5) }
            .padding(.top, Tokens.Spacing.medium)
            HStack(spacing: Tokens.Spacing.small) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(look.surface).frame(height: 58)
                }
            }
            .padding(.horizontal, Tokens.Spacing.large)
            .padding(.top, 14)
            bar(width: 120, height: 22).padding(.leading, ShelfGalleryLayout.leading).padding(.top, 22)
            HStack(spacing: Tokens.Spacing.small) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(look.fill3)
                        .frame(width: 74, height: 74 / Tokens.Aspect.preview)
                }
            }
            .padding(.leading, ShelfGalleryLayout.leading)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .shimmering()
        .accessibilityHidden(true)
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: height / 3, style: .continuous)
            .fill(look.fill2)
            .frame(width: width, height: height)
    }
}
