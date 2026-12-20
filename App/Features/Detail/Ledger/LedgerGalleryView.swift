import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

private typealias Action = L10n.Localizable.Gallery.Action
private typealias Figure = L10n.Localizable.Gallery.Figure

// MARK: - LedgerGalleryView

/// Ledger's document-style gallery page. Dock updates and sections are isolated in subviews so
/// `LedgerGalleryView.body` never observes `UserStore` or `model.readingProgress` while covered by the Reader.
struct LedgerGalleryView: View {
    let model: GalleryDetailModel

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(AppRouter.self) private var appRouter: AppRouter?
    @Environment(\.look) private var look
    @Dependency(\.clipboardClient) private var clipboard

    @State private var feedback = DetailFeedbackHost()

    fileprivate static let factsID = "facts"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    LedgerGalleryHeader(model: model, search: search, copy: copy)
                        .padding(.top, 6)
                    LedgerGallerySections(model: model, signIn: signIn, searchUploader: searchUploader)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
            .toolbar { toolbar(rate: { rate(proxy) }) }
            .galleryDock(.ledger(rate: { rate(proxy) }), model: model, signIn: signIn)
        }
        .background { look.background.ignoresSafeArea() }
        .galleryHiddenBarTitle(model)
        .galleryFeedbackOverlay(feedback, model: model)
    }

    @ToolbarContentBuilder
    private func toolbar(rate: @escaping () -> Void) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let url = model.gallery.galleryURL {
                ShareLink(item: url) {
                    Label(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up")
                }
            }
            Menu {
                LedgerGalleryMoreMenu(model: model, rate: rate, search: search)
            } label: {
                Label(L10n.Localizable.List.Action.more, systemImage: "ellipsis")
            }
            .menuOrder(.fixed)
        }
    }

    private func rate(_ proxy: ScrollViewProxy) {
        guard model.detail != nil, !model.showsRatingControl else { return }
        withAnimation(.snappy(duration: 0.25)) {
            proxy.scrollTo(Self.factsID, anchor: .top)
        }
        Task {
            try? await Task.sleep(for: .milliseconds(280))
            if !model.showsRatingControl { model.toggleRatingControl() }
        }
    }

    private func search(_ keyword: String) {
        feedback.searched()
        stack?.push(.search(keyword: keyword))
    }

    private func searchUploader(_ uploader: String) {
        search(DetailSearchKeyword.uploader(uploader))
    }

    private func copy(_ text: String) {
        clipboard.copyText(text)
        feedback.copied()
    }

    private func signIn() {
        appRouter?.presentSignIn()
    }
}

private struct LedgerGalleryMoreMenu: View {
    let model: GalleryDetailModel
    let rate: () -> Void
    let search: (String) -> Void

    var body: some View {
        let hasPage = model.detail != nil
        Button(Action.rate, systemImage: "star", action: rate)
            .disabled(!model.isLoggedIn || !hasPage)
        Button(Action.archive, systemImage: "arrow.down.circle") { model.showArchives() }
            .disabled(!model.canOpenArchives)
        Button(model.torrentsTitle, systemImage: "square.and.arrow.down") { model.showTorrents() }
            .disabled(model.torrentCount == 0)
        Button(L10n.Localizable.GalleryInfosView.Title.galleryInfos, systemImage: "info.circle") {
            model.destination = .galleryInfos
        }
        .disabled(!hasPage)
        Button(Action.similar, systemImage: "photo.on.rectangle.angled") {
            if let keyword = model.similarGalleryKeyword { search(keyword) }
        }
        .disabled(model.similarGalleryKeyword == nil)
    }
}

private struct LedgerGallerySections: View {
    let model: GalleryDetailModel
    let signIn: () -> Void
    let searchUploader: (String) -> Void

    var body: some View {
        if let error = model.loadingState.failed, model.detail == nil || !error.isRetryable {
            failureView(error)
                .statusActionForm(.filled)
                .frame(maxWidth: .infinity)
                .padding(.top, 48)
        } else {
            if model.detail != nil {
                GalleryCachedBanner(model: model, cornerRadius: 10, topPadding: 16)
            }
            LedgerGalleryFacts(
                values: LedgerGalleryFacts.Values(
                    detail: model.detail, isTranslated: model.isTranslated, parodies: model.parodies
                ),
                model: model, signIn: signIn, searchUploader: searchUploader
            )
            .equatable()
            .id(LedgerGalleryView.factsID)
            .padding(.top, 18)
            LedgerGalleryTags(model: model)
                .padding(.top, 22)
            LedgerGalleryPreviews(model: model)
                .padding(.top, 22)
            if model.detail != nil {
                LedgerGalleryCommentsLink(model: model)
                    .padding(.top, 22)
            }
        }
    }

