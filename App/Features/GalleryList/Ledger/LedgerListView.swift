import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Ledger's dense list of galleries with day/page headings and swipe actions.
struct LedgerListView<Header: View>: View {
    let input: ListDesignInput
    @ViewBuilder var header: Header

    @State private var cache = ListRowCache()
    @State private var layout = LedgerListLayout()
    @State private var prefetcher = ListPrefetcher()
    @Namespace private var localZoom
    @Environment(SettingsStore.self) private var settings
    @Environment(FilterStore.self) private var filterStore
    @Environment(\.zoomNamespace) private var zoomNamespace
    @Environment(\.look) private var look
    @Environment(\.lookTint) private var tint
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.legibilityWeight) private var legibilityWeight

    var body: some View {
        cache.prepare(ListRowCache.Inputs(
            look: look, tint: tint, typeSize: typeSize, legibilityWeight: legibilityWeight
        ))
        let style = LedgerRowStyle(
            showsCover: settings.ledgerShowsCovers, look: look, zoom: zoomNamespace ?? localZoom
        )
        return content(style: style)
            .modifier(LedgerListChrome(
                input: input, ownFolder: input.ownFolder(hasHeader: hasHeader),
                showsCovers: Binding(get: { settings.ledgerShowsCovers }, set: { settings.ledgerShowsCovers = $0 })
            ))
    }

    @ViewBuilder
    private func content(style: LedgerRowStyle) -> some View {
        let feed = input.feed
        switch (feed.phase, hasHeader) {
        case (.signedOut(let kind), false):
            ListSignInState(kind: kind).background { look.background.ignoresSafeArea() }
        case (.failed(let error), false):
            ListFailedState(error: error, retry: feed.retry).background { look.background.ignoresSafeArea() }
        case (.empty, false):
            emptyState
        default:
            LedgerListContent(
                input: input, header: header, style: style, cache: cache, layout: layout, prefetcher: prefetcher
            )
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if case .search(let keyword, _) = input.context.kind,
           !SearchLoosening.actions(for: keyword, filter: filterStore[.search]).isEmpty {
            LedgerLooseningState(keyword: keyword, perform: input.perform)
        } else {
            ListEmptyState(message: L10n.Localizable.List.Empty.ledger, filters: input.filtersAction)
                .background { look.background.ignoresSafeArea() }
        }
    }

    private var hasHeader: Bool { !(Header.self is EmptyView.Type) }
}

private extension ListDesignInput {
    var filtersAction: (() -> Void)? {
        guard case .filter(let summary) = controls.primary, !summary.isDefault else { return nil }
        let perform = perform
        return { perform(.filters) }
    }
}

private struct LedgerListContent<Header: View>: View {
    let input: ListDesignInput
    let header: Header
    let style: LedgerRowStyle
    let cache: ListRowCache
    let layout: LedgerListLayout
    let prefetcher: ListPrefetcher

