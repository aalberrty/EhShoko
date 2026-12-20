import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Shelf's list of galleries unified onto `ScrollView + LazyVGrid` (1 column < 700pt, 2 on
/// 700..<1100, 3 on 1100+), guarded on `width > 0` so launch never builds the list twice.
struct ShelfListView<Header: View>: View {
    let input: ListDesignInput
    @ViewBuilder var header: Header

    @State private var cache = ListRowCache()
    @State private var prefetcher = ListPrefetcher()
    @State private var width: CGFloat = 0
    @Namespace private var localZoom

    @Environment(SettingsStore.self) private var settings
    @Environment(TagTranslationService.self) private var tagTranslations: TagTranslationService?
    @Environment(UserStore.self) private var userStore: UserStore?
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibilityWeight
    @Environment(\.chrome) private var chrome
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    var body: some View {
        content
            .modifier(ShelfListChrome(input: input, width: width, ownFolder: input.ownFolder(hasHeader: hasHeader)))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onDisappear { prefetcher.stop() }
    }

    @ViewBuilder
    private var content: some View {
        if input.feed.phase.replacesList, !hasHeader {
            ShelfListPhaseState(input: input)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(look.background)
        } else if width > 0 {
            ShelfListGrid(
                input: input, header: header, style: style, columns: columns, headerLine: headerLine,
                prefetcher: prefetcher
            )
        } else {
            look.background
        }
    }

    private var hasHeader: Bool { !(Header.self is EmptyView.Type) }

    private var columns: Int {
        switch width {
        case 1_100...: 3
        case 700...: 2
        default: 1
        }
    }

    private var headerLine: ListPrimaryControl? {
        guard input.context.drawsHeadingLine, !chrome.barHoldsPrimaryControl else { return nil }
        switch input.feed.phase {
        case .signedOut, .failed: return nil
        case .loading, .empty, .content: return input.controls.primary
        }
    }

    private var style: ShelfRowStyle {
        let context = input.context
        let footer = Self.footer(for: context.kind)
        let isRanked = context.kind == .place(.toplists)
        cache.prepare(ListRowCache.Inputs(
            look: look, tint: tint, typeSize: typeSize, legibilityWeight: legibilityWeight,
            translations: settings.translatesTags ? tagTranslations : nil,
            translationRevision: settings.translatesTags ? tagTranslations?.revision ?? 0 : 0,
            favoriteCategories: footer == .favorites ? userStore?.favoriteCategories : nil
        ))
        let metrics = cache.rowMetrics
        let columnWidth = (width - ShelfListLayout.gridSpacing * CGFloat(columns - 1)) / CGFloat(columns)
        let tagLimit = isRanked || !settings.showsTagsInList ? 0 : tagsThatFit(metrics, columnWidth: columnWidth)
        let usesShortPages = typeSize.isAccessibilitySize || columnWidth < (isRanked ? 390 : 360)
        return ShelfRowStyle(
            isRanked: isRanked, footer: footer, tagLimit: tagLimit, usesShortPages: usesShortPages,
            isSpoken: ListSpokenRows.isOn(isVoiceOverOn),
            height: isRanked ? metrics.ranked : tagLimit > 0 ? metrics.standardTags : metrics.standardPlain,
            zoom: zoomNamespace ?? localZoom, cache: cache, cacheRevision: cache.revision
        )
    }

    private func tagsThatFit(_ metrics: ListRowMetrics, columnWidth: CGFloat) -> Int {
        let setting = settings.listTagsNumberMaximum
        let cap = setting > 0 ? min(setting, GalleryEntry.rowTagLimit) : GalleryEntry.rowTagLimit
        let text = columnWidth - ShelfListLayout.rowInsets.leading - ShelfListLayout.rowInsets.trailing
            - ShelfGalleryRow.textInset(isRanked: false)
        return min(cap, max(Int((text / metrics.chipWidth).rounded(.up)), 1))
    }

