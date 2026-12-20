import EhCore
import EhFeatures
import EhModels
import SwiftUI
import UIKit

/// Wall's all-previews grid with pinch-to-step column density (3/5) and O(1) math scroll positioning.
struct WallPreviewsWall: View {
    let detail: GalleryDetailModel
    private let opensAt: Int?

    @State private var model: PreviewsModel
    @State private var isDense = false
    @State private var position: ScrollPosition
    @State private var scroll = WallPreviewsScroll()
    @State private var width: CGFloat = 0
    @State private var overlay = WallPreviewsOverlayState()

    @Environment(\.chrome) private var chrome
    @Environment(\.look) private var look
    @ScaledMetric(relativeTo: .caption2) private var numberHeight: CGFloat = 14

    init(detail: GalleryDetailModel) {
        self.detail = detail
        _model = State(initialValue: PreviewsModel(detail))
        let lastRead = detail.readingProgress ?? 0
        opensAt = lastRead > 1 ? lastRead : nil
        // Always start with an unpositioned `ScrollPosition` and jump in O(1) math once layout
        // settles, avoiding SwiftUI's O(N) ID scan across lazy grid items.
        _position = State(initialValue: ScrollPosition(idType: Int.self))
    }

    var body: some View {
        let layout = WallPreviewsLayout(isDense: isDense, width: width, numberHeight: numberHeight)
        let gid = model.gallery.gid
        ScrollView {
            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: WallPreviewsLayout.columnSpacing), count: layout.columns
                ),
                spacing: WallPreviewsLayout.rowSpacing
            ) {
                ForEach(1..<(model.pageCount + 1), id: \.self) { index in
                    WallPreviewGridItem(
                        index: index, gid: gid, model: model, detail: detail, numberHeight: numberHeight
                    )
                }
            }
            .padding(.horizontal, WallPreviewsLayout.margin)
            .padding(.vertical, WallPreviewsLayout.rowSpacing)
            .background {
                ScrollViewPinch { step(dense: $0 < 0) }
                WallScrollAnchor(scroll: scroll)
            }
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: PreviewLayoutMark.self, of: PreviewLayoutMark.init) { _, mark in
            scroll.mark = mark
            openAtPageLastRead(mark)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .modifier(WallPreviewsCueModifier(state: overlay))
        .background { (chrome.isSidePane ? look.surface : look.background).ignoresSafeArea() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { densityMenu }
        }
        .overlay { WallPreviewsHUDOverlay(state: overlay) }
        .previewsScreen(model, detail: detail)
    }

    private func openAtPageLastRead(_ mark: PreviewLayoutMark) {
        guard let opensAt, !scroll.hasOpened, mark.container.height > 0, mark.contentHeight > mark.container.height
        else { return }
        scroll.hasOpened = true
        guard scroll.currentOffsetY + mark.topInset < 1 else { return }
        let page = min(max(opensAt, 1), max(model.pageCount, 1))
        let layout = WallPreviewsLayout(isDense: isDense, width: mark.container.width, numberHeight: numberHeight)
        let rowHeight = layout.pitch - WallPreviewsLayout.rowSpacing
        let rowTop = WallPreviewsLayout.rowSpacing + CGFloat((page - 1) / layout.columns) * layout.pitch
        let visible = mark.container.height - mark.topInset - mark.bottomInset
        let centered = rowTop + rowHeight / 2 - mark.topInset - visible / 2
        let minOffset = -mark.topInset
        let maxOffset = max(mark.contentHeight - mark.container.height + mark.bottomInset, minOffset)
        let offset = min(max(centered, minOffset), maxOffset)
        guard offset > minOffset + 1 else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { position.scrollTo(y: offset) }
    }

    private var densityMenu: some View {
        let columns = WallPreviewsLayout(isDense: isDense, width: width, numberHeight: numberHeight).columns
        return Menu {
            Picker(selection: Binding(get: { isDense }, set: { step(dense: $0) })) {
                ForEach([false, true], id: \.self) { dense in
                    Text(L10n.Localizable.List.Density.columns(
                        WallPreviewsLayout(isDense: dense, width: width, numberHeight: numberHeight).columns
                    ))
                    .tag(dense)
                }
            } label: { EmptyView() }
                .pickerStyle(.inline)
        } label: {
            Label(L10n.Localizable.List.Density.columns(columns), systemImage: "square.grid.2x2")
        }
        .accessibilityLabel(L10n.Localizable.Gallery.Previews.columns)
        .accessibilityValue(L10n.Localizable.List.Density.columns(columns))
    }

    private func step(dense: Bool) {
        guard dense != isDense, width > 0 else { return }
        let old = WallPreviewsLayout(isDense: isDense, width: width, numberHeight: numberHeight)
        let new = WallPreviewsLayout(isDense: dense, width: width, numberHeight: numberHeight)
        let row = Int((max(scroll.currentOffsetY + scroll.mark.topInset, 0) / old.pitch).rounded())
        let anchor = min(row * old.columns, max(model.pageCount - 1, 0))
        let newRows = max((model.pageCount + new.columns - 1) / new.columns, 1)
        let newContentHeight = CGFloat(newRows) * new.pitch + WallPreviewsLayout.rowSpacing
        let minOffset = -scroll.mark.topInset
        let maxOffset = max(newContentHeight - scroll.mark.container.height + scroll.mark.bottomInset, minOffset)
        let rawOffset = CGFloat(anchor / new.columns) * new.pitch - scroll.mark.topInset
        let offset = min(max(rawOffset, minOffset), maxOffset)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isDense = dense
            position.scrollTo(y: offset)
            overlay.cue = WallPreviewsCue(scale: min(max(old.pitch / new.pitch, 0.94), 1.06), opacity: 0.55)
        }
        Task { withAnimation(.snappy(duration: 0.25)) { overlay.cue = .rest } }
        overlay.stepCount += 1
        overlay.hud = .symbol("square.grid.2x2", title: L10n.Localizable.List.Density.columns(new.columns))
    }
}