    @State private var dialog: LedgerRowDialog?
    @Environment(\.openGallery) private var openGallery
    @Environment(StackRouter.self) private var stack
    @Environment(\.lookTint) private var tint
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    private static var rowInsets: EdgeInsets {
        EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: LedgerGalleryRow.trailingInset)
    }
    private static var headingInsets: EdgeInsets { EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 16) }

    var body: some View {
        let feed = input.feed
        let entries = feed.entries
        let kind = LedgerListKind(input.context)
        layout.update(entries, grouping: kind.grouping, pageStarts: feed.pageStarts, cache: cache)
        prefetcher.isEnabled = style.showsCover
        prefetcher.update(entries)
        let rows = LedgerRows(
            kind: kind, textInset: LedgerGalleryRow.textInset(showsCover: style.showsCover),
            selectedID: stack.sideGallery?.gid, isSpoken: ListSpokenRows.isOn(isVoiceOverOn),
            cacheRevision: cache.revision
        )
        return List {
            header
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            if let error = feed.staleError, error.isNetworkError {
                ListOfflineBanner(form: .line(L10n.Localizable.List.Offline.short), retry: feed.retry)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            switch feed.phase {
            case .loading:
                ForEach(0..<8, id: \.self) { _ in
                    LedgerSkeletonRow(style: style)
                        .listRowInsets(Self.rowInsets)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            case .content:
                contentRows(feed: feed, entries: entries, rows: rows)
            case .empty, .failed, .signedOut:
                LedgerInlineState(phase: feed.phase, feed: feed, filters: input.filtersAction)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background { style.look.background.ignoresSafeArea() }
        .refreshable { [weak source = feed.source, surrounding = feed.surroundingRefresh] in
            await ListFeed.refresh(source: source, surrounding: surrounding)
        }
        .onScrollPhaseChange { _, phase in
            if phase.isScrolling {
                prefetcher.scrolled { if feed.findText.isEmpty { feed.loadNextPageAhead() } }
            }
        }
        .ledgerRowDialogs($dialog, actions: input.actions)
        .onChange(of: style.showsCover) { _, showsCover in
            if !showsCover { prefetcher.stop() }
        }
        .onDisappear { prefetcher.stop() }
    }

    @ViewBuilder
    private func contentRows(feed: ListFeed, entries: [GalleryEntry], rows: LedgerRows) -> some View {
        let isFinding = !feed.findText.isEmpty
        if isFinding, entries.isEmpty {
            ListFindEmptyState(query: feed.findText) { feed.findText = "" }
                .frame(maxWidth: .infinity, minHeight: 320)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else {
            if layout.sections.isEmpty {
                ForEach(entries) { entry in row(entry, rank: nil, rows: rows) }
            } else {
                ForEach(layout.sections) { section in
                    LedgerHeadingRow(title: section.title, look: style.look)
                        .listRowInsets(Self.headingInsets)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    if let baseRank = section.baseRank {
                        ForEach(LedgerRankedSlice(entries: entries[section.rows], baseRank: baseRank)) { item in
                            row(item.entry, rank: item.rank, rows: rows)
                        }
                    } else {
                        ForEach(entries[section.rows]) { entry in row(entry, rank: nil, rows: rows) }
                    }
                }
            }
            if !isFinding {
                LedgerListFooter(feed: feed, style: style)
                    .loadsNextPage(of: feed)
                    .listRowInsets(Self.rowInsets)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
    }

    /// Does not read `actions.favoriteFolder(of:)` here; titles-only favorites delegate observation
    /// to a leaf swatch inside `LedgerGalleryRow` so toggling a favorite never invalidates the list.
    private func row(_ entry: GalleryEntry, rank: Int?, rows: LedgerRows) -> some View {
        let actions = input.actions
        let isSelected = entry.id == rows.selectedID
        return Button { openGallery(entry.gallery) } label: {
            LedgerGalleryRow(
                entry: entry, rank: rank, ageKind: rows.kind.age, isSpoken: rows.isSpoken,
                folderActions: rows.kind.marksFolders && !style.showsCover ? actions : nil,
                style: style, cache: cache, cacheRevision: rows.cacheRevision
            )
            .equatable()
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .listRowInsets(Self.rowInsets)
        .alignmentGuide(.listRowSeparatorLeading) { _ in rows.textInset }
        .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] + LedgerGalleryRow.trailingInset }
        .listRowBackground(isSelected ? tint.opacity(0.11) : style.look.background)
        .swipeActions(edge: .trailing, allowsFullSwipe: rows.kind.swipe != .folder) {
            LedgerSwipeActions(entry: entry, actions: actions, form: rows.kind.swipe) { dialog = $0 }
        }
        .galleryContextMenu(entry, actions: actions, offersMove: rows.kind.marksFolders)
        .onAppear { prefetcher.appeared(entry.id) }
    }
}

private struct LedgerRows {
    let kind: LedgerListKind
    let textInset: CGFloat
    let selectedID: String?
    let isSpoken: Bool
    let cacheRevision: Int
}

private nonisolated struct LedgerListKind: Equatable {
    var grouping: LedgerGrouping
    var age: ListRowCache.AgeKind
    var swipe: LedgerSwipeActions.Form
    var marksFolders: Bool

    init(_ context: ListContext) {
        switch context.kind {
        case .place(.frontpage), .place(.watched), .search, .scopedSearch(.watched, _), .scopedSearch(.everywhere, _):
            grouping = .days(.posted)
            age = .posted
            swipe = .ordinary
            marksFolders = false
        case .place(.history):
            grouping = .days(.opened)
            age = .opened
            swipe = .ordinary
            marksFolders = false
        case .place(.toplists):
            grouping = .pages
            age = .posted
            swipe = .ordinary
            marksFolders = false
        case .folder, .scopedSearch(.favorites, _), .place(.favorites):
            grouping = .none
            age = .added
            swipe = .folder
            marksFolders = true
        case .place(.popular):
            grouping = .none
            age = .posted
            swipe = .ordinary
            marksFolders = false
        }
    }
}

private struct LedgerListFooter: View {
    let feed: ListFeed
    let style: LedgerRowStyle

    var body: some View {
        switch feed.footer {
        case .loading:
            LedgerSkeletonRow(style: style)
        case .more:
            Color.clear.frame(height: Tokens.Spacing.small)
        case .failed:
            ListLoadMoreFailedRow { feed.retryNextPage() }
        case .end:
            Text(L10n.Localizable.List.end)
                .font(.footnote)
                .foregroundStyle(style.look.tertiaryLabel)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }
}

// MARK: - Section Layout

private nonisolated enum LedgerGrouping: Equatable {
    case none
    case days(DaySections.Order)
    case pages
}

private nonisolated struct LedgerSection: Identifiable, Equatable {
    enum SectionID: Hashable, Sendable {
        case day(Date, occurrence: Int)
        case page(Int)
    }

    let id: SectionID
    let title: String
    let rows: Range<Int>
    /// 1-based rank of `rows.lowerBound` for `.pages` sections; `nil` for unranked sections.
    /// Stores only the range and base rank so live `entries[index]` updates are never stale.
    let baseRank: Int?
}

/// Zero-copy `RandomAccessCollection` pairing live entries in a page range with their 1-based ranks.
private nonisolated struct LedgerRankedSlice: RandomAccessCollection {
    struct Element: Identifiable {
        let entry: GalleryEntry
        let rank: Int
        var id: String { entry.id }
    }

    let entries: ArraySlice<GalleryEntry>
    let baseRank: Int

    var startIndex: Int { entries.startIndex }
    var endIndex: Int { entries.endIndex }

    subscript(position: Int) -> Element {
        Element(entry: entries[position], rank: baseRank + position - entries.startIndex)
    }
}

private final class LedgerListLayout {
    private struct Key: Equatable {
        let count: Int
        let firstID: String?
        let lastID: String?
        let grouping: LedgerGrouping
        let pageStarts: [PageStart]
        let calendar: Calendar
        let today: Date?
    }

    private(set) var sections: [LedgerSection] = []
    private var key: Key?
    private var days = DaySections()

    func update(
        _ entries: [GalleryEntry], grouping: LedgerGrouping, pageStarts: [PageStart], cache: ListRowCache,
        calendar: Calendar = .autoupdatingCurrent
    ) {
        let today: Date? = if case .days = grouping { calendar.startOfDay(for: .now) } else { nil }
        let next = Key(
            count: entries.count, firstID: entries.first?.id, lastID: entries.last?.id, grouping: grouping,
            pageStarts: grouping == .pages ? pageStarts : [], calendar: calendar, today: today
        )
        guard next != key else { return }
        if key?.firstID != next.firstID { cache.resetEntries() }
        key = next
        switch grouping {
        case .none:
            sections = []
        case .days(let order):
            days.update(with: entries, by: order, calendar: calendar)
            var seen: [Date: Int] = [:]
            sections = days.sections.map { section in
                let occurrence = seen[section.day, default: 0]
                seen[section.day] = occurrence + 1
                return LedgerSection(
                    id: .day(section.day, occurrence: occurrence),
                    title: cache.dayTitle(for: section.day, calendar: calendar),
                    rows: section.rows, baseRank: nil
                )
            }
        case .pages:
            sections = Self.pageSections(entries, starts: pageStarts)
        }
        if sections.first?.rows.lowerBound != 0 || sections.last?.rows.upperBound != entries.count
            || zip(sections, sections.dropFirst()).contains(where: { $0.rows.upperBound != $1.rows.lowerBound }) {
            sections = []
        }
    }

    private static func pageSections(_ entries: [GalleryEntry], starts: [PageStart]) -> [LedgerSection] {
        let pageSize = RankedPages.pageSize(of: starts)
        return starts.enumerated().compactMap { offset, start in
            let end = offset + 1 < starts.count ? starts[offset + 1].index : entries.count
            guard start.index < end, end <= entries.count else { return nil }
            let base = RankedPages.firstRank(ofPage: start.page, pageSize: pageSize)
            return LedgerSection(
                id: .page(start.page), title: L10n.Localizable.List.Page.divider(start.page),
                rows: start.index..<end, baseRank: base
            )
        }
    }
}