    @ViewBuilder
    private func failureView(_ error: AppError) -> some View {
        if error.needsSignIn {
            ErrorStateView(
                error: error,
                actionTitle: L10n.Localizable.NotLoginView.Button.login,
                secondaryAction: error.isRetryable
                    ? .init(title: L10n.Localizable.ErrorView.Button.retry, perform: model.refetch)
                    : nil,
                retry: signIn
            )
        } else {
            ErrorStateView(error: error, retry: error.isRetryable ? { model.refetch() } : nil)
        }
    }
}

private struct LedgerGalleryCommentsLink: View {
    let model: GalleryDetailModel
    @Environment(\.look) private var look

    var body: some View {
        Button {
            model.destination = .comments(scrollTo: nil)
        } label: {
            VStack(spacing: 0) {
                LedgerRule()
                HStack(alignment: .firstTextBaseline) {
                    Text(L10n.Localizable.Reader.Closing.comments(model.comments.count))
                        .lookSectionHeader()
                    Spacer(minLength: 12)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(look.tertiaryLabel)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 12)
                LedgerRule()
            }
            .contentShape(.rect)
        }
        .buttonStyle(.cardPress)
    }
}

// MARK: - LedgerGalleryHeader (Lazy GalleryCredit)

struct LedgerGalleryHeader: View {
    let model: GalleryDetailModel
    let search: (String) -> Void
    let copy: (String) -> Void

    static let coverSize = CGSize(width: 104, height: 149)

    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 24

