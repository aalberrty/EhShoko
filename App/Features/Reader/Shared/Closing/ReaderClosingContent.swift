import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

// MARK: - ReaderClosingColumn & Titles

struct ReaderClosingColumn: View {
    let gallery: Gallery
    let pageCount: Int
    let detail: GalleryDetailModel?
    let prefersJapaneseTitle: Bool
    let leave: ((ReaderExit) -> Void)?
    var onHUD: ((HUDConfiguration) -> Void)?

    @Environment(\.look) private var look
    @State private var titles: ReaderClosingTitles?

    static let maximumWidth: CGFloat = 420

    var body: some View {
        let source = detail?.detail?.title(prefersJapanese: prefersJapaneseTitle) ?? gallery.title
        let shown = titles ?? .unparsed(source)
        let kicker = pageCount == 1
            ? L10n.Localizable.Reader.Closing.Kicker.one(1)
            : L10n.Localizable.Reader.Closing.kicker(pageCount)
        VStack(spacing: 0) {
            CoverImage(
                url: gallery.coverURL ?? detail?.detail?.coverURL, size: CGSize(width: 84, height: 120), cornerRadius: 9
            )
            Text(kicker)
                .font(.caption2.bold())
                .tracking(0.9)
                .textCase(.uppercase)
                .foregroundStyle(look.secondaryLabel)
                .padding(.top, 16)
            ZStack {
                Text(verbatim: "\n").hidden()
                Text(shown.title)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .font(.title2.bold())
            .lookTitleDesign()
            .foregroundStyle(look.label)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 4)
            Text(shown.credit ?? " ")
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(1)
                .accessibilityHidden(shown.credit == nil)
                .padding(.top, 4)
            ReaderClosingRating(detail: detail, signIn: leave.map { leave in { leave(.signIn) } })
                .padding(.top, 22)
            ReaderClosingTiles(detail: detail, leave: leave, onHUD: onHUD)
                .padding(.top, 22)
            if let moreBy = shown.moreBy {
                Button { leave?(.search(keyword: moreBy.keyword)) } label: {
                    HStack(spacing: 3) {
                        Text(L10n.Localizable.Reader.Closing.more(moreBy.name)).lineLimit(1)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.tint)
                    .padding(.vertical, 4)
                    .contentShape(.rect)
                }
                .buttonStyle(.cardPress)
                .padding(.top, 18)
            }
        }
        .padding(.vertical, 16)
        .frame(maxWidth: Self.maximumWidth)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .task(id: source) {
            guard titles?.source != source else { return }
            titles = await ReaderClosingTitles.make(title: source, gallery: gallery)
        }
    }
}

nonisolated struct ReaderClosingTitles: Equatable, Sendable {
    let source: String
    let title: String
    let credit: String?
    let moreBy: Search?

    struct Search: Equatable, Sendable {
        let name: String
        let keyword: String
    }

    static func unparsed(_ title: String) -> ReaderClosingTitles {
        ReaderClosingTitles(source: title, title: title, credit: nil, moreBy: nil)
    }

    @concurrent
    static func make(title: String, gallery: Gallery) async -> ReaderClosingTitles {
        var titled = gallery
        titled.title = title
        let entry = GalleryEntry(gallery: titled)
        let search = GalleryCreditSearch.targets(for: entry).first
        return ReaderClosingTitles(
            source: title, title: entry.title.core, credit: entry.credit,
            moreBy: search.map { Search(name: $0.name, keyword: $0.keyword) }
        )
    }
}

// MARK: - ReaderClosingRating & Sideways-Pan Stars

struct ReaderClosingRating: View {
    let detail: GalleryDetailModel?
    let signIn: (() -> Void)?

    @Environment(\.look) private var look
    @State private var retries = 0