    private static func footer(for kind: ListKind) -> ListRowCache.RowFooterKind {
        switch kind {
        case .folder, .scopedSearch(.favorites, _): .favorites
        case .place(.history): .history
        default: .posted
        }
    }
}

enum ShelfListLayout {
    static let rowInsets = EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 16)
    static let rankedInsets = EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 16)
    static let lineInsets = EdgeInsets(top: 4, leading: 20, bottom: 6, trailing: 16)
    static let bannerInsets = EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16)
    static let dividerInsets = EdgeInsets(top: 10, leading: 20, bottom: 6, trailing: 16)
    static let stateHeight: CGFloat = 360
    static let gridSpacing: CGFloat = 12

    static func insets(isRanked: Bool) -> EdgeInsets { isRanked ? rankedInsets : rowInsets }
}

// MARK: - Grid

private struct ShelfListGrid<Header: View>: View {
    let input: ListDesignInput
    let header: Header
    let style: ShelfRowStyle
    let columns: Int
    let headerLine: ListPrimaryControl?
    let prefetcher: ListPrefetcher
    @State private var end = ListEndWatch()
    @State private var rankedPages = RankedPagesCache()

    @Environment(StackRouter.self) private var stack
    @Environment(\.openGallery) private var openGallery

    var body: some View {
        let feed = input.feed
        let entries = feed.entries
        let phase = feed.phase
        let selectedID = stack.sideGallery?.gid
        let isFindingEmpty = phase == .content && !feed.findText.isEmpty && entries.isEmpty
        ScrollView {
            Group {
                if style.isRanked, phase == .content, !isFindingEmpty {
                    let pages = rankedPages.pages(for: entries, pageStarts: feed.pageStarts, findText: feed.findText)
                    ranked(pages, selectedID: selectedID)
                } else {
                    plain(entries, phase: phase, selectedID: selectedID)
                }
            }
            .padding(.horizontal, columns > 1 ? ShelfListLayout.gridSpacing / 2 : 0)
        }
        .background(style.look.background)
        .refreshable { [weak source = feed.source, surrounding = feed.surroundingRefresh] in
            await ListFeed.refresh(source: source, surrounding: surrounding)
        }
        // Quantized end-of-scroll watch: stays constant (0 callbacks) until within one screen of end.
        .onScrollGeometryChange(for: ListEndWatch.Sample.self) { ListEndWatch.sample($0) } action: { _, sample in
            if feed.findText.isEmpty, end.isReached(sample) { feed.loadNextPageAhead() }
        }
        .onChange(of: ListEntriesKey(entries), initial: true) { old, new in
            if old.first != new.first || new.count < old.count { end.reset() }
            prefetcher.update(entries)
        }
        .onChange(of: ListFeedIdentityKey(feed, entries: entries)) { _, _ in
            end.reset()
            style.cache.resetEntries()
        }
    }