nonisolated struct WallPreviewsLayout: Equatable {
    static let margin: CGFloat = 6
    static let columnSpacing: CGFloat = 5
    static let rowSpacing: CGFloat = 8
    static let numberSpacing: CGFloat = 3

    let columns: Int
    let pitch: CGFloat

    init(isDense: Bool, width: CGFloat, numberHeight: CGFloat) {
        let columns = isDense ? max(5, Int((width / 86).rounded())) : max(3, Int((width / 134).rounded()))
        self.columns = columns
        let inner = max(width - Self.margin * 2 - Self.columnSpacing * CGFloat(columns - 1), 0)
        let thumbnail = inner / CGFloat(columns) / Tokens.Aspect.preview
        pitch = thumbnail + Self.numberSpacing + numberHeight + Self.rowSpacing
    }
}

private final class WallPreviewsScroll {
    var mark = PreviewLayoutMark()
    var hasOpened = false
    weak var scrollView: UIScrollView?

    var currentOffsetY: CGFloat {
        scrollView?.contentOffset.y ?? -mark.topInset
    }
}

/// Captures a weak reference to the enclosing `UIScrollView` so density steps read `contentOffset.y` lazily.
private struct WallScrollAnchor: UIViewRepresentable {
    let scroll: WallPreviewsScroll

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isUserInteractionEnabled = false
        view.scroll = scroll
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) { view.scroll = scroll }

    final class AnchorView: UIView {
        weak var scroll: WallPreviewsScroll?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { scroll?.scrollView = nil; return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            scroll?.scrollView = ancestor as? UIScrollView
        }
    }
}

@Observable
private final class WallPreviewsOverlayState {
    var cue = WallPreviewsCue.rest
    var hud: HUDConfiguration?
    var stepCount = 0
}

private struct WallPreviewsCueModifier: ViewModifier {
    let state: WallPreviewsOverlayState
    func body(content: Content) -> some View {
        content.scaleEffect(state.cue.scale).opacity(state.cue.opacity)
    }
}

private struct WallPreviewsHUDOverlay: View {
    @Bindable var state: WallPreviewsOverlayState

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .hud($state.hud)
            .sensoryFeedback(.selection, trigger: state.stepCount)
    }
}

nonisolated private struct WallPreviewsCue: Equatable {
    var scale: CGFloat
    var opacity: Double
    static let rest = WallPreviewsCue(scale: 1, opacity: 1)
}

private struct WallPreviewGridItem: View {
    let index: Int
    let gid: String
    let model: PreviewsModel
    let detail: GalleryDetailModel
    let numberHeight: CGFloat

    var body: some View {
        let failed = model.hasFailed(at: index)
        Button {
            model.select(index)
        } label: {
            WallPreviewCell(index: index, failed: failed, detail: detail, numberHeight: numberHeight) {
                PreviewThumbnailView(thumbnail: model.preview(at: index), failed: failed)
                    .equatable()
            }
            .readerSource(.preview(gid: gid, page: index))
        }
        .buttonStyle(.cardPress)
        .onAppear { model.thumbnailAppeared(index) }
        .onDisappear { model.thumbnailDisappeared(index) }
    }
}

