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
    @State private var hasAppeared = false
    @Namespace private var localZoom

    @Environment(SettingsStore.self) private var settings
    @Environment(TagTranslationService.self) private var tagTranslations: TagTranslationService?
    @Environment(UserStore.self) private var userStore: UserStore?
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.chrome) private var chrome
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    var body: some View {
        content
            .modifier(ShelfListChrome(input: input, width: width, ownFolder: input.ownFolder(hasHeader: hasHeader)))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onAppear {
                if hasAppeared { Task { await input.feed.refreshReadingProgress() } }
                hasAppeared = true
            }
            .onDisappear { prefetcher.stop() }
    }

    @ViewBuilder
    private var content: some View {
        if input.feed.phase.replacesList, !hasHeader {
            ListPhaseState(input: input)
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
            look: look, tint: tint, typeSize: typeSize,
            translations: settings.translatesTags ? tagTranslations : nil,
            translationCount: settings.translatesTags ? tagTranslations?.translations.count ?? 0 : 0,
            folderNames: footer == .favorites ? (0..<10).map { userStore?.favoriteFolderName($0) ?? "" } : []
        ))
        let metrics = cache.rowMetrics
        let tagLimit = isRanked || !settings.showsTagsInList ? 0 : tagsThatFit(metrics)
        return ShelfRowStyle(
            isRanked: isRanked, footer: footer, tagLimit: tagLimit, isSpoken: ListSpokenRows.isOn(isVoiceOverOn),
            height: isRanked ? metrics.ranked : tagLimit > 0 ? metrics.standardTags : metrics.standardPlain,
            zoom: zoomNamespace ?? localZoom, cache: cache, cacheRevision: cache.revision
        )
    }

    private func tagsThatFit(_ metrics: ListRowMetrics) -> Int {
        let setting = settings.listTagsNumberMaximum
        let cap = setting > 0 ? min(setting, GalleryEntry.rowTagLimit) : GalleryEntry.rowTagLimit
        let column = (width - ShelfListLayout.gridSpacing * CGFloat(columns - 1)) / CGFloat(columns)
        let text = column - ShelfListLayout.rowInsets.leading - ShelfListLayout.rowInsets.trailing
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

    @Environment(\.openGallery) private var openGallery
    @Environment(\.look) private var look

    var body: some View {
        let feed = input.feed
        let entries = feed.entries
        let phase = feed.phase
        ScrollView {
            Group {
                if style.isRanked, phase == .content {
                    let pages = RankedPages(entries: entries, pageStarts: feed.pageStarts, findText: feed.findText)
                    if pages.later.isEmpty {
                        plainRanked(pages.first)
                    } else {
                        numbered(pages)
                    }
                } else {
                    plain(entries, phase: phase)
                }
            }
            .padding(.horizontal, columns > 1 ? ShelfListLayout.gridSpacing / 2 : 0)
        }
        .background(look.background)
        .refreshable { await feed.refresh() }
        // Quantized end-of-scroll watch: stays constant (0 callbacks) until within one screen of end.
        .onScrollGeometryChange(for: ListEndWatch.Sample.self) { ListEndWatch.sample($0) } action: { _, sample in
            if end.isReached(sample) { feed.loadNextPageAhead() }
        }
        .onChange(of: ListEntriesKey(entries), initial: true) { prefetcher.update(entries) }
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
    private func plain(_ entries: [GalleryEntry], phase: ListFeed.Phase) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            heading(phase: phase)
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 0) {
                switch phase {
                case .loading:
                    ForEach(0..<ShelfListPlaceholderRow.count, id: \.self) { _ in
                        ShelfListPlaceholderRow(style: style)
                            .padding(ShelfListLayout.insets(isRanked: style.isRanked))
                    }
                case .content:
                    cells(entries[...])
                case .signedOut, .empty, .failed:
                    EmptyView()
                }
            }
            LazyVStack(spacing: 0) { footer(phase: phase) }
                .frame(minHeight: Self.footerMinimum(phase), alignment: .top)
        }
    }

    private func plainRanked(_ rows: ArraySlice<RankedEntry>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            heading(phase: .content)
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 0) {
                rankedCells(rows)
            }
            LazyVStack(spacing: 0) { footer(phase: .content) }
                .frame(minHeight: ListFooter.minimumHeight, alignment: .top)
        }
    }

    private func numbered(_ pages: RankedPages) -> some View {
        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 0) {
            Section {} header: { header }
            Section { rankedCells(pages.first) } header: { heading(phase: .content) }
            ForEach(pages.later) { page in
                Section {
                    rankedCells(page.rows)
                } header: {
                    ListPageDivider(page: page.number).padding(ShelfListLayout.dividerInsets)
                }
            }
            Section {} footer: { footer(phase: .content) }
        }
    }

    private static func footerMinimum(_ phase: ListFeed.Phase) -> CGFloat {
        switch phase {
        case .content: ListFooter.minimumHeight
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
            ListFooter(feed: input.feed)
        case .signedOut, .empty, .failed:
            ListPhaseState(input: input)
                .statusActionForm(.filled)
                .frame(maxWidth: .infinity, minHeight: ShelfListLayout.stateHeight)
        case .loading:
            EmptyView()
        }
    }

    private func cells(_ entries: ArraySlice<GalleryEntry>) -> some View {
        let offersMove = input.context.signInKind == .favorites
        let separatorLeading = ShelfListLayout.rowInsets.leading + ShelfGalleryRow.textInset(isRanked: false)
        return ForEach(entries) { entry in
            Button { openGallery(entry.gallery) } label: {
                ShelfGalleryRow(entry: entry, style: style).equatable()
                    .padding(ShelfListLayout.rowInsets)
                    .overlay(alignment: .bottomTrailing) {
                        look.separator.frame(height: 0.5).padding(.leading, separatorLeading).accessibilityHidden(true)
                    }
            }
            .buttonStyle(.plain)
            .galleryContextMenu(entry, actions: input.actions, offersMove: offersMove)
            .onAppear { prefetcher.appeared(entry.id) }
        }
    }

    private func rankedCells(_ rows: ArraySlice<RankedEntry>) -> some View {
        let separatorLeading = ShelfListLayout.rankedInsets.leading + ShelfGalleryRow.textInset(isRanked: true)
        return ForEach(rows) { row in
            Button { openGallery(row.entry.gallery) } label: {
                ShelfGalleryRow(entry: row.entry, rank: row.rank, style: style).equatable()
                    .padding(ShelfListLayout.rankedInsets)
                    .overlay(alignment: .bottomTrailing) {
                        look.separator.frame(height: 0.5).padding(.leading, separatorLeading).accessibilityHidden(true)
                    }
            }
            .buttonStyle(.plain)
            .galleryContextMenu(row.entry, actions: input.actions)
            .onAppear { prefetcher.appeared(row.entry.id) }
        }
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
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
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
