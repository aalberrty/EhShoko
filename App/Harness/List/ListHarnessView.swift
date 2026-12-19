#if DEBUG || HARNESS
import Dependencies
import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// List designs measurable by `-Harness list`.
nonisolated enum ListHarnessSlot: String, CaseIterable, Identifiable, Sendable {
    case shelf, shelfRanked = "shelf-ranked", shelfHome = "shelf-home", shelfGrid = "shelf-grid"
    case wallLarge = "wall-large", wallMedium = "wall-medium", wallSmall = "wall-small", wallRanked = "wall-ranked"
    case ledger, ledgerTitles = "ledger-titles"

    var design: DesignStyle {
        switch self {
        case .shelf, .shelfRanked, .shelfHome, .shelfGrid: .shelf
        case .wallLarge, .wallMedium, .wallSmall, .wallRanked: .wall
        case .ledger, .ledgerTitles: .ledger
        }
    }

    var wallDensity: WallDensity? {
        switch self {
        case .wallLarge: .large
        case .wallMedium, .wallRanked: .medium
        case .wallSmall: .small
        default: nil
        }
    }
}

extension EnvironmentValues {
    /// Forces `ShelfListView` to use its lazy grid at any width (`-HarnessSlot shelf-grid`).
    @Entry var shelfListAlwaysUsesGrid = false
}

struct ListHarnessSlotView: View {
    let slot: ListHarnessSlot
    let galleries: [Gallery]
    var pageSize = 0
    let settings: SettingsStore

    @Dependency(\.userStore) private var userStore
    @Dependency(\.filterStore) private var filterStore
    @State private var actions = GalleryActionsModel()

    var body: some View {
        content.environment(settings).environment(userStore).environment(filterStore)
    }

    @ViewBuilder
    private var content: some View {
        switch slot {
        case .shelf, .shelfRanked: ShelfListView(input: input) { EmptyView() }
        case .shelfGrid: ShelfListView(input: input) { EmptyView() }.environment(\.shelfListAlwaysUsesGrid, true)
        case .shelfHome: ListHarnessShelfHome(feed: ListHarnessFeed.feed(for: galleries))
        case .wallLarge, .wallMedium, .wallSmall, .wallRanked: WallListView(input: input) { EmptyView() }
        case .ledger, .ledgerTitles: LedgerListView(input: input) { EmptyView() }.environment(\.look, .ledger)
        }
    }

    private var input: ListDesignInput {
        let isRanked = slot == .shelfRanked || slot == .wallRanked
        return ListDesignInput(
            context: isRanked ? .top : .place(.frontpage),
            feed: ListFeed(ListHarnessFeed.feed(for: galleries, pageSize: isRanked ? pageSize : 0)),
            controls: ListControls(menu: ListMenuControls(find: true, reload: true)),
            perform: { _ in }, actions: actions
        )
    }
}

/// Shelf Home layout harness (`-HarnessSlot shelf-home`).
struct ListHarnessShelfHome: View {
    let feed: ListHarnessFeed
    @State private var actions = GalleryActionsModel()
    @State private var continueItems: [ContinueItem]
    @State private var popular: [GalleryEntry]
    @State private var hasPopular: Bool
    private let options = ShelfHomeHarnessOptions.atLaunch
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(feed: ListHarnessFeed) {
        self.feed = feed
        let entries = feed.feedEntries, options = ShelfHomeHarnessOptions.atLaunch
        _continueItems = State(initialValue: entries.prefix(10).map {
            ContinueItem(gallery: $0.gallery, title: $0.title, page: 7, pageCount: max($0.gallery.pageCount, 8))
        })
        _popular = State(initialValue: options.titles.retitle(Array(entries.dropFirst(10).prefix(25))))
        _hasPopular = State(initialValue: options.popularDelay <= 0)
    }

    var body: some View {
        let input = ListDesignInput(
            context: .place(.frontpage, embedsInStart: true), feed: ListFeed(feed),
            controls: ListControls(menu: ListMenuControls(find: true, reload: true)),
            perform: { _ in }, actions: actions
        )
        Group {
            switch options.list {
            case .shelf: ShelfListView(input: input) { header }
            case .wall: WallListView(input: input) { header }
            case .ledger: LedgerListView(input: input) { header }
            }
        }
        .task {
            guard !hasPopular else { return }
            try? await Task.sleep(for: .seconds(options.popularDelay))
            hasPopular = true
        }
    }

