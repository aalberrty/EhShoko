import EhFeatures
import EhModels
import SwiftUI

// MARK: - Chrome, Top Bar & Density Hint

struct WallListChrome: ViewModifier {
    let input: ListDesignInput
    let density: WallDensity
    let ownFolder: Int?
    let setDensity: (WallDensity) -> Void

    func body(content: Content) -> some View {
        content
            .listFindBar(input)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ListMoreMenu(controls: input.controls.menu, perform: input.perform) {
                        Picker(
                            L10n.Localizable.EhSettingView.Section.Title.coverScaling,
                            selection: Binding(get: { density }, set: { setDensity($0) })
                        ) {
                            ForEach(WallDensity.allCases, id: \.self) { item in
                                Label(item.title, systemImage: item.systemImage).tag(item)
                            }
                        }
                        .pickerStyle(.inline)
                    }
                }
            }
            .modifier(WallListTitle(context: input.context, ownFolder: ownFolder))
    }
}

private struct WallListTitle: ViewModifier {
    let context: ListContext
    let ownFolder: Int?
    @Environment(\.titleSharesRowWithTabBar) private var sharesRow
    @Environment(\.look) private var look

    func body(content: Content) -> some View {
        if !context.showsTitle {
            content
        } else {
            content
                .navigationTitle(context.title)
                .toolbarTitleDisplayMode(.inline)
                .listFolderTitleMenu(ownFolder)
                .toolbar {
                    if sharesRow {
                        ToolbarItem(placement: .principal) {
                            Text(context.title)
                                .font(.headline)
                                .foregroundStyle(look.label)
                                .lineLimit(1)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
        }
    }
}

struct WallListTop: View {
    let input: ListDesignInput
    let primary: ListPrimaryControl?
    @Environment(\.look) private var look

    var body: some View {
        let menu = input.controls.menu
        let feed = input.feed
        let isOffline = feed.phase == .content && feed.staleError?.isNetworkError == true
        VStack(alignment: .leading, spacing: 0) {
            if menu.period != nil || menu.page != nil || primary != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let period = menu.period { pickerMenu(period) { input.perform(.period($0)) } }
                        if let page = menu.page { pageMenu(page) }
                        switch primary {
                        case .filter(let summary):
                            let icon = "line.3.horizontal.decrease" + (summary.isDefault ? "" : ".circle.fill")
                            Button { input.perform(.filters) } label: {
                                pill {
                                    Image(systemName: icon)
                                    Text(summary.shortText)
                                }
                            }
                            .buttonStyle(.cardPress)
                            .accessibilityLabel(L10n.Localizable.FiltersView.Title.filters)
                            .accessibilityValue(summary.isDefault ? "" : summary.shortText)
                        case .sort(let picker):
                            pickerMenu(picker) { input.perform(.sort($0)) }
                        case nil:
                            EmptyView()
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                }
                .padding(.bottom, 8)
            }
            if isOffline {
                ListOfflineBanner(form: .card) { feed.retry() }.padding(.bottom, 10)
            }
        }
        .padding(.top, input.context.heading == .header ? 0 : WallGridLayout.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(@ViewBuilder label: () -> some View) -> some View {
        HStack(spacing: 5) { label() }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(look.label)
            .padding(.horizontal, 13)
            .frame(minHeight: 34)
            .background(look.fill3, in: .capsule)
            .contentShape(.capsule)
    }

    private func pickerMenu(_ picker: ListMenuPicker, choose: @escaping (Int) -> Void) -> some View {
        Menu { ListPickerToggles(picker: picker, choose: choose) } label: {
            pill {
                Text(picker.selectedTitle ?? picker.title)
                Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(look.secondaryLabel)
            }
        }
        .buttonStyle(.cardPress)
        .accessibilityLabel(picker.title)
    }

    private func pageMenu(_ page: ListMenuPage) -> some View {
        Menu { ListPageEntries(page: page, perform: input.perform) } label: {
            pill {
                Text(L10n.Localizable.List.Page.divider(page.current)).monospacedDigit()
                Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(look.secondaryLabel)
            }
        }
        .buttonStyle(.cardPress)
        .accessibilityLabel(L10n.Localizable.List.Page.menu(page.title, page.current, page.maximum))
    }
}

extension WallDensity {
    var title: String {
        switch self {
        case .large: L10n.Localizable.List.Density.large
        case .medium: L10n.Localizable.List.Density.medium
        case .small: L10n.Localizable.List.Density.small
        }
    }

    var systemImage: String {
        switch self {
        case .large: "square.grid.2x2"
        case .medium: "square.grid.3x3"
        case .small: "square.grid.4x3.fill"
        }
    }

    func stepped(_ direction: Int) -> WallDensity? {
        switch (self, direction.signum()) {
        case (.small, 1): .medium
        case (.medium, 1): .large
        case (.large, -1): .medium
        case (.medium, -1): .small
        default: nil
        }
    }
}

struct WallDensityHint: Equatable {
    let density: WallDensity
    let columns: Int
    let others: [Int]
    let serial: Int

    init(density: WallDensity, columns: [WallDensity: Int], serial: Int) {
        self.density = density
        self.columns = columns[density] ?? 0
        let others = WallDensity.allCases.filter { $0 != density }.compactMap { columns[$0] }.sorted()
        self.others = Set(others + [self.columns]).count == 3 ? others : []
        self.serial = serial
    }

    var title: String { others.isEmpty ? density.title : L10n.Localizable.List.Density.columns(columns) }
    var detail: String? { others.count == 2 ? L10n.Localizable.List.Density.hint(others[0], others[1]) : nil }
    var announcement: String { [title, detail].compactMap(\.self).joined(separator: ", ") }
}

/// Isolated `@Observable` toast box observed only by `WallDensityHintView` so auto-clearing
/// the 1.5s density hint never re-evaluates `WallListView.body`.
@Observable
final class WallDensityHintBox {
    private(set) var hint: WallDensityHint?
    @ObservationIgnored private var serial = 0
    @ObservationIgnored private var clearTask: Task<Void, Never>?

    func show(density: WallDensity, columns: [WallDensity: Int]) -> WallDensityHint {
        serial += 1
        let next = WallDensityHint(density: density, columns: columns, serial: serial)
        hint = next
        clearTask?.cancel()
        clearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1_500))
            guard !Task.isCancelled else { return }
            self?.hint = nil
        }
        return next
    }

    func clear() {
        clearTask?.cancel()
        clearTask = nil
        hint = nil
    }
}

struct WallDensityHintView: View {
    let box: WallDensityHintBox
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let hint = box.hint
        ZStack {
            if let hint {
                HStack(spacing: 7) {
                    Image(systemName: hint.density.systemImage).foregroundStyle(look.secondaryLabel)
                    Text(hint.title).fontWeight(.semibold).foregroundStyle(look.label)
                    if let detail = hint.detail {
                        Text(verbatim: "· " + detail).foregroundStyle(look.secondaryLabel)
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
                .padding(.leading, 12)
                .padding(.trailing, 15)
                .frame(minHeight: 38)
                .glassSurface(in: .capsule)
                .padding(.top, 8)
                .padding(.horizontal, 16)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9, anchor: .top)))
                .accessibilityHidden(true)
            }
        }
        .animation(.snappy(duration: 0.25), value: hint != nil)
        .allowsHitTesting(false)
    }
}