    var body: some View {
        let shown = model.titles.shown(prefersJapanese: settings.displaysJapaneseTitle)
        let coverURL = model.gallery.coverURL ?? model.detail?.coverURL
        let category = model.detail?.category ?? model.gallery.category
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 16) {
                cover(url: coverURL)
                text(shown: shown, category: category)
            }
        } else {
            HStack(alignment: .top, spacing: 16) {
                text(shown: shown, category: category)
                cover(url: coverURL)
            }
        }
    }

    private func cover(url: URL?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return CoverImage(url: url, size: Self.coverSize, cornerRadius: 7)
            .background {
                shape
                    .fill(look.background)
                    .frame(width: Self.coverSize.width, height: Self.coverSize.height)
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            }
    }

    private func text(shown: ShownGalleryTitle, category: EhModels.Category) -> some View {
        let notes = (shown.parsed.event.map { [$0] } ?? []) + shown.parsed.flags
        let name = Text(category.localizedName).foregroundStyle(category.markColor)
        let notesSuffix = notes.map { " · " + $0 }.joined()
        return VStack(alignment: .leading, spacing: 7) {
            Text("\(name)\(notesSuffix)")
                .ledgerSmallCaps()
                .lineLimit(1)
            Text(shown.parsed.core)
                .font(.system(size: titleSize, weight: .bold, design: look.titleDesign))
                .foregroundStyle(look.label)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .onLongPressGesture { copy(shown.full) }
                .accessibilityAction(named: L10n.Localizable.ReadingView.ContextMenu.Button.copy) { copy(shown.full) }
            if let credit = shown.parsed.credit {
                GalleryCredit(model: model, title: shown, search: search) {
                    Text(credit)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.tint)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
            }
            if let other = shown.other {
                Text(other)
                    .font(.caption)
                    .foregroundStyle(look.secondaryLabel)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .onLongPressGesture { copy(other) }
                    .accessibilityAction(named: L10n.Localizable.ReadingView.ContextMenu.Button.copy) { copy(other) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - LedgerGalleryFacts & Previews Strip

struct LedgerGalleryFacts: View, Equatable {
    struct Values: Equatable {
        let detail: GalleryDetail
        let isTranslated: Bool
        let parodies: [String]

        init?(detail: GalleryDetail?, isTranslated: Bool, parodies: [String]) {
            guard let detail else { return nil }
            self.detail = detail
            self.isTranslated = isTranslated
            self.parodies = parodies
        }
    }

    let values: Values?
    let model: GalleryDetailModel
    let signIn: () -> Void
    let searchUploader: (String) -> Void

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.values == rhs.values && lhs.model === rhs.model
    }

    static func size(of detail: GalleryDetail) -> String {
        Double(detail.sizeCount).formatted(.number.precision(.fractionLength(0...2))) + " " + detail.sizeType
    }

    var body: some View {
        let table = LedgerRuledTable(items: Fact.allCases, columns: typeSize.isAccessibilitySize ? 1 : 2) { cell($0) }
        if values == nil {
            table.shimmering()
        } else {
            table
        }
    }

    private enum Fact: Int, CaseIterable, Identifiable {
        case rating, favorited, pages, size, language, posted, uploader, parody
    }

    @ViewBuilder
    private func cell(_ fact: Fact) -> some View {
        if let values {
            switch fact {
            case .rating:
                LedgerRatingFactCell(detail: values.detail, model: model, signIn: signIn)
            case .uploader:
                let uploader = values.detail.uploader
                Button { searchUploader(uploader) } label: {
                    LedgerLabelledCell(label: Figure.uploader) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(uploader)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.tint)
                                .lineLimit(2)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(look.tertiaryLabel)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.cardPress)
            default:
                LedgerLabelledCell(label: label(fact, values)) { content(fact, values) }
            }
        } else {
            LedgerLabelledCell(label: label(fact, nil)) {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(look.fill3)
                    .frame(width: fact.rawValue.isMultiple(of: 3) ? 96 : 72, height: 14)
                    .padding(.vertical, 3)
                    .accessibilityHidden(true)
            }
        }
    }

    private func label(_ fact: Fact, _ values: Values?) -> String {
        switch fact {
        case .rating: Figure.rating
        case .favorited: Figure.favorited
        case .pages: Figure.pages
        case .size: Figure.size
        case .language: Figure.language
        case .posted: Figure.posted
        case .uploader: Figure.uploader
        case .parody:
            values.map { $0.parodies.isEmpty } == true
                ? L10n.Localizable.GalleryInfosView.Title.category : Figure.parody
        }
    }

    @ViewBuilder
    private func content(_ fact: Fact, _ values: Values) -> some View {
        let detail = values.detail
        switch fact {
        case .favorited:
            value(detail.favoritedCount.formatted())
        case .pages:
            LedgerPagesFactValue(pageCount: detail.pageCount, model: model)
        case .size:
            value(Self.size(of: detail))
        case .language:
            value(detail.language.localizedName, detail: values.isTranslated ? "· " + Figure.translated : nil)
        case .posted:
            value(
                detail.postedDate.formatted(.dateTime.day().month(.abbreviated).year()),
                detail: detail.postedDate.formatted(.dateTime.hour().minute())
            )
        case .parody:
            if values.parodies.isEmpty {
                Text(detail.category.localizedName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(detail.category.markColor)
                    .lineLimit(1)
            } else {
                value(values.parodies.joined(separator: ", "))
            }
        case .rating, .uploader:
            EmptyView()
        }
    }

    private func value(_ main: String, detail: String? = nil) -> some View {
        let second = Text(detail.map { " " + $0 } ?? "").fontWeight(.regular).foregroundStyle(look.secondaryLabel)
        return Text("\(Text(main).foregroundStyle(look.label))\(second)")
            .font(.subheadline.weight(.semibold))
            .lineLimit(2)
    }
}

/// Leaf observer for `model.readingProgress` so Reader page turns never rebuild `LedgerGallerySections`.
private struct LedgerPagesFactValue: View {
    let pageCount: Int
    let model: GalleryDetailModel
    @Environment(\.look) private var look

    var body: some View {
        let pagesRead = model.readingProgress ?? 0
        let detail = pagesRead > 0 ? " · " + Figure.Pages.read(pagesRead) : ""
        let second = Text(detail).fontWeight(.regular).foregroundStyle(look.secondaryLabel)
        Text("\(Text(pageCount.formatted()).foregroundStyle(look.label))\(second)")
            .font(.subheadline.weight(.semibold))
            .lineLimit(2)
    }
}

private struct LedgerRatingFactCell: View {
    let detail: GalleryDetail
    let model: GalleryDetailModel
    let signIn: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        Button {
            if model.isLoggedIn {
                if !model.showsRatingControl { model.toggleRatingControl() }
            } else {
                signIn()
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(Figure.rating).ledgerSmallCaps().lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(model.isLoggedIn ? AnyShapeStyle(.tint) : AnyShapeStyle(look.tertiaryLabel))
                        .accessibilityHidden(true)
                }
                ratingValue
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.cardPress)
        .accessibilityHint(model.isLoggedIn ? Action.rate : L10n.Localizable.NotLoginView.Button.login)
        .popover(
            isPresented: Binding(
                get: { model.showsRatingControl },
                set: { if !$0, model.showsRatingControl { model.toggleRatingControl() } }
            )
        ) {
            GalleryRatingPopover(model: model, usesSmallCapsHeader: true)
        }
    }

    private var ratingValue: some View {
        let star = Text(Image(systemName: "star.fill")).foregroundStyle(look.rating)
        let average = Double(detail.rating).formatted(.number.precision(.fractionLength(2)))
        let count = detail.ratingCount
        let votesText = " · " + (count == 1 ? Figure.vote(count) : Figure.votes(count))
        let votes = Text(votesText).fontWeight(.regular).foregroundStyle(look.secondaryLabel)
        return Text("\(star) \(average)\(votes)")
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(look.label)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityLabel(average + votesText)
    }
}