    private func heading(phase: ListFeed.Phase) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let headerLine {
                ShelfListHeaderLine(control: headerLine, perform: input.perform)
                    .padding(ShelfListLayout.lineInsets)
            }
            if phase == .content, input.feed.staleError?.isNetworkError == true {
                ListOfflineBanner(form: .line(nil)) { input.feed.retry() }
                    .padding(ShelfListLayout.bannerInsets)
            }
        }
    }

    /// Keep rows directly inside `LazyVGrid` (not in a `Section`): SwiftUI pre-builds cells at 2×
    /// the scroll offset when a `LazyVGrid` wraps rows inside a `Section`.
    private func plain(_ entries: [GalleryEntry], phase: ListFeed.Phase, selectedID: String?) -> some View {
        let isFinding = !input.feed.findText.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            header
            heading(phase: phase)
            if phase == .content, isFinding, entries.isEmpty {
                ListFindEmptyState(query: input.feed.findText) { input.feed.findText = "" }
                    .statusActionForm(.filled)
                    .frame(maxWidth: .infinity, minHeight: ShelfListLayout.stateHeight)
            } else {
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 0) {
                    switch phase {
                    case .loading:
                        ForEach(0..<ShelfListPlaceholderRow.count, id: \.self) { _ in
                            ShelfListPlaceholderRow(style: style)
                                .padding(ShelfListLayout.insets(isRanked: style.isRanked))
                        }
                    case .content:
                        cells(entries[...], selectedID: selectedID)
                    case .signedOut, .empty, .failed:
                        EmptyView()
                    }
                }
                LazyVStack(spacing: 0) { footer(phase: phase) }
                    .frame(minHeight: Self.footerMinimum(phase, isFinding: isFinding), alignment: .top)
            }
        }
    }

    /// Unified ranked layout across 1+ pages so loading page 2 never tears down page 1's identity
    /// or triggers `LazyVGrid` `Section` 2× pre-builds.
    private func ranked(_ pages: RankedPages, selectedID: String?) -> some View {
        let isFinding = !input.feed.findText.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            header
            heading(phase: .content)
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 0) {
                rankedCells(pages.first, selectedID: selectedID)
            }
            ForEach(pages.later) { page in
                ListPageDivider(page: page.number).padding(ShelfListLayout.dividerInsets)
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 0) {
                    rankedCells(page.rows, selectedID: selectedID)
                }
            }
            if !isFinding {
                LazyVStack(spacing: 0) { footer(phase: .content) }
                    .frame(minHeight: ListFooter.minimumHeight, alignment: .top)
            }
        }
    }

    private static func footerMinimum(_ phase: ListFeed.Phase, isFinding: Bool) -> CGFloat {
        switch phase {
        case .content: isFinding ? 0 : ListFooter.minimumHeight
        case .signedOut, .empty, .failed: ShelfListLayout.stateHeight
        case .loading: 0
        }
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: ShelfListLayout.gridSpacing, alignment: .top), count: columns)
    }

    @ViewBuilder
    private func footer(phase: ListFeed.Phase) -> some View {
        switch phase {
        case .content:
            if input.feed.findText.isEmpty { ListFooter(feed: input.feed) }
        case .signedOut, .empty, .failed:
            ShelfListPhaseState(input: input)
                .statusActionForm(.filled)
                .frame(maxWidth: .infinity, minHeight: ShelfListLayout.stateHeight)
        case .loading:
            EmptyView()
        }
    }

    private func cells(_ entries: ArraySlice<GalleryEntry>, selectedID: String?) -> some View {
        let offersMove = input.context.signInKind == .favorites
        return ForEach(entries) { entry in
            Button { openGallery(entry.gallery) } label: {
                ShelfGalleryRow(entry: entry, isSelected: entry.id == selectedID, style: style).equatable()
            }
            .buttonStyle(.cardPress)
            .galleryContextMenu(entry, actions: input.actions, offersMove: offersMove)
            .onAppear { prefetcher.appeared(entry.id) }
        }
    }

    private func rankedCells(_ rows: ArraySlice<RankedEntry>, selectedID: String?) -> some View {
        ForEach(rows) { row in
            Button { openGallery(row.entry.gallery) } label: {
                ShelfGalleryRow(
                    entry: row.entry, rank: row.rank, isSelected: row.id == selectedID, style: style
                )
                .equatable()
            }
            .buttonStyle(.cardPress)
            .galleryContextMenu(row.entry, actions: input.actions)
            .onAppear { prefetcher.appeared(row.entry.id) }
        }
    }
}

private struct ShelfListPhaseState: View {
    let input: ListDesignInput
    @Environment(StackRouter.self) private var stack

    var body: some View {
        let openHistory: (() -> Void)? = input.context.kind == .place(.history)
            ? nil : { [stack] in stack.push(.galleryList(.history)) }
        ListPhaseState(input: input, openHistory: openHistory)
    }
}

// MARK: - Chrome, Placeholders & Filter Pill

