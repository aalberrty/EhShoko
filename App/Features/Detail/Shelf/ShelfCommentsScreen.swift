import EhFeatures
import SwiftUI

/// Every comment in a plain list: the uploader's first, marked so.
struct ShelfCommentsScreen: View {
    @State private var model: CommentsModel

    @Environment(\.look) private var look

    init(detail: GalleryDetailModel, scrollTo commentID: String?) {
        _model = State(initialValue: CommentsModel(detail: detail, scrollTo: commentID))
    }

    var body: some View {
        List(model.commentsUploaderFirst) { item in
            ShelfCommentRow(item: item)
                .equatable()
                .opacity(model.opacity(of: item))
                .listRowBackground(look.background)
                .listRowSeparatorTint(look.separator)
                .commentVoteSwipes(item, model: model)
                .contextMenu { CommentMenu(item: item, model: model) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(look.background)
        .commentsScreen(model, pillSymbol: "square.and.pencil")
    }
}

private struct ShelfCommentRow: View, Equatable {
    let item: CommentItem

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
            ShelfCommentByline(item: item)
            CommentBlocks(item: item, imageSpacing: 0)
                .font(.body)
        }
        .padding(.vertical, Tokens.Spacing.small)
    }
}
