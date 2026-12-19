import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

// MARK: - WallGalleryView

/// Wall's gallery card: cover on a cached static gradient texture, and a rounded panel scrolling over it.
struct WallGalleryView: View {
    let model: GalleryDetailModel

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(AppRouter.self) private var appRouter: AppRouter?
    @Environment(\.chrome) private var chrome
    @Environment(\.look) private var look
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Dependency(\.clipboardClient) private var clipboard

    @State private var coverage = WallCoverCoverage()
    @State private var hud: HUDConfiguration?
    @State private var searchCount = 0
    @State private var copyCount = 0

    var body: some View {
        let metrics = WallGalleryMetrics(isPane: chrome.isSidePane, isShort: verticalSizeClass == .compact)
        let coverURL = model.gallery.coverURL ?? model.detail?.coverURL
        ZStack(alignment: .top) {
            WallGalleryBackdropLayer(coverURL: coverURL, height: metrics.backdropHeight, ground: metrics.ground(look))
            WallGalleryCoverLayer(url: coverURL, size: metrics.coverSize, coverage: coverage)
                .offset(y: -metrics.coverLift)
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear
                        .frame(height: metrics.panelInset)
                        .accessibilityHidden(true)
                    WallGalleryPanel(model: model, metrics: metrics, actions: actions)
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top >= metrics.panelInset + metrics.coverLift
            } action: { _, isCovered in
                withAnimation(.easeOut(duration: 0.15)) { coverage.isCovered = isCovered }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .modifier(WallGalleryClose(isShown: !chrome.isSidePane && !chrome.isSheet))
        .toolbar {
            if let url = model.gallery.galleryURL {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: url) {
                        Label(L10n.Localizable.DetailView.ToolbarItem.Button.share, systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
        .galleryDock(.wall(search: search), model: model, signIn: signIn)
        .hud($hud)
        .galleryFavoriteHUD(model, hud: $hud)
        .sensoryFeedback(.success, trigger: copyCount)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: searchCount)
    }

    private var actions: WallGalleryPanelActions {
        WallGalleryPanelActions(signIn: signIn, search: search, copy: copy)
    }

    private func signIn() { appRouter?.presentSignIn() }

    private func search(_ keyword: String) {
        searchCount += 1
        stack?.push(.search(keyword: keyword))
    }

    private func copy(_ text: String) {
        clipboard.copyText(text)
        copyCount += 1
        hud = .copiedToClipboard
    }
}

struct WallGalleryPanelActions {
    let signIn: () -> Void
    let search: (String) -> Void
    let copy: (String) -> Void
}

private struct WallGalleryClose: ViewModifier {
    let isShown: Bool
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(isShown)
            .toolbar {
                if isShown {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { Image(systemName: "chevron.down") }
                            .accessibilityLabel(L10n.Localizable.Common.close)
                    }
                }
            }
    }
}

// MARK: - WallGalleryPanel & Single-Text WallGalleryFacts

struct WallGalleryPanel: View {
    let model: GalleryDetailModel
    let metrics: WallGalleryMetrics
    let actions: WallGalleryPanelActions

    @Environment(SettingsStore.self) private var settings
    @Environment(\.look) private var look

    var body: some View {
        let title = model.titles.shown(prefersJapanese: settings.displaysJapaneseTitle)
        VStack(alignment: .leading, spacing: 0) {
            if metrics.showsGrabber {
                Capsule()
                    .fill(look.tertiaryLabel)
                    .frame(width: 36, height: 5)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 7)
                    .padding(.bottom, 12)
                    .accessibilityHidden(true)
            }
            WallGalleryHeading(model: model, metrics: metrics, title: title, actions: actions)
            WallGallerySections(model: model, metrics: metrics, otherTitle: title.other, actions: actions)
        }
        .padding(.horizontal, metrics.margin)
        .padding(.top, metrics.showsGrabber ? 0 : 16)
        .padding(.bottom, 28)
        .frame(maxWidth: WallGalleryMetrics.readableWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .background(
            metrics.ground(look),
            in: UnevenRoundedRectangle(
                topLeadingRadius: metrics.panelCorner, topTrailingRadius: metrics.panelCorner, style: .continuous
            )
        )
    }
}

private struct WallGalleryHeading: View {
    let model: GalleryDetailModel
    let metrics: WallGalleryMetrics
    let title: ShownGalleryTitle
    let actions: WallGalleryPanelActions

