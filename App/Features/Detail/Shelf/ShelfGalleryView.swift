import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - ShelfGalleryView

/// Shelf's gallery page: two-column layout from 700 pt wide, compact stack below.
struct ShelfGalleryView: View {
    let model: GalleryDetailModel

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(AppRouter.self) private var appRouter: AppRouter?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.look) private var look
    @Dependency(\.clipboardClient) private var clipboard

    @State private var isWideOverride: Bool?
    @State private var feedback = DetailFeedbackHost()

    var body: some View {
        ScrollView {
            if isWide { wide } else { compact }
        }
        .background(look.background)
        .onGeometryChange(for: Bool.self) { $0.size.width >= ShelfGalleryLayout.twoColumnWidth } action: {
            isWideOverride = $0
        }
        .galleryHiddenBarTitle(model)
        .toolbar {
            ShelfGalleryToolbar(model: model) { keyword in stack?.push(.search(keyword: keyword)) }
        }
        .galleryDock(.shelf, model: model, signIn: signIn)
        .galleryFeedbackOverlay(feedback, model: model)
    }

    private var isWide: Bool {
        isWideOverride ?? (sizeClass == .regular)
    }

    private var compact: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ShelfGalleryHeader(model: model, copy: copy)
            ShelfGalleryMain(model: model, signIn: signIn)
            ShelfGalleryMore(model: model)
        }
        .padding(.top, Tokens.Spacing.small)
        .padding(.bottom, Tokens.Spacing.xLarge)
    }

    private var wide: some View {
        HStack(alignment: .top, spacing: Tokens.Spacing.small) {
            VStack(alignment: .leading, spacing: 0) {
                ShelfGalleryHeader(model: model, copy: copy)
                ShelfGalleryMain(model: model, signIn: signIn)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            VStack(alignment: .leading, spacing: 0) {
                ShelfGalleryMore(model: model)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.top, -18)
        }
        .padding(.horizontal, Tokens.Spacing.small)
        .padding(.top, Tokens.Spacing.small)
        .padding(.bottom, Tokens.Spacing.xLarge)
    }

    private func signIn() {
        appRouter?.presentSignIn()
    }

    private func copy(_ text: String) {
        clipboard.copyText(text)
        feedback.copied()
    }
}

private struct ShelfGalleryMain: View {
    let model: GalleryDetailModel
    let signIn: () -> Void

    var body: some View {
        if let failure = model.loadingState.failed, model.detail == nil || !failure.isRetryable {
            failureView(failure)
                .statusActionForm(.filled)
                .padding(.top, Tokens.Spacing.xxLarge)
        } else if let detail = model.detail {
            GalleryCachedBanner(
                model: model, topPadding: Tokens.Spacing.medium, horizontalPadding: Tokens.Spacing.large
            )
            ShelfGalleryFigures(detail: detail, model: model, isTranslated: model.isTranslated)
                .padding(.top, Tokens.Spacing.medium)
            ShelfGalleryActions(model: model, signIn: signIn)
            ShelfGalleryPreviews(model: model)
        } else {
            ShelfGalleryPlaceholder()
        }
    }

    @ViewBuilder
    private func failureView(_ failure: AppError) -> some View {
        if failure.needsSignIn {
            ErrorStateView(
                error: failure,
                actionTitle: L10n.Localizable.NotLoginView.Button.login,
                secondaryAction: failure.isRetryable
                    ? .init(title: L10n.Localizable.ErrorView.Button.retry, perform: model.refetch)
                    : nil,
                retry: signIn
            )
        } else {
            ErrorStateView(error: failure, retry: failure.isRetryable ? { model.refetch() } : nil)
        }
    }
}

private struct ShelfGalleryMore: View {
    let model: GalleryDetailModel

    var body: some View {
        if model.detail != nil, model.loadingState.failed?.isRetryable != false {
            ShelfGalleryTags(model: model)
            ShelfGalleryComments(model: model)
        }
    }
}

// MARK: - ShelfGalleryHeader

struct ShelfGalleryHeader: View {
    let model: GalleryDetailModel
    let copy: (String) -> Void

    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize

    static let coverSize = CGSize(width: 132, height: 189)

    var body: some View {
        let title = model.titles.shown(prefersJapanese: settings.displaysJapaneseTitle)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        VStack(alignment: .leading, spacing: 0) {
            layout {
                ShelfGalleryCover(url: model.gallery.coverURL ?? model.detail?.coverURL)
                ShelfGalleryHeading(model: model, title: title, isStacked: typeSize.isAccessibilitySize, copy: copy)
            }
            .padding(.leading, ShelfGalleryLayout.leading)
            .padding(.trailing, ShelfGalleryLayout.trailing)
            if let other = title.other {
                ShelfGalleryOtherTitle(text: other, copy: copy)
                    .padding(.top, 12)
            }
        }
    }
}

private struct ShelfGalleryCover: View {
    let url: URL?
    @Environment(\.look) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        CoverImage(url: url, size: ShelfGalleryHeader.coverSize, cornerRadius: 12)
            .background {
                shape
                    .fill(look.background)
                    .shadow(color: .black.opacity(0.28), radius: 15, y: 10)
            }
            .overlay { shape.strokeBorder(.gray.opacity(0.35), lineWidth: 0.5) }
    }
}