    private var header: some View {
        let margins = ShelfHomeMargins(sizeClass)
        return VStack(alignment: .leading, spacing: 0) {
            ShelfHomeTitle().padding(.horizontal, margins.leading).padding(.bottom, 8)
            ShelfHomeHeading(
                title: L10n.Localizable.Shell.Continue.title, link: L10n.Localizable.HistoryView.Title.history,
                margins: margins
            )
            ShelfContinueShelf(items: continueItems, margins: margins) { _ in }
            VStack(alignment: .leading, spacing: 0) {
                ShelfHomeHeading(
                    title: L10n.Localizable.Start.Shelf.popular, link: L10n.Localizable.Start.Shelf.seeAll,
                    margins: margins
                )
                if hasPopular {
                    ShelfPopularShelf(entries: popular, margins: margins) { _ in }
                } else {
                    ShelfPopularPlaceholders(margins: margins)
                }
            }
            .padding(.top, ShelfHomeHeading.spaceAbove)
            // Identifier asserted by `UITests/ShelfPopularShelfTests.swift` to verify Popular stays above it.
            ShelfHomeHeading(title: GalleryListKind.frontpage.title, margins: margins)
                .padding(.top, ShelfHomeHeading.spaceAbove)
                .accessibilityIdentifier("shelf.home.frontPageHeading")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

nonisolated struct ShelfHomeHarnessOptions: Sendable {
    enum Titles: String, Sendable {
        case latin, japanese, chinese, mixed
        private static let jpSamples = ["夏の終わりの小さな旅", "ねこと月夜の約束", "放課後の図書室で", "雨上がりの帰り道"]
        private static let zhSamples = ["夏日海边的小旅行", "月光下的猫与约定", "放学后的图书馆里", "雨后回家的路上"]

        func retitle(_ entries: [GalleryEntry]) -> [GalleryEntry] {
            guard self != .latin else { return entries }
            return entries.enumerated().map { index, entry in
                var gallery = entry.gallery
                let japanese = "[サークル (作家)] \(Self.jpSamples[index % Self.jpSamples.count])"
                let chinese = "[社团 (作者)] \(Self.zhSamples[index % Self.zhSamples.count]) [中国翻訳]"
                gallery.title = switch self {
                case .latin: gallery.title
                case .japanese: japanese
                case .chinese: chinese
                case .mixed: [gallery.title, japanese, chinese][index % 3]
                }
                return GalleryEntry(gallery: gallery, now: gallery.postedDate.addingTimeInterval(1_700))
            }
        }
    }

    var list = DesignStyle.shelf
    var titles = Titles.latin
    var popularDelay: Double = 0

    static var atLaunch: ShelfHomeHarnessOptions {
        let defaults = UserDefaults.standard
        return ShelfHomeHarnessOptions(
            list: defaults.string(forKey: "HarnessHomeList").flatMap(DesignStyle.init(rawValue:)) ?? .shelf,
            titles: defaults.string(forKey: "HarnessPopularTitles").flatMap(Titles.init(rawValue:)) ?? .latin,
            popularDelay: min(max(defaults.double(forKey: "HarnessPopularDelay"), 0), 60)
        )
    }
}

/// Root screen for `-Harness list` and Laboratory's List harness.
struct ListHarnessView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: ListHarnessModel
    @State private var stack = StackRouter()
    private let isClosable: Bool

    init(options: ListHarnessOptions, isClosable: Bool = false) {
        _model = State(initialValue: ListHarnessModel(options: options))
        self.isClosable = isClosable
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(Text(verbatim: "List harness"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    ListHarnessStatus(phase: model.phase, options: model.options)
                }
        }
        .environment(stack)
        .lookEnvironment(Look(model.options.look ?? model.options.slot.design), accent: model.settings.accentColor)
        .task { await model.start() }
        .onDisappear { model.stop() }
    }

    @ViewBuilder
    private var content: some View {
        if model.phase == .preparing {
            ProgressView()
        } else {
            ListHarnessSlotView(
                slot: model.options.slot, galleries: model.galleries,
                pageSize: model.options.pageSize, settings: model.settings
            )
            .id(model.listID)
            .background { ListHarnessAnchor(scroller: model.scroller) }
            .modifier(HarnessWidthModifier(width: model.options.width))
            .overlay(alignment: .bottom) {
                if model.options.showsDock {
                    ListHarnessDock()
                } else if model.options.showsBar {
                    ListHarnessBar(settings: model.settings)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if isClosable {
            ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Text(verbatim: "Close") } }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Picker(selection: $model.options.slot) {
                    ForEach(ListHarnessSlot.allCases) { Text(verbatim: $0.rawValue).tag($0) }
                } label: { Text(verbatim: "List") }
                Toggle(isOn: $model.options.showsTags) { Text(verbatim: "Tags in rows") }
                Toggle(isOn: $model.options.showsDock) { Text(verbatim: "Dock over the list") }
                Toggle(isOn: $model.options.showsBar) { Text(verbatim: "Command bar over the list") }
                Picker(selection: $model.options.speed) {
                    ForEach([1_000.0, 2_000, 4_000], id: \.self) { Text(verbatim: "\(Int($0)) pt/s").tag($0) }
                } label: { Text(verbatim: "Speed") }
            } label: { Label { Text(verbatim: "Options") } icon: { Image(systemName: "slider.horizontal.3") } }
            .disabled(model.phase == .running || model.phase == .observing)
        }
        ToolbarItem(placement: .confirmationAction) {
            if model.phase == .running {
                Button { model.stop() } label: { Text(verbatim: "Stop") }
            } else {
                Button { Task { await model.run() } } label: { Text(verbatim: "Run") }
                    .disabled(model.phase == .preparing || model.phase == .observing)
            }
        }
    }
}

private struct ListHarnessStatus: View {
    let phase: ListHarnessModel.Phase
    let options: ListHarnessOptions

    var body: some View {
        let chrome = options.showsDock ? " + dock" : options.showsBar ? " + bar" : ""
        let setup = "\(options.slot.rawValue)\(chrome) · \(options.galleryCount) galleries · \(Int(options.speed)) pt/s"
        let text = switch phase {
        case .preparing: "Preparing \(setup)"
        case .ready: "\(setup) · Run scrolls to the end"
        case .observing: "Flick the list up, fast, until it closes by itself"
        case .running: "Scrolling \(setup)"
        case .finished(let result): result.summary
        case .failed(let message): message
        }
        Text(verbatim: text)
            .font(.caption.monospacedDigit()).lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(Color(uiColor: .secondarySystemBackground))
    }
}

private struct ListHarnessDock: View {
    var body: some View {
        GlassGroup(spacing: ActionDock.spacing) { ActionDock(content: Self.content) { _ in }.frame(maxWidth: 560) }
            .padding(.horizontal, Tokens.Spacing.medium).padding(.bottom, Tokens.Spacing.small)
    }

    private static let content = DockContent(
        leading: DockItem(title: L10n.Localizable.List.Action.favorite, systemImage: "heart", action: .favorite),
        primary: DockItem(
            title: L10n.Localizable.Gallery.continue,
            detail: L10n.Localizable.Gallery.Continue.page(23, 48), action: .read
        ),
        trailing: .button(DockItem(
            title: L10n.Localizable.CommentsView.Title.comments,
            systemImage: "bubble.left.and.bubble.right", action: .comments
        ))
    )
}

private struct ListHarnessBar: View {
    let settings: SettingsStore
    @State private var router = AppRouter()
    @Namespace private var glass

    var body: some View {
        GlassGroup(spacing: ActionDock.spacing) {
            CommandBar(
                router: router,
                control: .button(
                    systemImage: "line.3.horizontal.decrease", title: "Filters", narrowing: "8 of 10 categories"
                ),
                perform: { _ in }, openSearch: { _ in }
            )
            .frame(maxWidth: 560).frame(height: ActionDock.height)
        }
        .padding(.horizontal, 12).padding(.bottom, Tokens.Spacing.small)
        .environment(\.chromeNamespace, glass).environment(settings).environment(router)
    }
}

struct ListHarnessLauncher: View {
    @State private var isPresented = false
    var body: some View {
        Button { isPresented = true } label: { Text(verbatim: "List harness") }
            .fullScreenCover(isPresented: $isPresented) { ListHarnessView(options: .default, isClosable: true) }
    }
}
#endif
