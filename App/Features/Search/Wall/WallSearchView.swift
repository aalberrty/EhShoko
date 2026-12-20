import EhCore
import EhFeatures
import EhModels
import SwiftUI

/// Wall's search surface: bottom-anchored stack over a translucent material backdrop, with
/// best suggestions and newest recent searches nearest the thumb.
struct WallSearchView: View {
    let model: SearchSurfaceModel

    @Environment(\.searchSurfacePresentation) private var presentation
    @Environment(\.searchFieldController) private var field
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency

    var body: some View {
        WallSearchStack(model: model)
            .navigationTitle(L10n.Localizable.SearchView.Title.search)
            .navigationBarTitleDisplayMode(.inline)
            .containerBackground(backdrop, for: .navigation)
            .searchFieldBar {
                SearchFieldCapsule {
                    SearchScopeMenu(model: model)
                } field: {
                    TagSearchField(model: model, prompt: model.scope.localizedPrompt, tokenStyle: .grey)
                }
                if presentation.canClose {
                    SearchFieldCircleButton(systemImage: "xmark", title: L10n.Localizable.Common.close) {
                        field.close()
                    }
                }
            }
            .legacyBottomBarFade(presentation.canClose ? .hidden : .automatic)
            .searchSurfaceDrawsClose()
    }

    private var backdrop: AnyShapeStyle {
        guard presentation.canClose else { return AnyShapeStyle(look.background) }
        return reducesTransparency ? AnyShapeStyle(look.surface) : AnyShapeStyle(.ultraThinMaterial)
    }
}

private struct WallSearchStack: View {
    let model: SearchSurfaceModel

    var body: some View {
        let isTyping = model.isTyping
        ScrollView {
            LazyVStack(spacing: 0) {
                if !isTyping { WallRecentlySeen(model: model) }
                WallQuickSearches(model: model, isTyping: isTyping)
                WallSearchFiltersRow(model: model)
                if isTyping {
                    WallSearchSuggestions(model: model)
                } else {
                    WallRecentSearches(model: model)
                    if hasNothingToShow {
                        SearchHint().padding(.bottom, 20)
                    }
                }
            }
            .animation(.smooth(duration: 0.22), value: model.root.historyKeywords)
        }
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
    }

    private var hasNothingToShow: Bool {
        let root = model.root
        return root.quickSearchWords.isEmpty && root.historyKeywords.isEmpty && root.recentGalleries.isEmpty
    }
}

private nonisolated enum WallSearchMetrics {
    static let rowInset: CGFloat = 20
    static let highlightInset: CGFloat = 8
    static let highlightRadius: CGFloat = 16
    static let rowHeight: CGFloat = 48
    static let leadWidth: CGFloat = 70
}

private struct WallSearchHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var link: Trailing
    @Environment(\.look) private var look

    private var hasLink: Bool { Trailing.self != EmptyView.self }

    var body: some View {
        SearchHeadingLine {
            Text(title)
                .font(.footnote.bold())
                .tracking(0.5)
                .textCase(.uppercase)
                .foregroundStyle(look.secondaryLabel)
        } link: {
            link.font(.footnote.weight(.semibold))
        }
        .frame(maxWidth: .infinity, minHeight: hasLink ? 44 : 30, alignment: .bottomLeading)
        .padding(.horizontal, WallSearchMetrics.rowInset)
        .padding(.top, hasLink ? 6 : 14)
        .padding(.bottom, hasLink ? 0 : 8)
    }
}

private extension WallSearchHeading where Trailing == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

private struct WallSearchRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        WallSearchRowBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct WallSearchRowBody<Content: View>: View {
    let label: Content
    let isPressed: Bool
    @Environment(\.look) private var look
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        label
            .padding(.horizontal, WallSearchMetrics.rowInset - WallSearchMetrics.highlightInset)
            .frame(maxWidth: .infinity, minHeight: WallSearchMetrics.rowHeight, alignment: .leading)
            .contentShape(.rect)
            .background {
                if isPressed {
                    RoundedRectangle(cornerRadius: WallSearchMetrics.highlightRadius, style: .continuous)
                        .fill(look.fill2)
                }
            }
            .padding(.horizontal, WallSearchMetrics.highlightInset)
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(look.separator)
                    .frame(height: 1 / displayScale)
                    .padding(.horizontal, WallSearchMetrics.rowInset)
            }
    }
}

// MARK: - Groups & Suggestions

private struct WallQuickSearches: View {
    let model: SearchSurfaceModel
    let isTyping: Bool
    @Environment(\.look) private var look

