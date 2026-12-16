import EhFeatures
import SwiftUI

/// Ledger's Comments (`ledger.md` section 4, child screens): a plain list with hairlines, the
/// uploader's comment first under its heading. Each comment has its author and date in small
/// capitals with the score trailing, then its text. Swipe right to vote up, left to vote down;
/// the long-press menu has the same, Edit for one's own and Copy. The dock is one pill, "Write
/// a comment". A comment linked from outside is scrolled to and highlighted, as in v3.
struct LedgerCommentsView: View {
    @State private var model: CommentsModel
    @State private var copyHUD: HUDConfiguration?

    @Environment(\.look) private var look

    init(detail: GalleryDetailModel, scrollTo commentID: String?) {
        _model = State(initialValue: CommentsModel(detail: detail, scrollTo: commentID))
    }

    var body: some View {
        let comments = model.comments
        let uploader = comments.first(where: \.isUploaderComment)
        let others = comments.filter { !$0.isUploaderComment }
        List {
            if let uploader {
                Section {
                    row(uploader)
                } header: {
                    heading(L10n.Localizable.Gallery.Comments.uploader)
                }
            }
            Section {
                ForEach(others) { row($0) }
            } header: {
                if uploader != nil, !others.isEmpty {
                    heading(L10n.Localizable.CommentsView.Title.comments)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background { look.background.ignoresSafeArea() }
        .commentsScreen(model)
        .hud($copyHUD)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .ledgerSmallCaps()
    }

    private func row(_ item: CommentItem) -> some View {
        LedgerCommentRow(item: item)
            .equatable()
            .opacity(model.opacity(of: item))
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(look.separator)
            .commentVoteSwipes(item, model: model)
            .contextMenu {
                CommentMenu(item: item, model: model) { copyHUD = .copiedToClipboard }
            }
    }
}

/// One comment: author and date in small capitals, the score trailing in monospaced digits,
/// then each block of the body, its links as `link` runs that go through the screen's
/// `openURL`.
private struct LedgerCommentRow: View, Equatable {
    let item: CommentItem

    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(item.author) · \(item.comment.commentDate.shortDateAndTime)")
                    .ledgerSmallCaps()
                    .lineLimit(1)
                Spacer(minLength: 8)
                CommentVoteMark(comment: item.comment)
                    .font(.caption2)
                if let score = item.comment.score {
                    Text(score)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(look.secondaryLabel)
                }
            }
            // One stop for VoiceOver: name, date and score. The body stays apart, for its links.
            .accessibilityElement(children: .combine)
            CommentBlocks(item: item, imageSpacing: 6)
                .font(.subheadline)
                .lineSpacing(2)
        }
        .padding(.vertical, 6)
    }
}
