import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias MenuTitles = L10n.Localizable.DetailView.ContextMenu.Button

// MARK: - Shared Comments Modifiers & Components

extension View {
    /// Shared comments screen host: link resolution, target scroll, Write-a-comment dock, and composer sheet.
    func commentsScreen(_ model: CommentsModel, pillSymbol: String? = nil) -> some View {
        modifier(CommentsScreenModifier(model: model, pillSymbol: pillSymbol))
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

private struct CommentsScreenModifier: ViewModifier {
    @Bindable var model: CommentsModel
    let pillSymbol: String?

    @Environment(StackRouter.self) private var stack
    @Environment(AppRouter.self) private var appRouter: AppRouter?

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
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

// MARK: - ShelfCommentsScreen

struct ShelfCommentsScreen: View {
    @State private var model: CommentsModel
    @State private var copyHUD: HUDConfiguration?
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
                    CommentMenu(item: item, model: model) { copyHUD = .copiedToClipboard }
                }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(look.background)
        .commentsScreen(model, pillSymbol: "square.and.pencil")
        .hud($copyHUD)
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
                .layoutPriority(1)
            if item.isUploaderComment {
                Text(L10n.Localizable.Gallery.Comments.uploader)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
            }
            Text(item.comment.commentDate.shortDateAndTime)
                .font(.footnote)
                .foregroundStyle(look.secondaryLabel)
            if !typeSize.isAccessibilitySize {
                Spacer(minLength: Tokens.Spacing.small)
            }
            CommentVoteMark(comment: item.comment)
                .font(.caption)
            if let score = item.comment.score {
                Text(score)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(look.secondaryLabel)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - WallCommentsView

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
                        .commentHighlight(item, model: model)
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
        .toolbar(removing: .title)
        .hud($copyHUD)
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
            Text(item.comment.commentDate.shortDateAndTime)
                .font(.caption)
                .foregroundStyle(look.secondaryLabel)
                .layoutPriority(1)
            if !typeSize.isAccessibilitySize { Spacer(minLength: Tokens.Spacing.small) }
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
        .accessibilityElement(children: .combine)
    }
}

// MARK: - LedgerCommentsView

struct LedgerCommentsView: View {
    @State private var model: CommentsModel
    @State private var copyHUD: HUDConfiguration?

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
                    row(uploader)
                        .id(uploader.id)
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
        .background { look.background.ignoresSafeArea() }
        .commentsScreen(model)
        .hud($copyHUD)
    }

    private func row(_ item: CommentItem) -> some View {
        LedgerCommentRow(item: item)
            .equatable()
            .commentHighlight(item, model: model)
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(look.separator)
            .commentVoteSwipes(item, model: model)
            .contextMenu {
                CommentMenu(item: item, model: model) { copyHUD = .copiedToClipboard }
            }
    }
}

private struct LedgerCommentRow: View, Equatable {
    let item: CommentItem

    @Environment(\.look) private var look

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.item == rhs.item }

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
            .accessibilityElement(children: .combine)
            CommentBlocks(item: item, imageSpacing: 6)
                .font(.subheadline)
                .lineSpacing(2)
        }
        .padding(.vertical, 6)
    }
}
