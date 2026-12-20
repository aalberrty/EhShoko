import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias MenuTitles = L10n.Localizable.DetailView.ContextMenu.Button

// MARK: - Shared Comments Modifiers & Components

extension View {
    /// Shared comments screen host: empty state, link resolution, target scroll, dock, composer, and unified HUD.
    func commentsScreen(
        _ model: CommentsModel, ground: Color, pillSymbol: String? = nil, copyFeedback: CommentsCopyFeedback
    ) -> some View {
        modifier(
            CommentsScreenModifier(model: model, ground: ground, pillSymbol: pillSymbol, copyFeedback: copyFeedback)
        )
    }

    /// Isolates highlight opacity animation to the single targeted comment row rather than the whole list.
    func commentHighlight(_ item: CommentItem, model: CommentsModel) -> some View {
        modifier(CommentHighlightModifier(id: item.id, model: model))
    }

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

/// Isolates comment-copy HUD triggers out of comments list bodies.
@Observable
final class CommentsCopyFeedback {
    var count = 0
    func copied() { count += 1 }
}

private struct CommentsScreenModifier: ViewModifier {
    @Bindable var model: CommentsModel
    let ground: Color
    let pillSymbol: String?
    let copyFeedback: CommentsCopyFeedback

    @State private var transientHUD: HUDConfiguration?
    @Environment(StackRouter.self) private var stack
    @Environment(AppRouter.self) private var appRouter: AppRouter?

    private var activeHUD: HUDConfiguration? {
        model.linkHUD ?? transientHUD
    }

    func body(content: Content) -> some View {
        ZStack {
            ground.ignoresSafeArea()
            if model.comments.isEmpty {
                EmptyStateView(
                    title: L10n.Localizable.Gallery.Comments.Empty.title,
                    message: "",
                    systemImage: "bubble.left"
                )
            } else {
                ScrollViewReader { proxy in
                    content
                        .onChange(of: model.scrollTarget) { _, target in
                            guard let target else { return }
                            withAnimation { proxy.scrollTo(target, anchor: .top) }
                        }
                }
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
            title: model.canCompose
                ? L10n.Localizable.Gallery.Comments.write
                : L10n.Localizable.Gallery.Comments.signIn,
            systemImage: pillSymbol,
            action: .writeComment, isDimmed: !model.canCompose
        ))) { _ in
            if model.canCompose {
                model.compose()
            } else {
                appRouter?.presentSignIn()
            }
        }
        .sheet(item: $model.composer) { composer in
            PostCommentSheet(
                composer: composer,
                errorText: { model.submitError?.alertText ?? model.detail.operationError?.alertText }
            ) { text in
                await model.submitAndWait(text, for: composer)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: model.composer) { _, composer in composer != nil }
        .onChange(of: copyFeedback.count) { transientHUD = .copiedToClipboard }
        .onChange(of: model.detail.operationErrorCount) { _, count in
            guard count > 0, model.composer == nil else { return }
            transientHUD = .error(caption: model.detail.operationError?.alertText)
        }
        .hud(activeHUD) {
            model.dismissLinkState()
            transientHUD = nil
        }
    }
}

private struct CommentHighlightModifier: ViewModifier {
    let id: String
    let model: CommentsModel

    func body(content: Content) -> some View {
        let opacity = model.highlightedCommentID == id ? model.highlightOpacity : 1
        content
            .opacity(opacity)
            .animation(.default, value: opacity)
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
}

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

private struct CommentImages: View {
    let images: [CommentImage]
    let spacing: CGFloat

    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let baseWidth: CGFloat = sizeClass == .regular ? 600 : 360
        HStack(spacing: spacing) {
            ForEach(images.indices, id: \.self) { index in
                let image = images[index]
                let fraction: CGFloat = images.count > 1 ? 4 : 2
                RemoteImage(url: image.imageURL, width: baseWidth / fraction)
                    .containerRelativeFrame(.horizontal) { width, _ in width / fraction }
                    .onTapGesture {
                        if let link = image.link { openURL(link) }
                    }
                    .accessibilityAddTraits(image.link == nil ? [] : .isLink)
            }
        }
    }
}

// MARK: - ShelfCommentsScreen

struct ShelfCommentsScreen: View {
    @State private var model: CommentsModel
    @State private var copyFeedback = CommentsCopyFeedback()
    @Environment(\.look) private var look

    init(detail: GalleryDetailModel, scrollTo commentID: String?) {
        _model = State(initialValue: CommentsModel(detail: detail, scrollTo: commentID))
    }