    var body: some View {
        let keywords = model.root.quickSearchKeywords
        if !keywords.isEmpty || !isTyping {
            WallSearchHeading(title: L10n.Localizable.SearchView.Section.Title.quickSearch) {
                Group {
                    if keywords.isEmpty {
                        Button(L10n.Localizable.Common.add, action: model.root.showQuickSearch)
                    } else {
                        EditLink(action: model.root.showQuickSearch)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
        }
        if !keywords.isEmpty {
            QuickSearchChips(keywords: keywords, height: 36, ground: look.fill3, margin: 16)
                .padding(.top, 4)
                .padding(.bottom, 10)
        }
    }
}

private struct WallRecentSearches: View {
    let model: SearchSurfaceModel
    @State private var removals = 0
    @Environment(\.searchFieldController) private var field
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let newestFirst = model.root.historyKeywords.prefix(sizeClass == .regular ? 20 : 10)
        if !newestFirst.isEmpty {
            WallSearchHeading(title: L10n.Localizable.Search.Group.recent) {
                SearchRecentClearButton(model: model)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                    .sensoryFeedback(.impact(weight: .light), trigger: removals)
            }
            ForEach(newestFirst.reversed(), id: \.self) { keyword in
                WallRecentSearchRow(keyword: keyword) {
                    field.search(keyword)
                } remove: {
                    removals += 1
                    Task { await model.removeRecentSearch(keyword) }
                }
            }
        }
    }
}

private struct WallRecentSearchRow: View {
    let keyword: String
    let search: () -> Void
    let remove: () -> Void
    @Environment(\.look) private var look

    var body: some View {
        Button(action: search) {
            SearchColumns(leadWidth: WallSearchMetrics.leadWidth) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.subheadline)
                    .foregroundStyle(look.secondaryLabel)
                    .accessibilityHidden(true)
            } main: {
                Text(keyword)
                    .lookSyntaxDesign()
                    .foregroundStyle(look.label)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.trailing, 32)
        }
        .buttonStyle(WallSearchRowStyle())
        .overlay(alignment: .trailing) {
            Button(action: remove) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(look.tertiaryLabel)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.trailing, WallSearchMetrics.rowInset - 14)
            .accessibilityLabel(L10n.Localizable.ConfirmationDialog.Button.remove)
        }
    }
}

private struct WallRecentlySeen: View {
    let model: SearchSurfaceModel

    var body: some View {
        let galleries = model.root.recentGalleries
        if !galleries.isEmpty {
            WallSearchHeading(title: L10n.Localizable.SearchView.Section.Title.recentlySeen)
            RecentlySeenCovers(galleries: galleries).padding(.bottom, 6)
        }
    }
}

private struct WallSearchSuggestions: View {
    let model: SearchSurfaceModel
    @State private var rowsCache = TagSuggestionRowsCache()
    @State private var accepts = 0
    @Environment(\.searchFieldController) private var field

    var body: some View {
        let rows = rowsCache.rows(for: model.suggestions.suggestions)
        let bottomUp = Array(rows.enumerated().reversed())
        ForEach(bottomUp, id: \.element.id) { ranked in
            Button {
                accepts += 1
                field.accept(ranked.element.item)
            } label: {
                TagSuggestionRow(row: ranked.element, leadWidth: WallSearchMetrics.leadWidth).equatable()
            }
            .buttonStyle(WallSearchRowStyle())
            .accessibilitySortPriority(Double(rows.count - ranked.offset))
        }
        SearchTitlesButton(model: model)
            .labelStyle(WallSearchTitlesLabelStyle())
            .buttonStyle(WallSearchRowStyle())
            .sensoryFeedback(.impact(weight: .light), trigger: accepts)
    }
}

private struct WallSearchTitlesLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        WallSearchTitlesLabel(icon: configuration.icon, title: configuration.title)
    }
}

private struct WallSearchTitlesLabel<Icon: View, Title: View>: View {
    let icon: Icon
    let title: Title
    @Environment(\.look) private var look

    var body: some View {
        SearchColumns(leadWidth: WallSearchMetrics.leadWidth) {
            icon.font(.subheadline).foregroundStyle(look.secondaryLabel)
        } main: {
            title.foregroundStyle(look.label)
        }
    }
}

private struct WallSearchFiltersRow: View {
    let model: SearchSurfaceModel

    var body: some View {
        if let range = model.scope.filterRange {
            WallSearchFiltersButton(range: range, open: model.root.showFilters)
        }
    }
}

private struct WallSearchFiltersButton: View {
    let range: FilterRange
    let open: () -> Void
    @Environment(FilterStore.self) private var filterStore
    @Environment(\.look) private var look

    var body: some View {
        let summary = FilterSummary(filterStore[range])
        let symbol = summary.isDefault ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill"
        Button(action: open) {
            SearchColumns(leadWidth: WallSearchMetrics.leadWidth) {
                Image(systemName: symbol).font(.subheadline).foregroundStyle(look.secondaryLabel)
            } main: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.Localizable.ToolbarItem.Button.filters).foregroundStyle(look.label).layoutPriority(1)
                    Spacer(minLength: 0)
                    if !summary.isDefault {
                        Text(summary.shortText).font(.subheadline).foregroundStyle(look.secondaryLabel)
                    }
                }
            }
        }
        .buttonStyle(WallSearchRowStyle())
        .accessibilityLabel(L10n.Localizable.ToolbarItem.Button.filters)
        .accessibilityValue(summary.isDefault ? "" : summary.shortText)
    }
}
