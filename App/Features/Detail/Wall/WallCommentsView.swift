import EhFeatures
import SwiftUI

/// Wall's Comments (`wall.md` section 4, "Child screens"): no title in the top bar, only the
/// system's Back floating over the blocks. The uploader's comment comes first; each comment is
/// a block with its author and date above the text and its score trailing. Voting, Edit for
/// one's own and Copy are in the long-press menu; the dock is one pill, "Write a comment". A
/// comment a link pointed at is scrolled to and highlighted, as in v3.
struct WallCommentsView: View {
    @State private var model: CommentsModel
    @State private var copyHUD: HUDConfiguration?

    @Environment(\.chrome) private var chrome
    @Environment(\.look) private var look

    init(detail: GalleryDetailModel, scrollTo commentID: String?) {
        _model = State(initialValue: CommentsModel(detail: detail, scrollTo: commentID))
    }

    var body: some View {
        let metrics = WallGalleryMetrics(isPane: chrome.isSidePane, isShort: false)
        let comments = model.commentsUploaderFirst
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                heading(count: comments.count)
                ForEach(comments) { item in
                    WallCommentBlock(item: item, fill: metrics.fill(look))
                        .equatable()
                        .opacity(model.opacity(of: item))
                        .contextMenu {
                            CommentMenu(item: item, model: model) { copyHUD = .copiedToClipboard }
                        }
                }
            }
            .padding(.horizontal, Tokens.Spacing.medium)
            .padding(.bottom, Tokens.Spacing.large)
        }
        .background { metrics.ground(look).ignoresSafeArea() }
        .commentsScreen(model, pillSymbol: "square.and.pencil")
        // The title names the screen for VoiceOver and the Back menu; the bar does not draw it.
        .toolbar(removing: .title)
        .hud($copyHUD)
    }

    /// "COMMENTS" and how many there are, where the bar's title would have been.
    private func heading(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.Localizable.CommentsView.Title.comments)
                .lookSectionHeader()
            Spacer(minLength: Tokens.Spacing.small)
            Text(count, format: .number)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(look.secondaryLabel)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Tokens.Spacing.small)
        .padding(.top, Tokens.Spacing.small)
        .padding(.bottom, Tokens.Spacing.xSmall)
    }
}

/// One comment as a block on a fill: the author and date, the score trailing, then each block
/// of its body. Links are `link` runs of the text, so they take the tint and go through the
/// screen's `openURL` action.
private struct WallCommentBlock: View, Equatable {
    let item: CommentItem
    let fill: Color

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.fill == rhs.fill
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
            byline
            CommentBlocks(item: item, imageSpacing: 6)
                .font(.subheadline)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, Tokens.Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 18, style: .continuous))
    }

    private var byline: some View {
        // At the accessibility text sizes each part takes a line of its own.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Tokens.Spacing.small))
        return layout {
            Text(item.author)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(look.label)
            if item.isUploaderComment {
                Text(L10n.Localizable.Gallery.Comments.uploader)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
            }
            // A long name gives way to the date and the score, not the other way round.
            Text(item.comment.commentDate.shortDateAndTime)
                .font(.caption)
                .foregroundStyle(look.secondaryLabel)
                .layoutPriority(1)
            if !typeSize.isAccessibilitySize {
                Spacer(minLength: Tokens.Spacing.small)
            }
            CommentVoteMark(comment: item.comment)
                .font(.caption)
            if let score = item.comment.score {
                Text(score)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(look.secondaryLabel)
                    .layoutPriority(2)
            }
        }
        .lineLimit(1)
        // One stop for VoiceOver: name, date and score. The body stays apart, for its links.
        .accessibilityElement(children: .combine)
    }
}
