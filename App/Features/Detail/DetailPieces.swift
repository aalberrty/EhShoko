import EhFeatures
import EhModels
import SwiftUI

// MARK: - PreviewThumbnailView

/// One page preview: a sprite tile, a standalone image, or a placeholder filling the proposed width.
struct PreviewThumbnailView: View, Equatable {
    let thumbnail: PreviewThumbnail?
    /// The preview failed to load; tapping the cell retries it.
    var failed = false

    var body: some View {
        switch thumbnail?.source {
        case .sprite(let sheetURL, let x, let tileWidth, let height):
            SpriteThumbnail(sheetURL: sheetURL, cropRect: CGRect(x: x, y: 0, width: tileWidth, height: height))
        case .image(let url):
            StandalonePreview(url: url)
        case nil where failed:
            ImagePlaceholder(aspectRatio: Tokens.Aspect.preview, style: .plain)
                .overlay {
                    Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
        case nil:
            ImagePlaceholder(aspectRatio: Tokens.Aspect.preview, style: .activity)
        }
    }
}

// MARK: - PostCommentSheet

/// Writes a new comment or edits an existing one.
struct PostCommentSheet: View {
    let composer: CommentComposer
    let onPost: (String) -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(composer: CommentComposer, onPost: @escaping (String) -> Void) {
        self.composer = composer
        self.onPost = onPost
        _text = State(initialValue: composer.initialText)
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .focused($isFocused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        SheetConfirmButton {
                            onPost(text)
                            dismiss()
                        }
                        .disabled(text.isEmpty)
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isFocused = true }
    }

    private var title: String {
        composer.isEditing
            ? L10n.Localizable.PostCommentView.Title.editComment
            : L10n.Localizable.PostCommentView.Title.postComment
    }
}

// MARK: - TagDetailSheet

/// Shelf's translated tag detail sheet: description, sample images, and links (no Close button at medium detent).
struct TagDetailSheet: View {
    let detail: TagDetail

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Spacing.xLarge) {
                    Text(detail.description)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal)
                    VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                        header(L10n.Localizable.TagDetailView.Section.Title.images)
                        images
                    }
                    VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                        header(L10n.Localizable.TagDetailView.Section.Title.links)
                        links
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle(detail.title.removingEmojiPresentation)
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .padding(.horizontal)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var images: some View {
        if detail.imageURLs.isEmpty {
            EmptyStateView()
        } else {
            let width: CGFloat = sizeClass == .regular ? 200 : 110
            ScrollView(.horizontal) {
                LazyHStack(spacing: Tokens.Spacing.small) {
                    ForEach(detail.imageURLs, id: \.self) { url in
                        RemoteImage(url: url, width: width, height: width / Tokens.Aspect.preview)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, Tokens.Spacing.large, for: .scrollContent)
        }
    }

    @ViewBuilder
    private var links: some View {
        if detail.links.isEmpty {
            EmptyStateView()
        } else {
            VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                ForEach(detail.links, id: \.self) { url in
                    Link(destination: url) {
                        Text(url.absoluteString)
                            .font(.callout.bold())
                            .multilineTextAlignment(.leading)
                    }
                    .tint(.secondary)
                }
            }
            .padding(.horizontal)
        }
    }
}
