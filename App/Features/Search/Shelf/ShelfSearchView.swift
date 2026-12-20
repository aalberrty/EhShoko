import EhFeatures
import SwiftUI
import UIKit

/// Shelf's search surface: segmented scopes in the top bar, quick/recent/recently seen idle
/// groups, tag suggestions while typing, and bottom field bar between Filters and Clear.
struct ShelfSearchView: View {
    let model: SearchSurfaceModel

    @State private var notice: HUDConfiguration?
    @State private var refusedCount = 0
    @Environment(\.look) private var look

    var body: some View {
        ShelfSearchList(model: model)
            .background(look.background)
            .navigationTitle(L10n.Localizable.SearchView.Title.search)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ShelfSearchScopes(model: model) {
                        refusedCount += 1
                        notice = .symbol("person.crop.circle", title: L10n.Localizable.Search.Scope.signin)
                    }
                }
            }
            .searchFieldBar {
                SearchFiltersButton(model: model)
                SearchFieldCapsule {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(look.secondaryLabel)
                        .accessibilityHidden(true)
                } field: {
                    TagSearchField(
                        model: model, prompt: model.scope.localizedPrompt, tokenStyle: .tint, showsClearButton: false
                    )
                }
                ShelfSearchClearButton(model: model)
            }
            .hud($notice)
            .sensoryFeedback(.warning, trigger: refusedCount)
    }
}

private struct ShelfSearchClearButton: View {
    let model: SearchSurfaceModel
    @Environment(\.searchFieldController) private var field

    var body: some View {
        SearchFieldCircleButton(systemImage: "xmark", title: L10n.Localizable.ConfirmationDialog.Button.clear) {
            field.clear()
        }
        .disabled(model.isEmpty)
    }
}

// MARK: - List & Sections

private struct ShelfSearchList: View {
    let model: SearchSurfaceModel

    var body: some View {
        let isTyping = model.isTyping
        List {
            ShelfQuickSearches(model: model, isTyping: isTyping)
            if isTyping {
                ShelfSearchSuggestions(model: model)
            } else {
                ShelfRecentSearches(model: model)
                ShelfRecentlySeen(model: model)
                if hasNothingToShow {
                    SearchHint().shelfSearchRow()
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 0)
    }

    private var hasNothingToShow: Bool {
        let root = model.root
        return root.quickSearchWords.isEmpty && root.historyKeywords.isEmpty && root.recentGalleries.isEmpty
    }
}

private struct ShelfSearchHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder var link: Trailing
    @Environment(\.look) private var look

    private var hasLink: Bool { Trailing.self != EmptyView.self }

    var body: some View {
        SearchHeadingLine {
            Text(title)
                .font(.footnote.weight(.semibold))
                .tracking(0.3)
                .textCase(.uppercase)
                .foregroundStyle(look.secondaryLabel)
        } link: {
            link.font(.subheadline.weight(.medium))
        }
        .frame(maxWidth: .infinity, minHeight: hasLink ? 44 : 30, alignment: .leading)
        .padding(.top, hasLink ? 6 : 14)
        .shelfSearchRow()
    }
}

private extension ShelfSearchHeading where Trailing == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

private extension View {
    func shelfSearchRow(
        insets: EdgeInsets = EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 16),
        separator: SearchRowSeparator = .none
    ) -> some View {
        searchListRow(insets: insets, separator: separator)
    }

    func shelfSuggestionFrame() -> some View {
        frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).contentShape(.rect)
    }
}

private struct ShelfQuickSearches: View {
    let model: SearchSurfaceModel
    let isTyping: Bool
    @Environment(\.look) private var look

    var body: some View {
        let keywords = model.root.quickSearchKeywords
        if !keywords.isEmpty || !isTyping {
            ShelfSearchHeading(title: L10n.Localizable.SearchView.Section.Title.quickSearch) {
                if keywords.isEmpty {
                    Button(L10n.Localizable.Common.add, action: model.root.showQuickSearch)
                } else {
                    EditLink(action: model.root.showQuickSearch)
                }
            }
        }
        if !keywords.isEmpty {
            QuickSearchChips(keywords: keywords, height: 34, ground: look.surface, margin: 20)
                .shelfSearchRow(insets: EdgeInsets())
        }
    }
}

private struct ShelfRecentSearches: View {
    let model: SearchSurfaceModel
    @Environment(\.searchFieldController) private var field
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let keywords = Array(model.root.historyKeywords.prefix(sizeClass == .regular ? 20 : 10))
        if !keywords.isEmpty {
            ShelfSearchHeading(title: L10n.Localizable.Search.Group.recent) {
                SearchRecentClearButton(model: model)
            }
            ForEach(keywords, id: \.self) { keyword in
                Button { field.search(keyword) } label: { ShelfRecentSearchRow(keyword: keyword) }
                    .shelfSearchRow(separator: .row(isLast: keyword == keywords.last))
            }
            .onDelete { offsets in
                let removed = offsets.map { keywords[$0] }
                Task { for keyword in removed { await model.removeRecentSearch(keyword) } }
            }
        }
    }
}