private struct ShelfGalleryHeading: View {
    let model: GalleryDetailModel
    let title: ShownGalleryTitle
    let isStacked: Bool
    let copy: (String) -> Void

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                CategoryMark(model.gallery.category, style: .capsule)
                if let event = title.parsed.event {
                    Text(event)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(look.secondaryLabel)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .frame(minHeight: 20)
                        .background(look.fill3, in: .capsule)
                }
            }
            Text(title.parsed.core)
                .font(.title3.bold())
                .lookTitleDesign()
                .foregroundStyle(look.label)
                .lineLimit(isStacked ? nil : 4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
                .contextMenu {
                    Button(title.full, systemImage: "doc.on.doc") { copy(title.full) }
                    if let other = title.other {
                        Button(other, systemImage: "doc.on.doc") { copy(other) }
                    }
                }
            if let credit = title.parsed.dottedCredit {
                GalleryCredit(model: model, title: title) { keyword in
                    stack?.push(.search(keyword: keyword))
                } label: {
                    Text(credit)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.tint)
                        .multilineTextAlignment(.leading)
                }
                .padding(.top, 6)
            }
            Spacer(minLength: Tokens.Spacing.small)
            ShelfGalleryUploader(
                uploader: model.uploader,
                postedDate: model.detail?.postedDate ?? model.gallery.postedDate
            )
            .equatable()
        }
        .lineLimit(isStacked ? nil : 2)
        .frame(
            maxWidth: .infinity,
            minHeight: isStacked ? nil : ShelfGalleryHeader.coverSize.height,
            alignment: .topLeading
        )
    }
}

private struct ShelfGalleryUploader: View, Equatable {
    let uploader: String?
    let postedDate: Date

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(\.look) private var look

    private static let uploaderLink = URL(string: "ehshoko-gallery:uploader")

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.uploader == rhs.uploader && lhs.postedDate == rhs.postedDate
    }

    var body: some View {
        if let uploader, !uploader.isEmpty {
            Text(line(uploader: uploader))
                .font(.footnote)
                .foregroundStyle(look.secondaryLabel)
                .environment(\.openURL, OpenURLAction { _ in
                    stack?.push(.search(keyword: DetailSearchKeyword.uploader(uploader)))
                    return .handled
                })
        }
    }

    private func line(uploader: String) -> AttributedString {
        let posted = postedDate.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
        var line = AttributedString(L10n.Localizable.Gallery.uploadedBy(uploader, posted))
        if let range = line.range(of: uploader) {
            line[range].link = Self.uploaderLink
            line[range].font = .footnote.weight(.medium)
        }
        return line
    }
}

private struct ShelfGalleryOtherTitle: View {
    let text: String
    let copy: (String) -> Void

    @Environment(\.look) private var look
    @State private var isExpanded = false

    var body: some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.caption)
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(isExpanded ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.disabled)
            Image(systemName: "chevron.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(look.secondaryLabel)
                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                .accessibilityHidden(true)
        }
        .padding(.leading, ShelfGalleryLayout.leading)
        .padding(.trailing, ShelfGalleryLayout.trailing)
        .contentShape(.rect)
        .onTapGesture { withAnimation(.snappy) { isExpanded.toggle() } }
        .contextMenu {
            Button(L10n.Localizable.ReadingView.ContextMenu.Button.copy, systemImage: "doc.on.doc") {
                copy(text)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: L10n.Localizable.ReadingView.ContextMenu.Button.copy) { copy(text) }
    }
}

// MARK: - ShelfGalleryToolbar, Section Heading & Layout

struct ShelfGalleryToolbar: ToolbarContent {
    let model: GalleryDetailModel
    let similar: (String) -> Void

    var body: some ToolbarContent {
        if let url = model.gallery.galleryURL {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: url) {
                    Label(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up")
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button(L10n.Localizable.GalleryInfosView.Title.galleryInfos, systemImage: "info.circle") {
                    model.destination = .galleryInfos
                }
                Button(L10n.Localizable.Gallery.Action.similar, systemImage: "photo.on.rectangle.angled") {
                    if let keyword = model.similarGalleryKeyword { similar(keyword) }
                }
                .disabled(model.similarGalleryKeyword == nil)
                Section {
                    Button(L10n.Localizable.Gallery.Action.archive, systemImage: "arrow.down.circle") {
                        model.showArchives()
                    }
                    .disabled(!model.canOpenArchives)
                    Button(model.torrentsTitle, systemImage: "square.and.arrow.down") {
                        model.showTorrents()
                    }
                    .disabled(model.torrentCount == 0)
                }
            } label: {
                Label(L10n.Localizable.List.Action.more, systemImage: "ellipsis")
            }
            .disabled(!model.isMenuEnabled)
        }
    }
}

struct ShelfGallerySectionHeading: View {
    let title: String
    var link: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).lookSectionHeader()
            Spacer(minLength: Tokens.Spacing.small)
            if let link {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(link)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tint)
                    .hitAreaOutset()
                }
                .buttonStyle(.plain)
                .hitAreaOutsetReturned()
            }
        }
        .padding(.leading, ShelfGalleryLayout.leading)
        .padding(.trailing, ShelfGalleryLayout.trailing)
        .frame(minHeight: 30)
        .padding(.top, 18)
    }
}

nonisolated enum ShelfGalleryLayout {
    static let leading: CGFloat = 20
    static let trailing: CGFloat = 16
    static let twoColumnWidth: CGFloat = 700
}
