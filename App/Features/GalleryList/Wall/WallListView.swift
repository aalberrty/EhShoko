import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Wall's cover grid across three densities (Large/Medium/Small), pinch or menu switchable
/// while keeping the top row anchored in place.
struct WallListView<Header: View>: View {
    let input: ListDesignInput
    @ViewBuilder var header: Header

    @State private var cache = ListRowCache()
    @State private var prefetcher = ListPrefetcher()
    @State private var tracker = WallListTracker()
    @State private var rankedPages = RankedPagesCache()
    @State private var hintBox = WallDensityHintBox()
    @State private var position = ScrollPosition()
    @State private var density: WallDensity?
    @State private var densitySteps = 0
    @State private var densityBounds = 0
    @State private var cue = WallDensityCue.rest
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
    @Environment(\.displayScale) private var displayScale
    @Environment(\.chrome) private var chrome
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let density = density ?? settings.wallDensity
        content(density)
            .overlay(alignment: .top) { WallDensityHintView(box: hintBox) }
            .modifier(WallListChrome(input: input, density: density, ownFolder: input.ownFolder(hasHeader: hasHeader)) {
                setDensity($0, from: density)
            })
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { new in
                width = displayScale > 0 ? (new * displayScale).rounded() / displayScale : new
            }
            .onChange(of: settings.wallDensity) { old, new in
                guard tracker.isOnScreen else { return }
                setDensity(new, from: self.density ?? old, announces: false)
            }
            .onAppear {
                tracker.isOnScreen = true
                if let own = self.density {
                    setDensity(settings.wallDensity, from: own, announces: false)
                } else {
                    self.density = settings.wallDensity
                }
            }
            .onDisappear {
                tracker.isOnScreen = false
                hintBox.clear()
                prefetcher.stop()
            }
            .sensoryFeedback(.impact(flexibility: .rigid), trigger: densitySteps)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: densityBounds)
    }

    @ViewBuilder
    private func content(_ density: WallDensity) -> some View {
        if input.feed.phase.replacesList, !hasHeader {
            WallListState(input: input)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(look.background)
        } else if width > 0 {
            let layout = layout(for: density)
            let _ = (prefetcher.batch = max(24, layout.columns * 6))
            WallListGrid(
                input: input, header: header, style: style(layout), layout: layout, pages: pages,
                primary: headerPrimary, cue: cue,
                prefetcher: prefetcher, tracker: tracker, position: $position
            ) { direction in
                if let next = density.stepped(direction) {
                    setDensity(next, from: density)
                } else {
                    densityBounds += 1
                }
            }
            .accessibilityZoomAction { action in
                if let next = density.stepped(action.direction == .zoomIn ? 1 : -1) {
                    setDensity(next, from: density)
                } else {
                    densityBounds += 1
                }
            }
        } else {
            look.background
        }
    }

    private var hasHeader: Bool { !(Header.self is EmptyView.Type) }
    private var isRanked: Bool { input.context.kind == .place(.toplists) }
    private var showsTags: Bool { settings.showsTagsInList }

    private var pages: RankedPages? {
        let feed = input.feed
        guard isRanked, feed.phase == .content, !(feed.entries.isEmpty && !feed.findText.isEmpty) else { return nil }
        return rankedPages.pages(for: feed.entries, pageStarts: feed.pageStarts, findText: feed.findText)
    }

    private var headerPrimary: ListPrimaryControl? {
        guard input.context.drawsHeadingLine, !chrome.barHoldsPrimaryControl else { return nil }
        switch input.feed.phase {
        case .signedOut, .failed: return nil
        case .loading, .empty, .content: return input.controls.primary
        }
    }

    private func layout(for density: WallDensity) -> WallGridLayout {
        let facts = Self.facts(for: input.context.kind)
        cache.prepare(ListRowCache.Inputs(
            look: look, tint: tint, typeSize: typeSize, legibilityWeight: legibilityWeight,
            translations: settings.translatesTags ? tagTranslations : nil,
            translationRevision: settings.translatesTags ? tagTranslations?.revision ?? 0 : 0,
            favoriteCategories: facts == .favorites ? userStore?.favoriteCategories : nil
        ))
        return WallGridLayout(
            width: width, density: density,
            captionHeight: cache.gridMetrics.captionHeight(for: density, showsTags: showsTags),
            usesLargeText: typeSize.isAccessibilitySize, displayScale: displayScale
        )
    }

    private func style(_ layout: WallGridLayout) -> WallCellStyle {
        WallCellStyle(
            density: layout.density, coverHeight: layout.coverHeight, captionHeight: layout.captionHeight,
            rowSpacing: layout.rowSpacing, facts: Self.facts(for: input.context.kind),
            tagLimit: layout.density == .large && showsTags ? tagsThatFit(layout) : 0,
            isDimmed: input.feed.staleError?.isNetworkError == true, isSpoken: ListSpokenRows.isOn(isVoiceOverOn),
            zoom: zoomNamespace ?? localZoom, cache: cache, cacheRevision: cache.revision
        )
    }

    private func tagsThatFit(_ layout: WallGridLayout) -> Int {
        let setting = settings.listTagsNumberMaximum
        let cap = setting > 0 ? min(setting, 3) : 3
        return min(cap, max(Int((layout.cellWidth / cache.gridMetrics.chipWidth).rounded(.up)), 1))
    }

    private static func facts(for kind: ListKind) -> WallCellStyle.Facts {
        switch kind {
        case .folder, .scopedSearch(.favorites, _): .favorites
        case .place(.history): .history
        default: .standard
        }
    }

    private func map(for density: WallDensity) -> WallGridMap {
        WallGridMap(
            layout: layout(for: density), sections: pages?.sections ?? [input.feed.entries.count],
            top: tracker.cellsTop, dividerHeight: cache.gridMetrics.dividerHeight
        )
    }

    private func setDensity(_ next: WallDensity, from current: WallDensity, announces: Bool = true) {
        guard next != current else { return }
        let old = map(for: current)
        let new = map(for: next)
        let kept = tracker.kept(in: old)
        let change = old.offset(keeping: kept?.anchor, from: kept?.offset ?? tracker.offset, in: new)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            density = next
            if change.anchor != nil { position.scrollTo(y: change.offset) }
            cue = WallDensityCue(from: old.layout, to: new.layout, moves: !reduceMotion)
        }
        tracker.keep(change.anchor, at: change.offset, in: new)
        Task { cue = .rest }
        if settings.wallDensity != next { settings.wallDensity = next }
        guard announces else { return }
        densitySteps += 1
        let columns = Dictionary(uniqueKeysWithValues: WallDensity.allCases.map {
            ($0, WallGridLayout.columns(width: width, density: $0, usesLargeText: typeSize.isAccessibilitySize))
        })
        let shown = hintBox.show(density: next, columns: columns)
        AccessibilityNotification.Announcement(shown.announcement).post()
    }
}