    var body: some View {
        List(model.commentsUploaderFirst) { item in
            ShelfCommentRow(item: item)
                .equatable()
                .commentHighlight(item, model: model)
                .listRowBackground(look.background)
                .listRowSeparatorTint(look.separator)
                .commentVoteSwipes(item, model: model)
                .contextMenu {
                    CommentMenu(item: item, model: model) { copyFeedback.copied() }
                }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .commentsScreen(model, ground: look.background, pillSymbol: "square.and.pencil", copyFeedback: copyFeedback)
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

struct ShelfCommentByline: View {
    let item: CommentItem
    var isWall = false

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Tokens.Spacing.small))
        layout {
            Text(item.author)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(look.label)
                .layoutPriority(isWall ? 0 : 1)
            if item.isUploaderComment {
                Text(L10n.Localizable.Gallery.Comments.uploader)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
            }
            Text(item.comment.commentDate.shortDateAndTime)
                .font(isWall ? .caption : .footnote)
                .foregroundStyle(look.secondaryLabel)
                .layoutPriority(isWall ? 1 : 0)
            if !typeSize.isAccessibilitySize { Spacer(minLength: Tokens.Spacing.small) }
            CommentVoteMark(comment: item.comment)
                .font(.caption)
            if let score = item.comment.score {
                Text(score)
                    .font(isWall ? .footnote.weight(.semibold) : .footnote)
                    .monospacedDigit()
                    .foregroundStyle(look.secondaryLabel)
                    .layoutPriority(isWall ? 2 : 0)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - WallCommentsView

struct WallCommentsView: View {
    @State private var model: CommentsModel
    @State private var copyFeedback = CommentsCopyFeedback()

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
                        .commentHighlight(item, model: model)
                        .contextMenu {
                            CommentMenu(item: item, model: model) { copyFeedback.copied() }
                        }
                }
            }
            .padding(.horizontal, Tokens.Spacing.medium)
            .padding(.bottom, Tokens.Spacing.large)
        }
        .commentsScreen(
            model, ground: metrics.ground(look), pillSymbol: "square.and.pencil", copyFeedback: copyFeedback
        )
        .toolbar(removing: .title)
    }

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

private struct WallCommentBlock: View, Equatable {
    let item: CommentItem
    let fill: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
            ShelfCommentByline(item: item, isWall: true)
            CommentBlocks(item: item, imageSpacing: 6)
                .font(.subheadline)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, Tokens.Spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - LedgerCommentsView

struct LedgerCommentsView: View {
    @State private var model: CommentsModel
    @State private var copyFeedback = CommentsCopyFeedback()

    @Environment(\.look) private var look

    init(detail: GalleryDetailModel, scrollTo commentID: String?) {
        _model = State(initialValue: CommentsModel(detail: detail, scrollTo: commentID))
    }

    var body: some View {
        let comments = model.commentsUploaderFirst
        let uploader = comments.first?.isUploaderComment == true ? comments.first : nil
        let others = uploader == nil ? comments : Array(comments.dropFirst())
        List {
            if let uploader {
                Section {
                    row(uploader).id(uploader.id)
                } header: {
                    Text(L10n.Localizable.Gallery.Comments.uploader).ledgerSmallCaps()
                }
            }
            Section {
                ForEach(others) { row($0) }
            } header: {
                if uploader != nil, !others.isEmpty {
                    Text(L10n.Localizable.CommentsView.Title.comments).ledgerSmallCaps()
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .commentsScreen(model, ground: look.background, copyFeedback: copyFeedback)
    }

    private func row(_ item: CommentItem) -> some View {
        LedgerCommentRow(item: item)
            .equatable()
            .commentHighlight(item, model: model)
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(look.separator)
            .commentVoteSwipes(item, model: model)
            .contextMenu {
                CommentMenu(item: item, model: model) { copyFeedback.copied() }
            }
    }
}

private struct LedgerCommentRow: View, Equatable {
    let item: CommentItem

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.item == rhs.item }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            byline
            CommentBlocks(item: item, imageSpacing: 6)
                .font(.subheadline)
                .lineSpacing(2)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var byline: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.author).ledgerSmallCaps()
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.comment.commentDate.shortDateAndTime).ledgerSmallCaps()
                    voteAndScore
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(item.author) · \(item.comment.commentDate.shortDateAndTime)")
                    .ledgerSmallCaps()
                    .lineLimit(1)
                Spacer(minLength: 8)
                voteAndScore
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var voteAndScore: some View {
        CommentVoteMark(comment: item.comment)
            .font(.caption2)
        if let score = item.comment.score {
            Text(score)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(look.secondaryLabel)
        }
    }
}