private struct WallPreviewCell<Thumbnail: View>: View {
    let index: Int
    let failed: Bool
    let detail: GalleryDetailModel
    let numberHeight: CGFloat
    @ViewBuilder let thumbnail: () -> Thumbnail

    @Environment(\.look) private var look

    var body: some View {
        let isCurrent = detail.readingProgress == index
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        VStack(spacing: WallPreviewsLayout.numberSpacing) {
            thumbnail()
                .clipShape(shape)
                .overlay {
                    if isCurrent { shape.strokeBorder(.tint, lineWidth: 3) }
                }
            Text(index, format: .number)
                .font(.caption2.weight(isCurrent ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(isCurrent ? look.label : look.secondaryLabel)
                .lineLimit(1)
                .frame(height: numberHeight)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Localizable.Reader.Page.label(index))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityHint(failed ? L10n.Localizable.ErrorView.Button.retry : "")
    }
}

// MARK: - Wall Sheets & Failure Controls

struct WallSheetFailure: View {
    let error: AppError
    let retry: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: Tokens.Spacing.medium) {
            Image(systemName: error.symbol)
                .font(.largeTitle)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(look.tertiaryLabel)
                .accessibilityHidden(true)
            Text(error.alertText)
                .font(.subheadline)
                .foregroundStyle(look.secondaryLabel)
                .multilineTextAlignment(.center)
            WallRetryButton(retry: retry)
        }
        .padding(.horizontal, Tokens.Spacing.xLarge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WallRetryButton: View {
    let retry: () -> Void

    var body: some View {
        WallActionButton(title: L10n.Localizable.ErrorView.Button.retry, action: retry)
    }
}

struct WallActionButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.onTint) private var onTint

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(onTint)
                .padding(.horizontal, Tokens.Spacing.xLarge)
                .frame(minHeight: 36)
                .background(.tint, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.cardPress)
    }
}

/// Wall's tag detail sheet (preserves `SheetCloseButton` per accessibility walk contract).
struct WallTagDetailSheet: View {
    let detail: TagDetail
    let model: GalleryDetailModel

    @Environment(StackRouter.self) private var stack: StackRouter?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look
    @State private var hud: HUDConfiguration?
    @State private var searchCount = 0

    var body: some View {
        let tag = matchingTag
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Tokens.Spacing.large) {
                    header(namespace: tag?.namespace)
                    if !detail.imageURLs.isEmpty { images }
                    if let chip = tag?.chip { actions(chip) }
                    if !detail.links.isEmpty { links }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, Tokens.Spacing.xLarge)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .hud($hud)
        .onChange(of: model.operationErrorCount) { _, count in
            guard count > 0 else { return }
            hud = .error(caption: model.operationError?.alertText)
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: searchCount)
        .sensoryFeedback(trigger: model.feedback) { _, feedback in
            feedback.map { $0.isSuccess ? .success : .error }
        }
    }

    private var matchingTag: (chip: DetailTagChip, namespace: TagNamespace?)? {
        for row in model.tagRows {
            if let chip = row.chips.first(where: { $0.detail == detail }) { return (chip, row.tag.namespace) }
        }
        return nil
    }

    private func header(namespace: TagNamespace?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let namespace {
                HStack(spacing: 6) {
                    Circle().fill(namespace.markColor).frame(width: 7, height: 7)
                    Text(namespace.localizedName).lookSectionHeader()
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
    }

    private var images: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Tokens.Spacing.small) {
                ForEach(detail.imageURLs, id: \.self) { url in
                    RemoteImage(url: url, width: 110, height: 110 / Tokens.Aspect.preview, cornerRadius: 6)
                }
            }
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .frame(height: 110 / Tokens.Aspect.preview)
        .padding(.horizontal, -20)
    }

    private func actions(_ chip: DetailTagChip) -> some View {
        FlowLayout(spacing: Tokens.Spacing.small) {
            pill(L10n.Localizable.SearchView.Title.search, systemImage: "magnifyingglass") {
                searchCount += 1
                dismiss()
                stack?.push(.search(keyword: chip.searchKeyword))
            }
            if model.isLoggedIn {
                ForEach(chip.votes) { vote in
                    pill(vote.title, systemImage: vote.systemImage) { model.voteTag(chip, vote: vote.id) }
                }
            }
        }
    }

    private func pill(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(look.label)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 38)
                .background(look.fill2, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.cardPress)
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.small) {
            Text(L10n.Localizable.TagDetailView.Section.Title.links).lookSectionHeader()
            ForEach(detail.links, id: \.self) { url in
                Link(destination: url) {
                    Label(url.absoluteString, systemImage: "link")
                        .font(.footnote)
                        .foregroundStyle(look.label)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
        }
    }
}