// MARK: - Grid & Paged Window

private struct WallListGrid<Header: View>: View {
    let input: ListDesignInput
    let header: Header
    let style: WallCellStyle
    let layout: WallGridLayout
    let pages: RankedPages?
    let primary: ListPrimaryControl?
    let cue: WallDensityCue
    let prefetcher: ListPrefetcher
    let tracker: WallListTracker
    @Binding var position: ScrollPosition
    let step: (Int) -> Void

    @State private var lastDrawn = ListPageSpans.Drawn()
    @Environment(StackRouter.self) private var stack
    @Environment(\.openGallery) private var openGallery
    @Environment(\.look) private var look

    private static var stateHeight: CGFloat { 360 }

    var body: some View {
        let selectedID = stack.sideGallery?.gid
        if let pages {
            let spans = ListPageSpans(
                pages: pages.sections, columns: layout.columns, rowHeight: layout.pitch,
                dividerHeight: style.cache.gridMetrics.dividerHeight
            )
            scroll(pages: spans) { numbered(pages, spans: spans, selectedID: selectedID) }
        } else {
            scroll(pages: nil) { plain(input.feed.entries, phase: input.feed.phase, selectedID: selectedID) }
        }
    }

    private func scroll(pages: ListPageSpans?, @ViewBuilder content: () -> some View) -> some View {
        let feed = input.feed
        let entries = feed.entries
        let stepSize = max(layout.pitch / 2, 44)
        let targetOffset = tracker.pendingKeptOffset
        return ScrollView {
            content()
                .transaction(value: ListEntriesKey(entries)) { $0.animation = nil }
                .background { ScrollViewPinch(onStep: step) }
        }
        .scrollPosition($position)
        .animation(.snappy(duration: 0.25)) { $0.scaleEffect(cue.scale).opacity(cue.opacity) }
        .onScrollGeometryChange(for: WallScrollSample.self) { geometry in
            let place = WallListTracker.Place(geometry)
            return WallScrollSample(
                bucket: pages == nil ? 0 : Int((place.offset / stepSize).rounded()),
                topInset: Int(place.topInset.rounded()),
                height: Int(place.height.rounded()),
                end: pages == nil ? ListEndWatch.sample(geometry) : .away,
                atTarget: targetOffset.map { abs(place.offset - $0) < 1 } ?? false,
                place: place
            )
        } action: { _, sample in
            tracker.moved(to: sample.place)
            guard let pages else {
                if feed.findText.isEmpty, tracker.end.isReached(sample.end) { feed.loadNextPageAhead() }
                return
            }
            let drawn = tracker.drawn(of: pages)
            if drawn != lastDrawn { lastDrawn = drawn }
        }
        .onScrollPhaseChange { [tracker] _, phase, context in
            tracker.moved(to: WallListTracker.Place(context.geometry))
            if phase == .interacting || phase == .decelerating { tracker.forget() }
        }
        .background(look.background)
        .refreshable { [weak source = feed.source, surrounding = feed.surroundingRefresh] in
            await ListFeed.refresh(source: source, surrounding: surrounding)
        }
        .onChange(of: ListEntriesKey(entries), initial: true) { old, new in
            if old.first != new.first || new.count < old.count { tracker.end.reset() }
            prefetcher.update(entries)
            tracker.forget()
        }
        .onChange(of: ListFeedIdentityKey(feed, entries: entries)) { _, _ in
            tracker.end.reset()
            style.cache.resetEntries()
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: layout.columnSpacing, alignment: .top), count: layout.columns)
    }

    private var top: some View {
        WallListTop(input: input, primary: primary)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("WallListGrid")).maxY } action: { [tracker] in
                tracker.cellsTop = $0
            }
    }

    private func plain(_ entries: [GalleryEntry], phase: ListFeed.Phase, selectedID: String?) -> some View {
        let isFinding = !input.feed.findText.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 0) {
                top
                if phase == .content, isFinding, entries.isEmpty {
                    ListFindEmptyState(query: input.feed.findText) { input.feed.findText = "" }
                        .statusActionForm(.filled)
                        .frame(maxWidth: .infinity, minHeight: Self.stateHeight)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                        switch phase {
                        case .loading:
                            placeholders(layout.columns * Self.placeholderRows(layout.density))
                        case .content:
                            cells(entries[...], selectedID: selectedID)
                            if input.feed.footer == .loading, !isFinding {
                                let trailing = (layout.columns - entries.count % layout.columns) % layout.columns
                                placeholders(trailing + layout.columns)
                            }
                        case .signedOut, .empty, .failed:
                            EmptyView()
                        }
                    }
                    .id(WallArrangement(layout))
                    LazyVStack(spacing: 0) { footer(phase) }
                        .frame(minHeight: Self.footerMinimum(phase, isFinding: isFinding), alignment: .top)
                }
            }
            .padding(.horizontal, WallGridLayout.margin)
        }
        .coordinateSpace(.named("WallListGrid"))
    }

    private func numbered(_ pages: RankedPages, spans: ListPageSpans, selectedID: String?) -> some View {
        let drawn = tracker.drawn(of: spans)
        let last = lastDrawn
        let isFinding = !input.feed.findText.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: 0) {
                top
                page(pages.first, number: nil, index: 0, of: spans, drawn: drawn, selectedID: selectedID)
                ForEach(pages.later) { later in
                    page(
                        later.rows, number: later.number, index: later.index,
                        of: spans, drawn: drawn, selectedID: selectedID
                    )
                }
                if !isFinding, input.feed.footer == .loading {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 0) { placeholders(layout.columns) }
                }
                if !isFinding, drawn.asksForMore, input.feed.footer != .failed {
                    Color.clear.frame(height: 0).loadsNextPage(of: input.feed)
                }
                if !isFinding {
                    LazyVStack(spacing: 0) { footer(.content) }
                        .frame(minHeight: ListFooter.minimumHeight, alignment: .top)
                }
            }
            .padding(.horizontal, WallGridLayout.margin)
        }
        .coordinateSpace(.named("WallListGrid"))
        .transaction(value: drawn.pages) { $0.animation = nil }
        .onChange(of: drawn) { _, drawn in
            if drawn != last { lastDrawn = drawn }
        }
    }

    private func page(
        _ rows: ArraySlice<RankedEntry>, number: Int?, index: Int,
        of spans: ListPageSpans, drawn: ListPageSpans.Drawn, selectedID: String?
    ) -> some View {
        WallListPage(
            rows: rows, number: number, isNear: drawn.pages.contains(index), height: spans.height(ofPage: index),
            dividerHeight: spans.dividerHeight, layout: layout, style: style, selectedID: selectedID,
            actions: input.actions, prefetcher: prefetcher
        )
        .equatable()
    }

    private static func placeholderRows(_ density: WallDensity) -> Int {
        switch density {
        case .large: 3
        case .medium: 4
        case .small: 7
        }
    }

    private func placeholders(_ count: Int) -> some View {
        ForEach(0..<count, id: \.self) { _ in WallPlaceholderCell(style: style) }
    }

    private func cells(_ entries: ArraySlice<GalleryEntry>, selectedID: String?) -> some View {
        let offersMove = input.context.signInKind == .favorites
        return ForEach(entries) { entry in
            Button { openGallery(entry.gallery) } label: {
                WallCoverCell(entry: entry, isSelected: entry.id == selectedID, style: style).equatable()
                    .contentShape(.rect)
            }
            .buttonStyle(.cardPress)
            .galleryContextMenu(entry, actions: input.actions, offersMove: offersMove)
            .onAppear { prefetcher.appeared(entry.id) }
        }
    }

    private static func footerMinimum(_ phase: ListFeed.Phase, isFinding: Bool) -> CGFloat {
        switch phase {
        case .content: isFinding ? 0 : ListFooter.minimumHeight
        case .signedOut, .empty, .failed: stateHeight
        case .loading: 0
        }
    }

    @ViewBuilder
    private func footer(_ phase: ListFeed.Phase) -> some View {
        switch phase {
        case .content:
            if input.feed.findText.isEmpty { ListFooter(feed: input.feed, showsProgress: false) }
        case .signedOut, .empty, .failed:
            WallListState(input: input)
                .statusActionForm(.filled)
                .frame(maxWidth: .infinity, minHeight: Self.stateHeight)
        case .loading:
            EmptyView()
        }
    }
}

