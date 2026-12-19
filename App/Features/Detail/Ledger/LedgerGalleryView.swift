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

    @State private var hud: HUDConfiguration?
    @State private var copyCount = 0
    @State private var searchCount = 0

    fileprivate static let factsID = "facts"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    LedgerGalleryHeader(model: model, search: search, copy: copy)
                        .padding(.top, 6)
                    LedgerGallerySections(model: model, searchUploader: searchUploader)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 28)
            }
            .toolbar { toolbar(rate: { rate(proxy) }) }
            .galleryDock(.ledger(rate: { rate(proxy) }), model: model, signIn: signIn)
        }
        .background { look.background.ignoresSafeArea() }
        .navigationBarTitleDisplayMode(.inline)
        .hud($hud)
        .galleryFavoriteHUD(model, hud: $hud)
        .sensoryFeedback(.success, trigger: copyCount)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: searchCount)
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
        proxy.scrollTo(Self.factsID, anchor: .top)
        model.toggleRatingControl()
    }

    private func search(_ keyword: String) {
        searchCount += 1
        stack?.push(.search(keyword: keyword))
    }

    private func searchUploader(_ uploader: String) {
        search(DetailSearchKeyword.uploader(uploader))
    }

    private func copy(_ text: String) {
        clipboard.copyText(text)
        copyCount += 1
        hud = .copiedToClipboard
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
        Button(Action.archive, systemImage: "doc.zipper") { model.showArchives() }
            .disabled(!model.canOpenArchives)
        Button(model.torrentsTitle, systemImage: "leaf") { model.showTorrents() }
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
    let searchUploader: (String) -> Void

    var body: some View {
        if model.detail == nil, let error = model.loadingState.failed {
            ErrorStateView(error: error, retry: error.isRetryable ? { model.refetch() } : nil)
                .statusActionForm(.filled)
                .frame(maxWidth: .infinity)
                .padding(.top, 48)
        } else {
            if model.detail != nil, let error = model.loadingState.failed {
                LedgerGalleryBanner(error: error) { model.refetch() }
                    .padding(.top, 16)
            }
            LedgerGalleryFacts(
                values: LedgerGalleryFacts.Values(
                    detail: model.detail, readingProgress: model.readingProgress, tags: model.tagRows.map(\.tag)
                ),
                rating: rating, searchUploader: searchUploader
            )
            .equatable()
            .id(LedgerGalleryView.factsID)
            .padding(.top, 18)
            LedgerGalleryTags(model: model)
                .padding(.top, 22)
            LedgerGalleryPreviews(model: model)
                .padding(.top, 22)
        }
    }

    private var rating: LedgerGalleryFacts.Rating? {
        guard model.isLoggedIn else { return nil }
        return LedgerGalleryFacts.Rating(
            isPresented: model.showsRatingControl, halfStars: model.userRating,
            present: { if !model.showsRatingControl { model.toggleRatingControl() } },
            dismiss: { if model.showsRatingControl { model.toggleRatingControl() } },
            commit: { model.rate($0) }
        )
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
        CoverImage(url: url, size: Self.coverSize, cornerRadius: 7)
            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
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

private struct LedgerGalleryBanner: View {
    let error: AppError
    let retry: () -> Void

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Image(systemName: error == .networkingFailed ? "wifi.exclamationmark" : "exclamationmark.triangle")
                .foregroundStyle(look.secondaryLabel)
                .accessibilityHidden(true)
            Text(error == .networkingFailed ? L10n.Localizable.Gallery.offline : error.alertText)
                .font(.footnote)
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if error.isRetryable {
                Button(action: retry) {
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
        .background(look.surface, in: .rect(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - LedgerGalleryFacts & Previews Strip

struct LedgerGalleryFacts: View, Equatable {
    struct Values: Equatable {
        let detail: GalleryDetail
        let pagesRead: Int
        let isTranslated: Bool
        let parodies: [String]

        @MainActor
        init?(detail: GalleryDetail?, readingProgress: Int?, tags: [GalleryTag]) {
            guard let detail else { return nil }
            self.detail = detail
            pagesRead = readingProgress ?? 0
            isTranslated = tags.sayTranslated
            parodies = tags.first { $0.namespace == .parody }?.contents.map(\.firstLetterCapitalizedText) ?? []
        }
    }

    struct Rating {
        var isPresented: Bool
        var halfStars: Int
        let present: () -> Void
        let dismiss: () -> Void
        let commit: (Int) -> Void
    }

    let values: Values?
    let rating: Rating?
    let searchUploader: (String) -> Void

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.values == rhs.values && lhs.rating?.isPresented == rhs.rating?.isPresented
            && lhs.rating?.halfStars == rhs.rating?.halfStars
    }

    static func size(of detail: GalleryDetail) -> String {
        Double(detail.sizeCount).formatted(.number.precision(.fractionLength(0...2))) + " " + detail.sizeType
    }

    var body: some View {
        LedgerRuledTable(items: Fact.allCases, columns: typeSize.isAccessibilitySize ? 1 : 2) { cell($0) }
    }

    private enum Fact: Int, CaseIterable, Identifiable {
        case rating, favorited, pages, size, language, posted, uploader, parody
    }

    @ViewBuilder
    private func cell(_ fact: Fact) -> some View {
        if let values {
            switch fact {
            case .rating:
                let item = LedgerLabelledCell(label: Figure.rating) { ratingValue(values.detail) }
                if let rating {
                    Button(action: rating.present) { item.contentShape(.rect) }
                        .buttonStyle(.plain)
                        .accessibilityHint(Action.rate)
                        .popover(
                            isPresented: Binding(
                                get: { rating.isPresented },
                                set: { if !$0 { rating.dismiss() } }
                            )
                        ) {
                            LedgerRatingPopover(halfStars: rating.halfStars, commit: rating.commit)
                        }
                } else { item }
            case .uploader:
                let uploader = values.detail.uploader
                Button { searchUploader(uploader) } label: {
                    LedgerLabelledCell(label: Figure.uploader) { value(uploader) }.contentShape(.rect)
                }
                .buttonStyle(.plain)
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
            value(detail.favoritedCount.formatted(), detail: detail.favoritedCount == 1 ? Figure.person : Figure.people)
        case .pages:
            value(
                detail.pageCount.formatted(),
                detail: values.pagesRead > 0 ? "· " + Figure.Pages.read(values.pagesRead) : nil
            )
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

    private func ratingValue(_ detail: GalleryDetail) -> some View {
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

    private func value(_ main: String, detail: String? = nil) -> some View {
        let second = Text(detail.map { " " + $0 } ?? "").fontWeight(.regular).foregroundStyle(look.secondaryLabel)
        return Text("\(Text(main).foregroundStyle(look.label))\(second)")
            .font(.subheadline.weight(.semibold))
            .lineLimit(2)
    }
}

private struct LedgerRatingPopover: View {
    let commit: (Int) -> Void
    @State private var halfStars: Int
    @Environment(\.look) private var look

    init(halfStars: Int, commit: @escaping (Int) -> Void) {
        _halfStars = State(initialValue: halfStars)
        self.commit = commit
    }

    var body: some View {
        VStack(spacing: 10) {
            Text(Action.rate).ledgerSmallCaps()
            RatingControl(rating: $halfStars, onCommit: commit)
                .font(.title)
                .foregroundStyle(look.rating)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .presentationCompactAdaptation(.popover)
    }
}