    var body: some View {
        let state = ReaderClosingRatingState(detail: detail)
        VStack(spacing: 8) {
            ReaderClosingStars(
                halfStars: detail?.userRating ?? 0, mode: state.starsMode,
                commit: { detail?.rate($0) }, signIn: signIn
            )
            line(state)
                .font(.footnote)
                .foregroundStyle(look.secondaryLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    @ViewBuilder
    private func line(_ state: ReaderClosingRatingState) -> some View {
        switch state {
        case .placeholder:
            Text(L10n.Localizable.Reader.Closing.Rating.none("0.00", 100))
                .redacted(reason: .placeholder)
                .accessibilityHidden(true)
        case .signedOut:
            Text(L10n.Localizable.Reader.Closing.signin)
        case .failed:
            Button {
                retries += 1
                detail?.refetch()
            } label: {
                let retry = Text(L10n.Localizable.ErrorView.Button.retry).foregroundStyle(.tint)
                Text("\(L10n.Localizable.Reader.Closing.failed) · \(retry)")
                    .padding(.horizontal, Tokens.Spacing.medium)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.cardPress)
            .sensoryFeedback(.impact(weight: .light), trigger: retries)
        case .rated(let average, let count):
            Text(L10n.Localizable.Reader.Closing.Rating.yours(Self.averageText(average), count))
        case .unrated(let average, let count):
            Text(L10n.Localizable.Reader.Closing.Rating.none(Self.averageText(average), count))
        }
    }

    private static func averageText(_ average: Float) -> String {
        Double(average).formatted(.number.precision(.fractionLength(2)))
    }
}

struct ReaderClosingStars: View {
    let halfStars: Int
    let mode: ReaderClosingRatingState.StarsMode
    let commit: (Int) -> Void
    let signIn: (() -> Void)?

    @Environment(\.look) private var look
    @State private var dragged: Int?
    @State private var commits = 0

    private static let starWidth: CGFloat = 44
    private static let starSize: CGFloat = 38

    var body: some View {
        let shown = Double(dragged ?? halfStars) / 2
        HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { index in
                let symbol = RatingStars.symbolName(forStar: index, rating: shown)
                Image(systemName: symbol == "star" ? "star.fill" : symbol)
                    .font(.system(size: Self.starSize * 0.82))
                    .foregroundStyle(symbol == "star" ? look.tertiaryLabel : look.rating)
                    .frame(width: Self.starWidth, height: Self.starWidth)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: Self.starWidth * 5, height: Self.starWidth)
        .opacity(mode == .rates ? 1 : 0.4)
        .contentShape(.rect)
        .allowsHitTesting(mode != .inactive)
        .onTapGesture(coordinateSpace: .local) { point in
            switch mode {
            case .rates: finish(value(at: point.x))
            case .signsIn: signIn?()
            case .inactive: break
            }
        }
        .gesture(ReaderClosingSidewaysPan(
            isEnabled: mode == .rates,
            onChanged: { dragged = value(at: $0) },
            onEnded: { x in if let x { finish(value(at: x)) } else { dragged = nil } }
        ))
        .symbolEffect(.bounce, value: commits)
        .sensoryFeedback(.selection, trigger: dragged) { old, new in new != nil && old != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: commits)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.DetailView.ActionSection.Button.giveARating)
        .accessibilityValue(RatingStars.accessibilityValue(for: Double(halfStars) / 2))
        .accessibilityAdjustableAction { direction in
            guard mode == .rates else { return }
            switch direction {
            case .increment: finish(min(halfStars + 1, 10))
            case .decrement: finish(max(halfStars - 1, 1))
            @unknown default: break
            }
        }
    }

    private func value(at x: CGFloat) -> Int {
        min(max(Int((x / Self.starWidth * 2).rounded(.down)) + 1, 1), 10)
    }

    private func finish(_ value: Int) {
        dragged = nil
        commits += 1
        commit(value)
    }
}

private struct ReaderClosingSidewaysPan: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onChanged: (CGFloat) -> Void
    let onEnded: (CGFloat?) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { pan.isEnabled = isEnabled }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let x = context.converter.localLocation.x
        switch pan.state {
        case .began, .changed: onChanged(x)
        case .ended: onEnded(x)
        case .cancelled, .failed: onEnded(nil)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}

// MARK: - ReaderClosingTiles

struct ReaderClosingTiles: View {
    let detail: GalleryDetailModel?
    let leave: ((ReaderExit) -> Void)?
    var onHUD: ((HUDConfiguration) -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            ReaderClosingFavoriteTile(detail: detail, signIn: { leave?(.signIn) }, onHUD: onHUD)
            Button { leave?(.comments) } label: {
                ReaderClosingTile(title: commentsTitle, systemImage: "bubble.left")
            }
            Button { leave?(.gallery) } label: {
                ReaderClosingTile(title: L10n.Localizable.Reader.Closing.gallery, systemImage: "doc.text")
            }
        }
        .buttonStyle(.cardPress)
    }

    private var commentsTitle: String {
        guard let detail, detail.detail != nil, !detail.comments.isEmpty else {
            return L10n.Localizable.CommentsView.Title.comments
        }
        return L10n.Localizable.Reader.Closing.comments(detail.comments.count)
    }
}

private struct ReaderClosingFavoriteTile: View {
    let detail: GalleryDetailModel?
    let signIn: () -> Void
    var onHUD: ((HUDConfiguration) -> Void)?

