import EhCore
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

/// Writes a new comment or edits an existing one, staying open with a spinner until the server responds.
struct PostCommentSheet: View {
    let composer: CommentComposer
    let errorText: () -> String?
    let onPost: (String) async -> Bool

    @State private var text: String
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(
        composer: CommentComposer,
        errorText: @escaping () -> String? = { nil },
        onPost: @escaping (String) async -> Bool
    ) {
        self.composer = composer
        self.errorText = errorText
        self.onPost = onPost
        _text = State(initialValue: composer.initialText)
    }

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedInitial: String { composer.initialText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasUnsavedChanges: Bool { trimmedText != trimmedInitial }
    private var canSubmit: Bool {
        guard !isSubmitting, !trimmedText.isEmpty else { return false }
        return !composer.isEditing || hasUnsavedChanges
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                if let errorMessage {
                    HStack(alignment: .top, spacing: Tokens.Spacing.small) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .accessibilityHidden(true)
                        Text(errorMessage)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .padding(.horizontal, Tokens.Spacing.medium)
                    .padding(.vertical, Tokens.Spacing.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.1), in: .rect(cornerRadius: Tokens.Radius.chip, style: .continuous))
                    .padding(.horizontal)
                    .padding(.top, Tokens.Spacing.small)
                }
                TextEditor(text: $text)
                    .focused($isFocused)
                    .scrollContentBackground(.hidden)
                    .disabled(isSubmitting)
                    .padding(.horizontal)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCloseButton { dismiss() }
                        .disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        SheetConfirmButton { submit() }
                            .disabled(!canSubmit)
                    }
                }
            }
        }
        .interactiveDismissDisabled(isSubmitting || hasUnsavedChanges)
        .presentationDetents([.medium, .large])
        .onAppear { isFocused = true }
    }

    private var title: String {
        composer.isEditing
            ? L10n.Localizable.PostCommentView.Title.editComment
            : L10n.Localizable.PostCommentView.Title.postComment
    }

    private func submit() {
        guard canSubmit else { return }
        let payload = trimmedText
        isSubmitting = true
        errorMessage = nil
        isFocused = false
        Task {
            let succeeded = await onPost(payload)
            if succeeded {
                dismiss()
            } else {
                isSubmitting = false
                errorMessage = errorText() ?? L10n.Localizable.ErrorView.Title.unknown
                isFocused = true
            }
        }
    }
}

// MARK: - TagDetailSheet

/// Shelf's translated tag detail sheet: namespace header, description, images, search/vote actions, and links.
struct TagDetailSheet: View {
    let detail: TagDetail
    var model: GalleryDetailModel?

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.look) private var look
    @State private var hud: HUDConfiguration?
    @State private var searchCount = 0

    private var resolvedModel: GalleryDetailModel? {
        model ?? GalleryDetailModel.tagDetailModel(for: detail)
    }

    private var matchingTag: (chip: DetailTagChip, namespace: TagNamespace?)? {
        guard let resolvedModel else { return nil }
        for row in resolvedModel.tagRows {
            if let chip = row.chips.first(where: { $0.detail == detail }) {
                return (chip, row.tag.namespace)
            }
        }
        return nil
    }

    var body: some View {
        let tag = matchingTag
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Spacing.xLarge) {
                    header(namespace: tag?.namespace)
                    if !detail.imageURLs.isEmpty {
                        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                            sectionHeader(L10n.Localizable.TagDetailView.Section.Title.images)
                            images
                        }
                    }
                    if let chip = tag?.chip, let resolvedModel {
                        actions(chip, model: resolvedModel)
                    }
                    if !detail.links.isEmpty {
                        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
                            sectionHeader(L10n.Localizable.TagDetailView.Section.Title.links)
                            links
                        }
                    }
                }
                .padding(.vertical)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .hud($hud)
        .onChange(of: resolvedModel?.operationErrorCount ?? 0) { _, count in
            guard count > 0 else { return }
            hud = .error(caption: resolvedModel?.operationError?.alertText)
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: searchCount)
        .sensoryFeedback(trigger: resolvedModel?.feedback) { _, feedback in
            feedback.map { $0.isSuccess ? .success : .error }
        }
    }

    private func header(namespace: TagNamespace?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let namespace {
                HStack(spacing: 6) {
                    Circle().fill(namespace.markColor).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(namespace.localizedName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(look.secondaryLabel)
                }
            }
            Text(detail.title.removingEmojiPresentation)
                .font(.title2.bold())
                .lookTitleDesign()
                .foregroundStyle(look.label)
                .accessibilityAddTraits(.isHeader)
            if !detail.description.isEmpty {
                Text(detail.description)
                    .font(.subheadline)
                    .foregroundStyle(look.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .padding(.horizontal)
            .accessibilityAddTraits(.isHeader)
    }

    private var images: some View {
        let width: CGFloat = sizeClass == .regular ? 200 : 110
        return ScrollView(.horizontal) {
            LazyHStack(spacing: Tokens.Spacing.small) {
                ForEach(detail.imageURLs, id: \.self) { url in
                    RemoteImage(url: url, width: width, height: width / Tokens.Aspect.preview)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, Tokens.Spacing.large, for: .scrollContent)
    }

    private func actions(_ chip: DetailTagChip, model: GalleryDetailModel) -> some View {
        FlowLayout(spacing: Tokens.Spacing.small) {
            actionButton(L10n.Localizable.SearchView.Title.search, systemImage: "magnifyingglass") {
                searchCount += 1
                dismiss()
                stack?.push(.search(keyword: chip.searchKeyword))
            }
            if model.isLoggedIn {
                ForEach(chip.votes) { vote in
                    actionButton(vote.title, systemImage: vote.systemImage) {
                        model.voteTag(chip, vote: vote.id)
                    }
                }
            }
        }
        .padding(.horizontal)
    }

    private func actionButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(look.label)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 38)
                .background(look.surface, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.cardPress)
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
            ForEach(detail.links, id: \.self) { url in
                Link(destination: url) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(url.absoluteString)
                            .font(.callout.weight(.medium))
                            .multilineTextAlignment(.leading)
                        Image(systemName: "arrow.up.forward")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(.tint)
                }
            }
        }
        .padding(.horizontal)
    }
}

