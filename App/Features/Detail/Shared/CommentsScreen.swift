import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias MenuTitles = L10n.Localizable.DetailView.ContextMenu.Button

extension View {
    /// What every design does around its list of a gallery's comments: links open in the app,
    /// a comment a link pointed at is scrolled to and highlighted, and the dock is one pill,
    /// "Write a comment".
    func commentsScreen(_ model: CommentsModel, pillSymbol: String? = nil) -> some View {
        modifier(CommentsScreen(model: model, pillSymbol: pillSymbol))
    }

    /// Swipe right to vote up, left to vote down.
    func commentVoteSwipes(_ item: CommentItem, model: CommentsModel) -> some View {
        swipeActions(edge: .leading) {
            if item.comment.votable {
                Button(MenuTitles.voteUp, systemImage: "hand.thumbsup") { model.vote(item, up: true) }
                    .tint(.green)
            }
        }
        .swipeActions(edge: .trailing) {
            if item.comment.votable {
                Button(MenuTitles.voteDown, systemImage: "hand.thumbsdown") { model.vote(item, up: false) }
                    .tint(.red)
            }
        }
    }
}

private struct CommentsScreen: ViewModifier {
    @Bindable var model: CommentsModel
    let pillSymbol: String?

    @Environment(StackRouter.self) private var stack
    @Environment(AppRouter.self) private var appRouter: AppRouter?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .animation(.default, value: model.highlightOpacity)
                .onChange(of: model.scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation { proxy.scrollTo(target, anchor: .top) }
                }
        }
        .navigationTitle(L10n.Localizable.CommentsView.Title.comments)
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.openURL, OpenURLAction { url in
            model.openLink(url, on: stack)
            return .handled
        })
        .task(id: model.isScrollTargetReady) { await model.scrollToTarget() }
        .dock(.pill(DockItem(
            title: L10n.Localizable.Gallery.Comments.write, systemImage: pillSymbol,
            action: .writeComment, isDimmed: !model.canCompose
        ))) { _ in
            if model.canCompose {
                model.compose()
            } else {
                appRouter?.presentSignIn()
            }
        }
        .sheet(item: $model.composer) { composer in
            PostCommentSheet(composer: composer) { text in model.submit(text, for: composer) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: model.composer) { _, composer in composer != nil }
        .hud(model.linkHUD, dismiss: model.dismissLinkState)
    }
}

extension CommentsModel {
    fileprivate var linkHUD: HUDConfiguration? {
        switch linkState {
        case .resolving: .loading
        case .failed(let error): .error(caption: error.alertText)
        case nil: nil
        }
    }

    /// The comment a link pointed at fades in and out.
    func opacity(of item: CommentItem) -> Double {
        item.id == highlightedCommentID ? highlightOpacity : 1
    }

    /// The uploader's comment first, the rest in the site's order.
    var commentsUploaderFirst: [CommentItem] {
        var comments = comments
        if let index = comments.firstIndex(where: \.isUploaderComment), index > 0 {
            comments.insert(comments.remove(at: index), at: 0)
        }
        return comments
    }
}

/// A comment's long-press menu: the votes, Edit for one's own, and Copy.
struct CommentMenu: View {
    let item: CommentItem
    let model: CommentsModel
    var copied: () -> Void = {}

    @Dependency(\.clipboardClient) private var clipboard

    var body: some View {
        if item.comment.votable {
            Button(MenuTitles.voteUp, systemImage: "hand.thumbsup") { model.vote(item, up: true) }
            Button(MenuTitles.voteDown, systemImage: "hand.thumbsdown") { model.vote(item, up: false) }
        }
        if item.comment.editable {
            Button(L10n.Localizable.PostCommentView.Title.editComment, systemImage: "square.and.pencil") {
                model.edit(item)
            }
        }
        Button(L10n.Localizable.ReadingView.ContextMenu.Button.copy, systemImage: "doc.on.doc") {
            clipboard.copyText(item.comment.plainTextContent)
            copied()
        }
    }
}

/// The user's own vote beside a comment's score.
struct CommentVoteMark: View {
    let comment: GalleryComment

    var body: some View {
        if comment.votedUp || comment.votedDown {
            Image(systemName: comment.votedUp ? "hand.thumbsup.fill" : "hand.thumbsdown.fill")
                .foregroundStyle(.tint)
                .accessibilityLabel(comment.votedUp ? MenuTitles.voteUp : MenuTitles.voteDown)
        }
    }
}

/// Each block of a comment's body. Links are `link` runs of the text, so they take the tint and
/// go through the screen's `openURL` action.
struct CommentBlocks: View {
    let item: CommentItem
    let imageSpacing: CGFloat

    @Environment(\.look) private var look

    var body: some View {
        ForEach(item.blocks.indices, id: \.self) { index in
            switch item.blocks[index] {
            case .text(let text):
                Text(text)
                    .foregroundStyle(look.label)
                    .fixedSize(horizontal: false, vertical: true)
            case .images(let images):
                CommentImages(images: images, spacing: imageSpacing)
            }
        }
    }
}

/// A comment's pictures: one at half the list's width, or two at a quarter each, optionally linked.
private struct CommentImages: View {
    let images: [CommentImage]
    let spacing: CGFloat

    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(images.indices, id: \.self) { index in
                let image = images[index]
                let fraction: CGFloat = images.count > 1 ? 4 : 2
                RemoteImage(url: image.imageURL, width: 600 / fraction)
                    .containerRelativeFrame(.horizontal) { width, _ in width / fraction }
                    .onTapGesture {
                        if let link = image.link { openURL(link) }
                    }
                    .accessibilityAddTraits(image.link == nil ? [] : .isLink)
            }
        }
    }
}