    @Environment(UserStore.self) private var userStore
    @State private var pendingTarget: Bool?
    @State private var taps = 0

    var body: some View {
        if let detail, detail.detail != nil, detail.isLoggedIn {
            let isFavorited = detail.isFavorited
            let shownFavorited = pendingTarget ?? isFavorited
            Menu {
                ForEach(Array(FavoriteReport.folders), id: \.self) { folder in
                    Button(userStore.favoriteFolderName(folder)) {
                        taps += 1
                        pendingTarget = true
                        detail.favorite(category: folder)
                    }
                }
                if isFavorited {
                    Section {
                        Button(
                            L10n.Localizable.List.Action.unfavorite, systemImage: "heart.slash", role: .destructive
                        ) {
                            taps += 1
                            pendingTarget = false
                            detail.unfavorite()
                        }
                    }
                }
            } label: {
                tile(isFavorited: shownFavorited, isLoading: pendingTarget != nil)
            } primaryAction: {
                taps += 1
                if isFavorited {
                    pendingTarget = false
                    detail.unfavorite()
                } else {
                    pendingTarget = true
                    detail.quickFavorite()
                }
            }
            .menuStyle(.button)
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
            .onChange(of: detail.feedback) { _, feedback in
                guard let feedback, let target = pendingTarget else { return }
                if feedback.isSuccess {
                    if !target {
                        onHUD?(.symbol("heart.slash", title: L10n.Localizable.List.Favorited.Removed.hud))
                    }
                    if detail.isFavorited == target { pendingTarget = nil }
                } else {
                    pendingTarget = nil
                    onHUD?(.error(caption: L10n.Localizable.List.Favorited.Failed.hud))
                }
            }
            .onChange(of: detail.isFavorited) { _, _ in
                if pendingTarget != nil { pendingTarget = nil }
            }
            .onChange(of: detail.loadingState) { _, state in
                if !state.isLoading, pendingTarget != nil { pendingTarget = nil }
            }
        } else if let detail, !detail.isLoggedIn {
            Button(action: signIn) { tile(isFavorited: false).opacity(0.4) }
        } else {
            Button {} label: { tile(isFavorited: false).opacity(0.4) }.disabled(true)
        }
    }

    private func tile(isFavorited: Bool, isLoading: Bool = false) -> some View {
        ReaderClosingTile(
            title: isFavorited ? L10n.Localizable.Reader.Closing.favorited : L10n.Localizable.List.Action.favorite,
            systemImage: isFavorited ? "heart.fill" : "heart",
            tint: isFavorited ? .red : nil,
            isLoading: isLoading
        )
    }
}

struct ReaderClosingTile: View {
    let title: String
    let systemImage: String
    var tint: Color?
    var isLoading = false
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if isLoading {
                    ProgressView().controlSize(.small).tint(tint ?? look.label)
                } else {
                    Image(systemName: systemImage).font(.title3)
                }
            }
            .frame(height: 24)
            Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(tint ?? look.label)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity)
        .frame(height: 66)
        .background(look.raised, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect(cornerRadius: 18, style: .continuous))
    }
}