extension View {
    func spokenOnlyOnScreen() -> some View { modifier(SpokenOnlyOnScreen()) }
}

private struct SpokenOnlyOnScreen: ViewModifier {
    @State private var isOnScreen = false

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(!isOnScreen)
            .onScrollVisibilityChange(threshold: 0.01) { isOnScreen = $0 }
    }
}

struct WallDensityCue: Equatable {
    var scale: CGFloat = 1
    var opacity: Double = 1
    static let rest = WallDensityCue()

    init(from old: WallGridLayout, to new: WallGridLayout, moves: Bool) {
        scale = moves ? min(max(old.pitch / new.pitch, 0.94), 1.06) : 1
        opacity = 0.55
    }

    private init() {}
}

struct WallListState: View {
    let input: ListDesignInput
    @Environment(StackRouter.self) private var stack

    var body: some View {
        let openHistory: (() -> Void)? = input.context.kind == .place(.history)
            ? nil : { [stack] in stack.push(.galleryList(.history)) }
        ListPhaseState(input: input, openHistory: openHistory)
    }
}

// MARK: - Scroll Tracker & Quantized Geometry Sample

nonisolated struct WallScrollSample: Equatable {
    let bucket: Int
    let topInset: Int
    let height: Int
    let end: ListEndWatch.Sample
    let atTarget: Bool
    let place: WallListTracker.Place

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.bucket == rhs.bucket
            && lhs.topInset == rhs.topInset
            && lhs.height == rhs.height
            && lhs.end == rhs.end
            && lhs.atTarget == rhs.atTarget
    }
}

struct WallArrangement: Hashable {
    let density: WallDensity
    let columns: Int

    init(_ layout: WallGridLayout) {
        density = layout.density
        columns = layout.columns
    }
}

final class WallListTracker {
    struct Kept {
        let anchor: Int
        let offset: CGFloat
        let map: WallGridMap
        var isSettled = false
    }

    nonisolated struct Place: Equatable {
        var offset: CGFloat = 0
        var topInset: CGFloat = 0
        var height: CGFloat = 0

        init() {}

        init(_ geometry: ScrollGeometry) {
            offset = geometry.contentOffset.y + geometry.contentInsets.top
            topInset = geometry.contentInsets.top
            height = geometry.containerSize.height
        }
    }

    private(set) var place = Place()
    let end = ListEndWatch()
    var cellsTop: CGFloat = 0
    var isOnScreen = false
    private var kept: Kept?

    var offset: CGFloat { place.offset }
    var pendingKeptOffset: CGFloat? { kept.flatMap { $0.isSettled ? nil : $0.offset } }

    func moved(to place: Place) {
        self.place = place
        if let kept, abs(place.offset - kept.offset) < 1 { self.kept?.isSettled = true }
    }

    func kept(in map: WallGridMap) -> Kept? {
        guard let kept, kept.map == map, !kept.isSettled || abs(offset - kept.offset) < 1 else { return nil }
        return kept
    }

    func keep(_ anchor: Int?, at offset: CGFloat, in map: WallGridMap) {
        kept = anchor.map { Kept(anchor: $0, offset: offset, map: map) }
    }

    func forget() { kept = nil }

    func drawn(of spans: ListPageSpans) -> ListPageSpans.Drawn {
        var tops = [place.offset - place.topInset - cellsTop]
        if let kept, !kept.isSettled { tops.append(kept.offset - place.topInset - cellsTop) }
        return spans.drawn(onScreensAt: tops, height: place.height)
    }
}