private struct WallListPage: View, Equatable {
    let rows: ArraySlice<RankedEntry>
    let number: Int?
    let isNear: Bool
    let height: CGFloat
    let dividerHeight: CGFloat
    let layout: WallGridLayout
    let style: WallCellStyle
    let selectedID: String?
    let actions: GalleryActionsModel
    let prefetcher: ListPrefetcher

    @Environment(\.openGallery) private var openGallery

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isNear == rhs.isNear && lhs.number == rhs.number && lhs.height == rhs.height
            && lhs.dividerHeight == rhs.dividerHeight && lhs.layout == rhs.layout && lhs.style == rhs.style
            && lhs.selectedID == rhs.selectedID && lhs.rows == rhs.rows
    }

    var body: some View {
        if isNear {
            let width = CGFloat(layout.columns) * layout.cellWidth
                + CGFloat(layout.columns - 1) * layout.columnSpacing
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: layout.columnSpacing, alignment: .top),
                count: layout.columns
            )
            VStack(alignment: .leading, spacing: 0) {
                if let number {
                    ListPageDivider(page: number)
                        .padding(.horizontal, 6)
                        .frame(height: dividerHeight)
                        .spokenOnlyOnScreen()
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        Button { openGallery(row.entry.gallery) } label: {
                            WallCoverCell(
                                entry: row.entry, rank: row.rank, isSelected: row.id == selectedID, style: style
                            )
                            .equatable()
                            .contentShape(.rect)
                        }
                        .buttonStyle(.cardPress)
                        .galleryContextMenu(row.entry, actions: actions)
                        .onAppear { prefetcher.appeared(row.id) }
                    }
                }
                .frame(width: width, height: height, alignment: .top)
                .id(WallArrangement(layout))
            }
        } else {
            Color.clear.frame(height: height + (number == nil ? 0 : dividerHeight))
        }
    }
}