// MARK: - Detail Feedback Overlay, Hidden Bar Title & Cached-Page Banner

/// Isolates HUD, copy, and search feedback triggers out of gallery page root view bodies.
@Observable
final class DetailFeedbackHost {
    var hud: HUDConfiguration?
    var copyCount = 0
    var searchCount = 0

    func copied() {
        copyCount += 1
        hud = .copiedToClipboard
    }

    func searched() {
        searchCount += 1
    }
}

extension View {
    func galleryFeedbackOverlay(_ feedback: DetailFeedbackHost, model: GalleryDetailModel) -> some View {
        overlay { DetailFeedbackOverlay(feedback: feedback, model: model) }
    }

    func galleryHiddenBarTitle(_ model: GalleryDetailModel) -> some View {
        modifier(GalleryHiddenBarTitle(model: model))
    }
}

private struct DetailFeedbackOverlay: View {
    @Bindable var feedback: DetailFeedbackHost
    let model: GalleryDetailModel

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .hud($feedback.hud)
            .galleryFavoriteHUD(model, hud: $feedback.hud)
            .sensoryFeedback(.success, trigger: feedback.copyCount)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: feedback.searchCount)
    }
}

private struct GalleryHiddenBarTitle: ViewModifier {
    let model: GalleryDetailModel
    @Environment(SettingsStore.self) private var settings

    func body(content: Content) -> some View {
        content.hiddenBarTitle(model.titles.shown(prefersJapanese: settings.displaysJapaneseTitle).parsed.core)
    }
}

/// Keeps the cached-page offline/refresh-failed banner visible with an inline spinner while retrying.
struct GalleryCachedBanner: View {
    let model: GalleryDetailModel
    var cornerRadius: CGFloat = Tokens.Radius.chip
    var topPadding: CGFloat = 0
    var horizontalPadding: CGFloat = 0

    @State private var lastFailure: AppError?
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    private var activeError: AppError? {
        model.loadingState.failed ?? (model.loadingState.isLoading ? lastFailure : nil)
    }

    var body: some View {
        Group {
            if let error = activeError {
                banner(for: error, isRetrying: model.loadingState.isLoading)
                    .padding(.horizontal, horizontalPadding)
                    .padding(.top, topPadding)
            }
        }
        .onChange(of: model.loadingState, initial: true) { _, state in
            switch state {
            case .failed(let error): lastFailure = error
            case .idle: lastFailure = nil
            case .loading: break
            }
        }
    }

    private func banner(for error: AppError, isRetrying: Bool) -> some View {
        let icon = error == .networkingFailed ? "wifi.slash" : "exclamationmark.triangle"
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Image(systemName: icon)
                .foregroundStyle(look.secondaryLabel)
                .accessibilityHidden(true)
            Text(error.savedPageNotice)
                .font(.footnote)
                .foregroundStyle(look.label)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isRetrying {
                ProgressView().controlSize(.small)
            } else if error.isRetryable {
                Button { model.refetch() } label: {
                    Text(L10n.Localizable.ErrorView.Button.retry).hitAreaOutset()
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .hitAreaOutsetReturned()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(look.surface, in: .rect(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