private struct ShelfListChrome: ViewModifier {
    let input: ListDesignInput
    let width: CGFloat
    let ownFolder: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let menu = input.controls.menu
        let usesChips = typeSize.isAccessibilitySize || (width > 0 && width < 380)
        content
            .listFindBar(input)
            .topBar(isPresented: menu.period != nil, spacing: 0) {
                if let period = menu.period {
                    ShelfListPeriodBar(period: period, usesChips: usesChips, perform: input.perform)
                }
            }
            .toolbar {
                if let page = menu.page {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShelfListPageMenu(page: page, perform: input.perform)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ListMoreMenu(controls: menu, perform: input.perform) {
                        if let ownFolder {
                            Menu {
                                ListFolderMenu(current: ownFolder)
                            } label: {
                                Label(L10n.Localizable.Shell.Place.favorites, systemImage: "folder")
                            }
                        }
                    }
                }
            }
            .modifier(ShelfListTitle(context: input.context))
            .listFolderTitleMenu(ownFolder)
    }
}

private struct ShelfListTitle: ViewModifier {
    let context: ListContext

    func body(content: Content) -> some View {
        if !context.showsTitle { content } else { content.leadingLargeTitle(context.title) }
    }
}

private struct ShelfListPeriodBar: View {
    let period: ListMenuPicker
    let usesChips: Bool
    let perform: (ListMenuAction) -> Void
    @Environment(\.look) private var look
    @Environment(\.onTint) private var onTint

    var body: some View {
        Group {
            if usesChips {
                chips
            } else {
                ViewThatFits(in: .horizontal) {
                    segments.frame(maxWidth: 560).padding(.horizontal, 16)
                    chips
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .sensoryFeedback(.selection, trigger: period.selection)
    }

    private var segments: some View {
        Picker(period.title, selection: Binding(get: { period.selection ?? -1 }, set: { perform(.period($0)) })) {
            ForEach(period.options) { Text($0.title).tag($0.id) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(period.options) { option in
                    let isSelected = option.id == period.selection
                    Button { perform(.period(option.id)) } label: {
                        Text(option.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? onTint : look.label)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 34)
                            .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(look.fill3), in: .capsule)
                    }
                    .buttonStyle(.cardPress)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .animation(.smooth(duration: 0.2), value: period.selection)
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
    }
}

private struct ShelfListPageMenu: View {
    let page: ListMenuPage
    let perform: (ListMenuAction) -> Void

    var body: some View {
        Menu {
            ListPageEntries(page: page, perform: perform)
        } label: {
            HStack(spacing: 4) {
                Text(L10n.Localizable.List.Page.divider(page.current))
                Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
            }
            .fixedSize()
        }
        .accessibilityLabel(L10n.Localizable.List.Page.menu(page.title, page.current, page.maximum))
    }
}

private struct ShelfListHeaderLine: View {
    let control: ListPrimaryControl
    let perform: (ListMenuAction) -> Void
    @Environment(\.look) private var look

    var body: some View {
        switch control {
        case .filter(let summary):
            ShelfListFilterPill(summary: summary) { perform(.filters) }
                .frame(maxWidth: .infinity, alignment: .leading)
        case .sort(let picker):
            HStack {
                Text(Self.sortedBy(picker))
                    .font(.footnote)
                    .foregroundStyle(look.secondaryLabel)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Menu {
                    ListPickerToggles(picker: picker) { perform(.sort($0)) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                        Text(L10n.Localizable.List.sort)
                    }
                    .font(.subheadline.weight(.medium))
                    .hitAreaOutset()
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .hitAreaOutsetReturned()
            }
        }
    }

    private static func sortedBy(_ picker: ListMenuPicker) -> String {
        switch picker.selection.flatMap(EhSetting.FavoritesSortOrder.init(rawValue:)) {
        case .favoritedTime: L10n.Localizable.List.Sorted.favorited
        case .lastUpdateTime: L10n.Localizable.List.Sorted.posted
        case nil: ""
        }
    }
}