private struct ShelfRecentSearchRow: View {
    let keyword: String
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(look.secondaryLabel)
                .accessibilityHidden(true)
            Text(keyword)
                .lookSyntaxDesign()
                .foregroundStyle(look.label)
                .lineLimit(1)
                .truncationMode(.middle)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct ShelfRecentlySeen: View {
    let model: SearchSurfaceModel

    var body: some View {
        let galleries = model.root.recentGalleries
        if !galleries.isEmpty {
            ShelfSearchHeading(title: L10n.Localizable.SearchView.Section.Title.recentlySeen)
            RecentlySeenCovers(galleries: galleries)
                .shelfSearchRow(insets: EdgeInsets(top: 4, leading: 0, bottom: 16, trailing: 0))
        }
    }
}

private struct ShelfSearchSuggestions: View {
    let model: SearchSurfaceModel
    @State private var rowsCache = TagSuggestionRowsCache()
    @State private var accepts = 0
    @Environment(\.searchFieldController) private var field
    static let leadWidth: CGFloat = 72

    var body: some View {
        let rows = rowsCache.rows(for: model.suggestions.suggestions)
        ShelfSearchHeading(title: L10n.Localizable.Search.suggestions)
            .sensoryFeedback(.impact(weight: .light), trigger: accepts)
        SearchTitlesButton(model: model)
            .labelStyle(ShelfSearchTitlesLabelStyle())
            .shelfSearchRow(separator: .row(isLast: rows.isEmpty))
        ForEach(rows) { row in
            Button {
                accepts += 1
                field.accept(row.item)
            } label: {
                TagSuggestionRow(row: row, leadWidth: Self.leadWidth).equatable().shelfSuggestionFrame()
            }
            .shelfSearchRow(separator: .row(isLast: row.id == rows.last?.id))
        }
    }
}

private struct ShelfSearchTitlesLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        ShelfSearchTitlesLabel(icon: configuration.icon, title: configuration.title)
    }
}

private struct ShelfSearchTitlesLabel<Icon: View, Title: View>: View {
    let icon: Icon
    let title: Title
    @Environment(\.look) private var look

    var body: some View {
        SearchColumns(leadWidth: ShelfSearchSuggestions.leadWidth) {
            icon.foregroundStyle(look.secondaryLabel)
        } main: {
            title.foregroundStyle(look.label)
        }
        .shelfSuggestionFrame()
    }
}

// MARK: - Segmented Scope Control

private struct ShelfSearchScopes: View {
    let model: SearchSurfaceModel
    let refused: () -> Void
    @Environment(AccountSession.self) private var account

    var body: some View {
        let _ = account.isLoggedIn
        ShelfSearchScopeControl(
            scopes: SearchScope.allCases.map {
                ShelfSearchScopeControl.Segment(
                    scope: $0, title: $0.localizedName, isAvailable: model.isAvailable($0)
                )
            },
            selection: model.scope,
            select: { model.scope = $0 },
            refused: refused
        )
    }
}

private struct ShelfSearchScopeControl: UIViewRepresentable {
    struct Segment: Equatable {
        let scope: SearchScope
        let title: String
        let isAvailable: Bool
    }

    let scopes: [Segment]
    let selection: SearchScope
    let select: (SearchScope) -> Void
    let refused: () -> Void

    private static let maximumWidth: CGFloat = 420

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl()
        control.addTarget(context.coordinator, action: #selector(Coordinator.valueChanged(_:)), for: .valueChanged)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        control.addGestureRecognizer(tap)
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if coordinator.segments != scopes {
            coordinator.segments = scopes
            control.removeAllSegments()
            for (index, segment) in scopes.enumerated() {
                control.insertSegment(withTitle: segment.title, at: index, animated: false)
                control.setEnabled(segment.isAvailable, forSegmentAt: index)
            }
        }
        let index = scopes.firstIndex { $0.scope == selection } ?? UISegmentedControl.noSegment
        if control.selectedSegmentIndex != index { control.selectedSegmentIndex = index }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView control: UISegmentedControl, context: Context) -> CGSize? {
        let fitting = control.intrinsicContentSize
        let width: CGFloat = if let proposed = proposal.width {
            max(0, min(proposed, Self.maximumWidth))
        } else {
            min(fitting.width, Self.maximumWidth)
        }
        return CGSize(width: width, height: fitting.height)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: ShelfSearchScopeControl?
        var segments: [Segment] = []

        @objc func valueChanged(_ control: UISegmentedControl) {
            guard segments.indices.contains(control.selectedSegmentIndex) else { return }
            parent?.select(segments[control.selectedSegmentIndex].scope)
        }

        @objc func tapped(_ recognizer: UITapGestureRecognizer) {
            guard let control = recognizer.view as? UISegmentedControl, !segments.isEmpty,
                  control.bounds.width > 0 else { return }
            var index = Int(recognizer.location(in: control).x / (control.bounds.width / CGFloat(segments.count)))
            if control.effectiveUserInterfaceLayoutDirection == .rightToLeft {
                index = segments.count - 1 - index
            }
            guard segments.indices.contains(index), !segments[index].isAvailable else { return }
            parent?.refused()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}
