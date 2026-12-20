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
                }
            }
        }
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.bottom, for: .alignment)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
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
    var isHighlighted = false

    func makeBody(configuration: Configuration) -> some View {
        WallSearchRowBody(label: configuration.label, isHighlighted: isHighlighted, isPressed: configuration.isPressed)
    }
}

private struct WallSearchRowBody<Content: View>: View {
    let label: Content
    let isHighlighted: Bool
    let isPressed: Bool
    @Environment(\.look) private var look
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        label
            .padding(.horizontal, WallSearchMetrics.rowInset - WallSearchMetrics.highlightInset)
            .frame(maxWidth: .infinity, minHeight: WallSearchMetrics.rowHeight, alignment: .leading)
            .contentShape(.rect)
            .background {
                if isHighlighted || isPressed {
                    RoundedRectangle(cornerRadius: WallSearchMetrics.highlightRadius, style: .continuous)
                        .fill(isPressed ? look.fill2 : look.fill3)
                }
            }
            .padding(.horizontal, WallSearchMetrics.highlightInset)
            .overlay(alignment: .top) {
                if !isHighlighted {
                    Rectangle()
                        .fill(look.separator)
                        .frame(height: 1 / displayScale)
                        .padding(.horizontal, WallSearchMetrics.rowInset)
                }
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
                EditLink(action: model.root.showQuickSearch)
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
    @Environment(\.searchFieldController) private var field
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let newestFirst = model.root.historyKeywords.prefix(sizeClass == .regular ? 20 : 10)
        if !newestFirst.isEmpty {
            WallSearchHeading(title: L10n.Localizable.Search.Group.recent) {
                Button(L10n.Localizable.ConfirmationDialog.Button.clear) {
                    Task { await model.clearRecentSearches() }
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            ForEach(newestFirst.reversed(), id: \.self) { keyword in
                WallRecentSearchRow(keyword: keyword) {
                    field.search(keyword)
                } remove: {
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
    @Environment(\.searchFieldController) private var field

    var body: some View {
        let rows = TagSuggestionRowContent.rows(for: model.suggestions.suggestions)
        let bottomUp = Array(rows.enumerated().reversed())
        ForEach(bottomUp, id: \.element.id) { ranked in
            Button { field.accept(ranked.element.item) } label: {
                TagSuggestionRow(row: ranked.element, leadWidth: WallSearchMetrics.leadWidth).equatable()
            }
            .buttonStyle(WallSearchRowStyle(isHighlighted: ranked.offset == 0))
            .accessibilitySortPriority(Double(rows.count - ranked.offset))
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
        let text = summary.shortText
        let symbol = summary.isDefault ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill"
        Button(action: open) {
            SearchColumns(leadWidth: WallSearchMetrics.leadWidth) {
                Image(systemName: symbol).font(.subheadline).foregroundStyle(look.secondaryLabel)
            } main: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n.Localizable.ToolbarItem.Button.filters).foregroundStyle(look.label).layoutPriority(1)
                    Spacer(minLength: 0)
                    Text(text).font(.subheadline).foregroundStyle(look.secondaryLabel)
                }
            }
        }
        .buttonStyle(WallSearchRowStyle())
        .accessibilityLabel(L10n.Localizable.ToolbarItem.Button.filters)
        .accessibilityValue(text)
    }
}