    @Environment(\.look) private var look
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.parsed.core)
                .font(metrics.titleFont)
                .lookTitleDesign()
                .foregroundStyle(look.label)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .contextMenu {
                    Button(title.full, systemImage: "doc.on.doc") { actions.copy(title.full) }
                    if let other = title.other {
                        Button(other, systemImage: "doc.on.doc") { actions.copy(other) }
                    }
                }
            if let credit = title.parsed.dottedCredit {
                GalleryCredit(model: model, title: title, search: actions.search) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(credit)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(look.label)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(look.tertiaryLabel)
                            .accessibilityHidden(true)
                    }
                    .hitAreaOutset()
                }
                .hitAreaOutsetReturned()
            }
            WallGalleryFacts(
                facts: WallGalleryFacts.Values(
                    category: model.detail?.category ?? model.gallery.category,
                    rating: Double(model.detail?.rating ?? model.gallery.rating),
                    ratingCount: model.detail?.ratingCount,
                    pageCount: model.pageCount,
                    language: (model.detail?.language ?? model.gallery.language).flatMap { language in
                        language == .invalid || language == .other ? nil : language.localizedName
                    },
                    size: model.detail.map { detail in
                        detail.sizeCount.formatted(.number.precision(.fractionLength(0...1)))
                            + "\u{a0}" + detail.sizeType
                    }
                )
            )
            .equatable()
        }
    }
}

/// Single-`Text` metadata summary replacing 9-subview `FlowLayout`.
private struct WallGalleryFacts: View, Equatable {
    nonisolated struct Values: Equatable {
        let category: EhModels.Category
        let rating: Double
        let ratingCount: Int?
        let pageCount: Int
        let language: String?
        let size: String?
    }

    let facts: Values

    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .footnote) private var dot: CGFloat = 7

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.facts == rhs.facts }

    var body: some View {
        lineText
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(look.secondaryLabel)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenSummary)
    }

    private var lineText: Text {
        let sep = Text(verbatim: "  ·  ").foregroundStyle(look.secondaryLabel)
        var text = Text(Image(systemName: "app.fill"))
            .font(.system(size: dot))
            .foregroundStyle(facts.category.markColor)
            + Text(verbatim: "\u{a0}")
            + Text(facts.category.localizedName)
                .fontWeight(.semibold)
                .foregroundStyle(facts.category.markColor)
        if facts.rating > 0 {
            let formatted = facts.rating.formatted(.number.precision(.fractionLength(2)))
            var ratingRun = Text(Image(systemName: "star.fill"))
                .font(.caption2)
                .foregroundStyle(look.label)
                + Text(verbatim: "\u{a0}\(formatted)")
                    .fontWeight(.semibold)
                    .foregroundStyle(look.label)
            if let count = facts.ratingCount {
                ratingRun = ratingRun + Text(verbatim: " (\(count.formatted()))")
            }
            text = text + sep + ratingRun
        }
        if facts.pageCount > 0 {
            text = text + sep + Text(L10n.Localizable.List.pages(facts.pageCount))
        }
        if let language = facts.language {
            text = text + sep + Text(language)
        }
        if let size = facts.size {
            text = text + sep + Text(size)
        }
        return text
    }

    private var spokenSummary: String {
        var parts = [facts.category.localizedName]
        if facts.rating > 0 {
            let score = facts.rating.formatted(.number.precision(.fractionLength(2)))
            let ratingPart: String = if let count = facts.ratingCount {
                score + ", " + Self.votes(count)
            } else {
                score
            }
            parts.append(L10n.Localizable.Gallery.Figure.rating + ", " + ratingPart)
        }
        if facts.pageCount > 0 { parts.append(L10n.Localizable.List.pages(facts.pageCount)) }
        if let language = facts.language { parts.append(language) }
        if let size = facts.size { parts.append(size) }
        return parts.joined(separator: ", ")
    }

    private static func votes(_ count: Int) -> String {
        count == 1 ? L10n.Localizable.Gallery.Figure.vote(count) : L10n.Localizable.Gallery.Figure.votes(count)
    }
}
